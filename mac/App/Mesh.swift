import AppKit
import Security

struct Device: Identifiable, Equatable {
  let name, os, ip: String
  let online: Bool
  var id: String { ip }
}
struct Tailnet: Equatable {
  enum State: String {
    case running = "연결됨"
    case stopped = "연결 해제됨"
    case login = "로그인 필요"
    case starting = "연결 중"
    case approval = "기기 승인 필요"
    case unknown = "상태 확인 필요"
  }
  let state: State
  let name: String
  let local: Device?
  let peers: [Device]
  let warnings: Int
  var primaryRoutes: [String] = []

  static func parse(_ data: Data) throws -> Self {
    struct Node: Decodable {
      let HostName, OS: String?
      let TailscaleIPs: [String]?
      let PrimaryRoutes: [String]?
      let Online: Bool?
      var device: Device? {
        guard let ip = TailscaleIPs?.first, !ip.isEmpty else { return nil }
        return Device(
          name: HostName?.isEmpty == false ? String(HostName!.prefix(128)) : ip,
          os: OS ?? "", ip: ip, online: Online ?? false)
      }
    }
    struct Response: Decodable {
      struct Network: Decodable { let Name: String? }
      let BackendState: String
      let CurrentTailnet: Network?
      let Peer: [String: Node]?
      let local: Node?
      let Health: [String]?
      enum CodingKeys: String, CodingKey {
        case BackendState, CurrentTailnet, Peer, Health
        case local = "Self"
      }
    }
    let status = try JSONDecoder().decode(Response.self, from: data)
    let state: State
    switch status.BackendState {
    case "Running": state = .running
    case "Stopped": state = .stopped
    case "NeedsLogin", "NoState": state = .login
    case "Starting": state = .starting
    case "NeedsMachineAuth": state = .approval
    default: state = .unknown
    }
    let peers = (status.Peer ?? [:]).values.compactMap(\.device).sorted {
      if $0.online != $1.online { return $0.online }
      return $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
    return Tailnet(
      state: state, name: status.CurrentTailnet?.Name ?? "Tailscale", local: status.local?.device,
      peers: state == .running ? peers : [], warnings: status.Health?.count ?? 0,
      primaryRoutes: state == .running
        ? Set((status.Peer ?? [:]).values.flatMap { $0.PrimaryRoutes ?? [] }).sorted() : [])
  }
}

protocol MeshPort: Sendable {
  func status() async throws -> Tailnet
  func setConnected(_ enabled: Bool) async throws
  func open() async throws
}

enum MeshFailure: LocalizedError {
  case missing, untrusted, failed, timeout
  var errorDescription: String? {
    switch self {
    case .missing: return "응용 프로그램 폴더에 Tailscale을 설치하세요."
    case .untrusted: return "Tailscale 서명을 확인할 수 없어요. 공식 앱을 다시 설치하세요."
    case .failed: return "Tailscale에서 로그인과 연결 상태를 확인한 뒤 다시 시도하세요."
    case .timeout: return "Tailscale 응답 시간이 초과됐어요. 앱에서 연결 상태를 확인하세요."
    }
  }
}

actor TailscaleCLI: MeshPort {
  private let app = URL(fileURLWithPath: "/Applications/Tailscale.app")
  private enum Command {
    case status, connect, disconnect
    var arguments: [String] {
      switch self {
      case .status: return ["status", "--json"]
      case .connect: return ["up"]
      case .disconnect: return ["down"]
      }
    }
  }
  // Resolve neither PATH nor a user-supplied shell script. Verify the official
  // developer and bundle identifier immediately before every invocation.
  private func validate() throws {
    guard FileManager.default.fileExists(atPath: app.path) else { throw MeshFailure.missing }
    let rule =
      #"anchor apple generic and certificate leaf[subject.OU] = "W5364U7YZB" and (identifier "io.tailscale.ipn.macsys" or identifier "io.tailscale.ipn.macos")"#
    var req: SecRequirement?
    var code: SecStaticCode?
    let flags = SecCSFlags(rawValue: 0)
    guard SecRequirementCreateWithString(rule as CFString, flags, &req) == errSecSuccess,
      let req, SecStaticCodeCreateWithPath(app as CFURL, flags, &code) == errSecSuccess,
      let code, SecStaticCodeCheckValidity(code, flags, req) == errSecSuccess
    else {
      throw MeshFailure.untrusted
    }
  }
  private func run(_ command: Command) throws -> Data {
    try validate()
    let process = Process()
    let pipe = Pipe()
    process.executableURL = app.appendingPathComponent("Contents/MacOS/Tailscale")
    process.arguments = command.arguments
    process.environment = [
      "PATH": "/usr/bin:/bin", "TAILSCALE_BE_CLI": "1", "HOME": NSHomeDirectory(),
    ]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { throw MeshFailure.failed }
    let timeout = DispatchWorkItem {
      if process.isRunning { process.terminate() }
    }
    DispatchQueue.global().asyncAfter(
      deadline: .now() + (command == .status ? 6 : 20), execute: timeout)
    defer {
      timeout.cancel()
      try? pipe.fileHandleForReading.close()
    }
    var data = Data()
    while true {
      let chunk = pipe.fileHandleForReading.availableData
      if chunk.isEmpty { break }
      if data.count + chunk.count > 8 * 1024 * 1024 {
        process.terminate()
        throw MeshFailure.failed
      }
      if command == .status { data.append(chunk) }
    }
    process.waitUntilExit()
    guard process.terminationReason == .exit else { throw MeshFailure.timeout }
    guard process.terminationStatus == 0 else { throw MeshFailure.failed }
    return data
  }
  func status() async throws -> Tailnet { try Tailnet.parse(run(.status)) }
  func setConnected(_ enabled: Bool) async throws {
    let current = try await status()
    guard current.state == (enabled ? .stopped : .running) else { throw MeshFailure.failed }
    _ = try run(enabled ? .connect : .disconnect)
  }
  func open() async throws {
    try validate()
    _ = try await NSWorkspace.shared.openApplication(at: app, configuration: .init())
  }
}
