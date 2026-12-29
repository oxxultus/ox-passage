import NetworkExtension
import SwiftUI

final class TestFavorites: FavoriteStore {
  var saved = Set<String>()
  func read() -> Set<String> { saved }
  func save(_ keys: Set<String>) { saved = keys }
}
final class TestStore: ProfileStore {
  var items = [Profile]()
  var bytes: Data
  var rejectChanges = false
  init(bytes: Data) { self.bytes = bytes }
  func list() throws -> [Profile] { items }
  func insert(_ p: Profile, config: Data) throws {
    precondition(bytes == config)
    try p.verify(config)
    items.append(p)
  }
  func config(_ id: UUID) throws -> Data { bytes }
  func replace(_ p: Profile, config: Data) throws {
    guard !rejectChanges else { throw Notice("test") }
    try p.verify(config)
    bytes = config
    try change(p)
  }
  func change(_ p: Profile) throws { items = items.map { $0.id == p.id ? p : $0 } }
  func remove(_ id: UUID) throws { items.removeAll { $0.id == id } }
}
@MainActor final class TestVPN: VPNPort {
  let available = true
  var stateChanged: ((UUID?, Link, Date?) -> Void)?
  var starts = 0
  var status: ExtensionState = .enabled
  var requests = 0
  func extensionStatus() async -> ExtensionState { status }
  func requestExtension(onApproval: @escaping () -> Void) async throws -> ExtensionState {
    requests += 1
    onApproval()
    return status
  }
  var lastTunnel: TunnelPlan?
  func restore() async throws {}
  func connect(_ profile: Profile, config: Data) async throws {
    let options = profile.startOptions(config: config)
    precondition(options["config"] as? Data == config)
    lastTunnel = try TunnelPlan(config: config, options: options)
    starts += 1
    stateChanged?(profile.id, .online, Date().addingTimeInterval(-4560))
  }
  func disconnect() { stateChanged?(nil, .idle, nil) }
  func sample(_ done: @escaping (Snapshot?) -> Void) {
    done(Snapshot(sent: 45, received: 800, age: 10, rtt: 14, remote: "192.0.2.8"))
  }
}
actor TestMesh: MeshPort {
  var state: Tailnet
  init(_ state: Tailnet) { self.state = state }
  func status() async throws -> Tailnet { state }
  func setConnected(_ enabled: Bool) async throws {
    state = Tailnet(
      state: enabled ? .running : .stopped, name: state.name, local: state.local, peers: [],
      warnings: 0)
  }
  func open() async throws {}
}

