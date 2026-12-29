import Foundation
import Network
import NetworkExtension

// The extension owns the UDP socket. No listeners, shared files or command execution.
// All Rust pointers and mutable state are confined to this queue.
final class PacketTunnelProvider: NEPacketTunnelProvider {
  private let queue = DispatchQueue(label: "com.oxxultus.passage.tunnel")
  private var session: OpaquePointer?
  private var plan: TunnelPlan?
  private var wire = Data()
  private var channel: NWConnection?
  private var remote = ""
  private var timer: DispatchSourceTimer?
  private var deadline = DispatchTime.now()
  private var starting: ((Error?) -> Void)?
  private var generation = 0
  private var reading = false
  private var active = false
  private var inFlight = 0
  private var output = [UInt8](repeating: 0, count: 65568)
  private let failure = Notice("VPN 연결을 완료하지 못했어요. 서버 주소와 네트워크 상태를 확인하세요.")

  override func startTunnel(
    options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void
  ) {
    queue.async {
      // Settings starts the provider without the app's ephemeral key material.
      // Never fall back to a different profile or persist the configuration here.
      guard let options, !options.isEmpty else {
        completionHandler(Notice("WireGuard는 Passage 앱에서 프로필을 선택하고 연결하세요."))
        return
      }
      guard self.plan == nil, let proto = self.protocolConfiguration as? NETunnelProviderProtocol,
        let id = proto.providerConfiguration?["profile"] as? String,
        id == options["profile"] as? String, let bytes = options["config"] as? Data,
        let plan = try? TunnelPlan(config: bytes, options: options)
      else {
        completionHandler(self.failure)
        return
      }
      self.plan = plan
      self.wire = bytes
      self.starting = completionHandler
      self.deadline = .now() + 20
      let timer = DispatchSource.makeTimerSource(queue: self.queue)
      timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
      timer.setEventHandler { [weak provider = self] in provider?.tick() }
      self.timer = timer
      timer.resume()
      self.dial()
    }
  }

  private func dial() {
    guard let profile = plan?.profile, let port = NWEndpoint.Port(rawValue: profile.port) else {
      return
    }
    let socket = NWConnection(host: NWEndpoint.Host(profile.host), port: port, using: .udp)
    channel = socket
    socket.stateUpdateHandler = { [weak self, weak socket] state in
      guard let self, let socket, self.channel === socket else { return }
      switch state {
      case .ready: self.configure(socket)
      case .failed: self.retry()
      case .waiting: if self.session != nil { self.retry() }
      default: break
      }
    }
    socket.betterPathUpdateHandler = { [weak self, weak socket] better in
      if let self, let socket, better, self.channel === socket { self.retry() }
    }
    socket.viabilityUpdateHandler = { [weak self, weak socket] viable in
      if let self, let socket, !viable, self.channel === socket, self.session != nil {
        self.retry()
      }
    }
    socket.start(queue: queue)
  }

  private func configure(_ socket: NWConnection) {
    guard let plan, session == nil,
      case .hostPort(let host, _) = socket.currentPath?.remoteEndpoint
    else {
      retry()
      return
    }
    let address: String
    switch host {
    case .ipv4(let a): address = IPv4Address(a.rawValue)!.debugDescription
    case .ipv6(let a): address = IPv6Address(a.rawValue)!.debugDescription
    default:
      retry()
      return
    }
    let ip = Array(address.utf8)
    session = wire.withUnsafeBytes {
      passage_create($0.bindMemory(to: UInt8.self).baseAddress, wire.count, ip, ip.count)
    }
    guard session != nil else {
      fail()
      return
    }
    remote = address
    setTunnelNetworkSettings(plan.settings(remote: address)) { [weak self, weak socket] error in
      guard let self, let socket else { return }
      self.queue.async {
        guard self.channel === socket else { return }
        guard error == nil else {
          self.fail()
          return
        }
        self.receive(socket)
        self.step(Int32(PG_CONNECT))
      }
    }
  }

  private func receive(_ socket: NWConnection) {
    socket.receiveMessage { [weak self, weak socket] bytes, _, _, error in
      guard let self, let socket, self.channel === socket else { return }
      guard error == nil else {
        self.retry()
        return
      }
      if let bytes, !bytes.isEmpty { self.step(Int32(PG_UDP), bytes) }
      if self.channel === socket { self.receive(socket) }
    }
  }

  private func readPackets() {
    guard active, !reading else { return }
    reading = true
    let token = generation
    packetFlow.readPackets { [weak self] packets, _ in
      guard let self else { return }
      self.queue.async {
        guard self.generation == token else { return }
        self.reading = false
        for packet in packets where self.active { self.step(Int32(PG_PACKET), packet) }
        self.readPackets()
      }
    }
  }

  private func step(_ op: Int32, _ bytes: Data = Data()) {
    guard let session, let socket = channel else { return }
    var data = bytes
    // BoringTun queues up to 256 pending packets during a handshake.
    for _ in 0...256 {
      var kind: Int32 = 0
      let length = data.withUnsafeBytes {
        passage_step(
          session, op, $0.bindMemory(to: UInt8.self).baseAddress, data.count, &output, 65568, &kind)
      }
      if length < 0 {
        fail()
        return
      }
      if kind == PG_EXPIRED {
        retry()
        return
      }
      if length == 0 { return }
      let result = Data(output.prefix(Int(length)))
      if kind == PG_NETWORK {
        guard inFlight < 512 else { return }
        inFlight += 1
        socket.send(
          content: result,
          completion: .contentProcessed { [weak self, weak socket] error in
            guard let self, let socket, self.channel === socket else { return }
            self.inFlight -= 1
            if error != nil { self.retry() }
          })
        if op == PG_UDP {
          data = Data()
          continue
        }
      } else if active && (kind == PG_V4 || kind == PG_V6) {
        packetFlow.writePackets(
          [result], withProtocols: [NSNumber(value: kind == PG_V4 ? AF_INET : AF_INET6)])
      }
      return
    }
  }

  private func tick() {
    if !active && DispatchTime.now() > deadline {
      fail()
      return
    }
    guard session != nil else { return }
    step(Int32(PG_TIMER))
    var stats = PassageStats()
    if !active, passage_stats(session, &stats), stats.age >= 0 {
      active = true
      reasserting = false
      starting?(nil)
      starting = nil
      readPackets()
    }
  }

  private func retry() {
    guard plan != nil, channel != nil else { return }
    if active {
      deadline = .now() + 30
      reasserting = true
    }
    closeChannel()
    let token = generation
    queue.asyncAfter(deadline: .now() + 1) { [weak self] in
      guard let self, self.generation == token, self.channel == nil else { return }
      self.dial()
    }
  }

  private func closeChannel() {
    active = false
    channel?.cancel()
    channel = nil
    inFlight = 0
    passage_free(session)
    session = nil
    output.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) }
  }

  private func clear() {
    generation += 1
    timer?.cancel()
    timer = nil
    closeChannel()
    plan = nil
    wire.resetBytes(in: 0..<wire.count)
    wire = Data()
    remote = ""
    reading = false
    reasserting = false
  }

  private func fail() {
    let callback = starting
    starting = nil
    clear()
    if let callback { callback(failure) } else { cancelTunnelWithError(failure) }
  }

  override func stopTunnel(
    with reason: NEProviderStopReason, completionHandler: @escaping () -> Void
  ) {
    queue.async {
      self.starting?(self.failure)
      self.starting = nil
      self.clear()
      completionHandler()
    }
  }

  override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
    queue.async {
      var stats = PassageStats()
      guard messageData == Data([1]), self.active, passage_stats(self.session, &stats) else {
        completionHandler?(nil)
        return
      }
      let info = Snapshot(
        sent: stats.sent, received: stats.received, age: stats.age,
        rtt: stats.rtt, remote: self.remote)
      completionHandler?(try? JSONEncoder().encode(info))
    }
  }
}