@main private struct Check {
  @MainActor static func main() async throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let bytes = Data(
      """
      [Interface]
      Address = 10.24.0.2/32,fd00:1::1/128
      PrivateKey = \(Data(repeating:11,count:32).base64EncodedString())
      DNS = 10.24.0.3
      [Peer]
      PublicKey = \(Data(repeating:12,count:32).base64EncodedString())
      Endpoint = 192.0.2.8:51820
      AllowedIPs = 10.24.0.0/24,192.0.2.0/24,fd00:1::/64
      """.utf8)
    let plan = try Plan.inspect(bytes)
    let tunnel = try TunnelPlan(plan)
    let settings = tunnel.settings(remote: plan.host)
    precondition(settings.ipv4Settings?.includedRoutes?.count == 2)
    precondition(
      settings.ipv4Settings?.includedRoutes?.first?.destinationSubnetMask == "255.255.255.0")
    precondition(settings.ipv4Settings?.excludedRoutes?.first?.destinationAddress == plan.host)
    precondition(
      settings.ipv4Settings?.excludedRoutes?.first?.destinationSubnetMask == "255.255.255.255")
    precondition(settings.ipv6Settings?.includedRoutes?.first?.destinationNetworkPrefixLength == 64)
    precondition(
      tunnel.settings(remote: "2001:db8::2").ipv6Settings?.excludedRoutes?.first?
        .destinationNetworkPrefixLength == 128)
    precondition(settings.dnsSettings?.servers == ["10.24.0.3"])
    try checkLegacyDNS(plan: plan, config: bytes)
    let mesh = try Tailnet.parse(
      Data(
        """
        {"BackendState":"Running","Self":{"HostName":"Studio MacBook","TailscaleIPs":["100.81.20.10"]},
        "Peer":{"1":{"HostName":"lab-server","Online":false,"OS":"Linux","TailscaleIPs":["100.81.24.8"]},
        "2":{"HostName":"studio-nas","Online":true,"OS":"Linux","TailscaleIPs":["100.88.12.7"]},
        "3":{"HostName":"phone","Online":true,"OS":"iOS","TailscaleIPs":["100.69.12.4"]}},
        "CurrentTailnet":{"Name":"studio.ts.net"}}
        """.utf8))
    precondition(mesh.peers.count == 3 && mesh.peers.last?.name == "lab-server")
    try await checkSplitDNS(mesh)
    try await checkConfigurationEditor(mesh, bytes)
    try checkCatalog()
    for (input, expected) in [
      ("Stopped", Tailnet.State.stopped), ("NeedsLogin", .login), ("Starting", .starting),
      ("NeedsMachineAuth", .approval), ("Unrecognized", .unknown),
    ] {
      let status = try Tailnet.parse(Data("{\"BackendState\":\"\(input)\",\"Peer\":null}".utf8))
      precondition(status.state == expected && status.peers.isEmpty)
    }
    let store = TestStore(bytes: bytes)
    let vpn = TestVPN()
    let l2tp = TestL2TP()
    let installer = TestInstaller()
    let model = Model(
      store: store, vpn: vpn, mesh: TestMesh(mesh), l2tp: l2tp, installer: installer,
      favoriteStore: TestFavorites())
    try snapshot(model, "loading-home")
    model.screen = .profile(.tailscale)
    try snapshot(model, "loading-devices")
    model.screen = .ranges
    try snapshot(model, "loading-ranges")
    model.screen = .home
    await model.start()
    precondition(model.profiles.isEmpty && model.meshOn && model.link == .idle)
    try checkProfileIcons(model)
    await model.checkExtension(firstLaunch: true)
    precondition(model.extensionState == .enabled && !model.showingSetup)
    vpn.status = .missing
    await model.checkExtension(firstLaunch: true)
    precondition(model.showingSetup && vpn.requests == 0)
    try sheetSnapshot(ExtensionSetup(m: model), "setup")
    vpn.status = .waiting
    await model.checkExtension()
    try sheetSnapshot(ExtensionSetup(m: model), "setup-waiting")
    vpn.status = .enabled
    await model.installExtension()
    precondition(model.extensionState == .enabled && vpn.requests == 1 && vpn.starts == 0)
    await model.installExtension()
    precondition(vpn.requests == 1 && model.link == .idle)
    try sheetSnapshot(ExtensionSetup(m: model), "setup-complete")
    model.showingSetup = false
    precondition(model.screen == .home)
    checkRanges()
    try checkArtwork()
    try snapshot(model, "start")
    try await checkProfileAddition(model, l2tp, installer)
    let example = L2TPProfile(
      id: "sample", name: "연구실", state: .connected, routes: ["100.80.0.0/12"])
    await l2tp.set([example])
    await model.refreshL2TP()
    precondition(model.report.count == 1 && model.activeReport.count == 1)
    model.screen = .ranges
    try snapshot(model, "partial-range")
    await l2tp.set([])
    await model.refreshL2TP()
    model.screen = .usage
    try snapshot(model, "usage")
    model.screen = .home
    let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appendingPathComponent(".work/fixture.conf")
    try bytes.write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    model.prepare(file)
    precondition(model.pending != nil)
    try sheetSnapshot(AddProfileSheet(m: model), "wireguard")
    model.save("홈 서버")
    let first = model.profiles[0]
    let systemVPN = L2TPProfile(
      id: "test", name: "연구실", state: .disconnected,
      server: "vpn.example.org", lastFailure: .noAnswer)
    await l2tp.set([systemVPN])
    await model.refreshL2TP()
    model.select(.l2tp(systemVPN.id))
    vpn.stateChanged?(first.id, .starting, nil)
    vpn.stateChanged?(first.id, .ending, nil)
    vpn.stateChanged?(first.id, .idle, nil)
    precondition(model.systemStartHint?.profileID == first.id && model.error == nil)
    precondition(model.screen == .profile(.l2tp(systemVPN.id)) && vpn.starts == 0)
    try snapshot(model, "vpn-switch")
    vpn.stateChanged?(first.id, .preparing, nil)
    vpn.stateChanged?(first.id, .starting, nil)
    vpn.stateChanged?(first.id, .idle, nil)
    precondition(model.systemStartHint == nil && model.error?.contains("WireGuard") == true)
    model.error = nil
    await l2tp.set([])
    await model.refreshL2TP()
    model.select(first)
    print(
      "Passed: external WireGuard start, correct VPN guidance, no auto-connect or profile switch")
    precondition(!model.canSave(" 홈 서버 ") && !model.canSave(""))
    model.change(first)
    precondition(model.profiles.first?.starred == true)
    model.prepare(file)
    model.save("개발 환경")
    let p = Profile(id: UUID(), name: "연구 캠퍼스", starred: true, plan: plan)
    try store.insert(p, config: bytes)
    model.reload()
    model.select(p)
    await model.connect(p)
    await model.connect(first)
    model.remove(p)
    precondition(vpn.starts == 1 && model.activeID == p.id && model.profiles.count == 3)
    model.sample()
    precondition(model.traffic?.age == 10)
    model.rates = (0...60).map { i in
      Rate(
        time: Date().addingTimeInterval(Double(i - 60)), down: 14 + 5 * sin(Double(i) * 0.6),
        up: 4 + 2 * sin(Double(i) * 0.3))
    }
    try snapshot(model, "profile")
    model.pane = .routes
    try snapshot(model, "routes")
    model.screen = .profile(.tailscale)
    try snapshot(model, "mesh")
    try await checkL2TP(model, l2tp, snapshot: snapshot)
    model.screen = .profile(.tailscale)
    model.disconnect()
    precondition(
      model.activeID == nil && model.traffic == nil && model.rates.isEmpty && model.meshOn)
    await model.setMesh(false)
    precondition(!model.meshOn)
    try snapshot(model, "stopped")
    model.remove(p)
    precondition(
      model.profiles.count == 2 && model.entries.allSatisfy { $0.profile != .wireGuard(p.id) })
    print(
      "Passed: route generation, mesh status, import, favorite, connection guard, statistics, isolation, deletion"
    )
  }
  @MainActor static func snapshot(_ m: Model, _ label: String) throws {
    guard CommandLine.arguments.contains("--screenshots") else { return }
    let view = NSHostingView(
      rootView: Workspace(m: m).environment(\.colorScheme, .light))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    // Include the native traffic lights in the same coordinate space as the sidebar.
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.toolbarStyle = .unified
    let toolbar = NSToolbar(identifier: "PassageSnapshot")
    toolbar.displayMode = .iconOnly
    window.toolbar = toolbar
    window.contentView = view
    let root = view.superview!
    root.layoutSubtreeIfNeeded()
    root.displayIfNeeded()
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: ".work/actual-\(label).png"))
    window.orderOut(nil)
  }
}
