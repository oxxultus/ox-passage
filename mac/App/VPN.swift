import Foundation
import NetworkExtension
import SystemExtensions

struct WireGuardStartHint {
  let profileID: UUID?
}

enum Link: String {
  case idle = "연결 해제됨"
  case preparing = "확장 준비 중"
  case permission = "시스템 설정에서 확장 허용 필요"
  case starting = "연결 중"
  case online = "연결됨"
  case retrying = "다시 연결 중"
  case ending = "해제 중"
}
enum ExtensionState: Equatable {
  case checking, missing, requesting, waiting, enabled, restart, unavailable
  case failed(String)
}
@MainActor protocol VPNPort: AnyObject {
  var available: Bool { get }
  var stateChanged: ((UUID?, Link, Date?) -> Void)? { get set }
  func restore() async throws
  func extensionStatus() async -> ExtensionState
  func requestExtension(onApproval: @escaping () -> Void) async throws -> ExtensionState
  func connect(_ profile: Profile, config: Data) async throws
  func disconnect()
  func sample(_ done: @escaping (Snapshot?) -> Void)
}

@MainActor final class MacVPN: NSObject, VPNPort, @preconcurrency OSSystemExtensionRequestDelegate {
  static let tunnelID = "com.oxxultus.passage.tunnel"
  var available: Bool {
    let root = Bundle.main.bundleURL.appendingPathComponent("Contents")
    let ext = root.appendingPathComponent(
      "Library/SystemExtensions/\(Self.tunnelID).systemextension/Contents")
    return [root, ext].allSatisfy {
      FileManager.default.fileExists(
        atPath: $0.appendingPathComponent("embedded.provisionprofile").path)
    }
  }
  var stateChanged: ((UUID?, Link, Date?) -> Void)?
  private var manager: NETunnelProviderManager?
  private var profileID: UUID?
  private var activation: CheckedContinuation<ExtensionState, Error>?
  private var approval: (() -> Void)?
  private var activationRequest: OSSystemExtensionRequest?
  private var statusRequest: OSSystemExtensionRequest?
  private var readers: [CheckedContinuation<ExtensionState, Never>] = []
  private var observer: NSObjectProtocol?
  private var statusTimer: Timer?
  private var preparing = false
  private var lastReported: Link?

  func restore() async throws {
    guard available else { return }
    let saved = try await NETunnelProviderManager.loadAllFromPreferences()
    let own = saved.filter {
      ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
        == Self.tunnelID
    }
    guard own.count <= 1 else { throw Notice("시스템 설정에 Passage VPN이 중복되어 있어요. VPN 설정을 확인하세요.") }
    manager = own.first ?? NETunnelProviderManager()
    let proto = manager?.protocolConfiguration as? NETunnelProviderProtocol
    profileID = (proto?.providerConfiguration?["profile"] as? String).flatMap(
      UUID.init(uuidString:))
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = NotificationCenter.default.addObserver(
      forName: .NEVPNStatusDidChange, object: manager?.connection, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.report() }
    }
    report()
    statusTimer?.invalidate()
    statusTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.report() }
    }
  }

  private func report() {
    guard let conn = manager?.connection, !preparing else { return }
    let status: Link
    switch conn.status {
    case .connected: status = .online
    case .connecting: status = .starting
    case .reasserting: status = .retrying
    case .disconnecting: status = .ending
    default: status = .idle
    }
    if status != lastReported {
      lastReported = status
      stateChanged?(profileID, status, conn.connectedDate)
    }
  }
  func extensionStatus() async -> ExtensionState {
    guard available else { return .unavailable }
    return await withCheckedContinuation { reply in
      readers.append(reply)
      guard statusRequest == nil else { return }
      let request = OSSystemExtensionRequest.propertiesRequest(
        forExtensionWithIdentifier: Self.tunnelID, queue: .main)
      statusRequest = request
      request.delegate = self
      OSSystemExtensionManager.shared.submitRequest(request)
    }
  }

  private func finishStatus(_ state: ExtensionState) {
    let pending = readers
    readers = []
    statusRequest = nil
    for reply in pending { reply.resume(returning: state) }
  }

  func request(
    _ request: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]
  ) {
    guard request === statusRequest else { return }
    let own = properties.filter { $0.bundleIdentifier == Self.tunnelID && !$0.isUninstalling }
    if own.contains(where: \.isAwaitingUserApproval) {
      finishStatus(.waiting)
    } else if own.contains(where: \.isEnabled) {
      finishStatus(.enabled)
    } else {
      finishStatus(.missing)
    }
  }

  func requestExtension(onApproval: @escaping () -> Void) async throws -> ExtensionState {
    guard available else { throw Notice("이 빌드에는 VPN 배포 프로파일이 없어요.") }
    guard
      Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path == "/Applications"
    else {
      throw Notice("VPN 확장을 사용하려면 Passage를 응용 프로그램 폴더에 설치하세요.")
    }
    guard activation == nil else { throw Notice("이미 확장 허용을 요청했어요.") }
    return try await withCheckedThrowingContinuation { reply in
      approval = onApproval
      activation = reply
      let request = OSSystemExtensionRequest.activationRequest(
        forExtensionWithIdentifier: Self.tunnelID, queue: .main)
      activationRequest = request
      request.delegate = self
      OSSystemExtensionManager.shared.submitRequest(request)
    }
  }

  func connect(_ profile: Profile, config: Data) async throws {
    guard !preparing, let manager,
      manager.connection.status == .invalid || manager.connection.status == .disconnected
    else {
      throw Notice("기존 연결과 시스템 VPN 설정을 확인하세요.")
    }
    preparing = true
    defer { preparing = false }
    profileID = profile.id
    let result = try await requestExtension { [weak self] in
      self?.stateChanged?(profile.id, .permission, nil)
    }
    guard result == .enabled else { throw Notice("Mac을 재시동한 뒤 다시 연결하세요.") }
    let proto = NETunnelProviderProtocol()
    proto.providerBundleIdentifier = Self.tunnelID
    proto.serverAddress = profile.plan.host
    proto.providerConfiguration = ["profile": profile.id.uuidString]
    manager.protocolConfiguration = proto
    manager.localizedDescription = "Passage · WireGuard (앱에서 연결)"
    manager.isEnabled = true
    manager.isOnDemandEnabled = false
    manager.onDemandRules = nil
    try await manager.saveToPreferences()
    try await manager.loadFromPreferences()
    guard let session = manager.connection as? NETunnelProviderSession else {
      throw Notice("터널 세션을 열 수 없어요.")
    }
    try session.startTunnel(options: profile.startOptions(config: config))
    lastReported = .starting
    stateChanged?(profile.id, .starting, nil)
  }
  func disconnect() {
    lastReported = .ending
    manager?.connection.stopVPNTunnel()
  }
  func sample(_ done: @escaping (Snapshot?) -> Void) {
    guard let session = manager?.connection as? NETunnelProviderSession,
      session.status == .connected
    else {
      done(nil)
      return
    }
    do {
      try session.sendProviderMessage(Data([1])) { data in
        let result = data.flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        DispatchQueue.main.async { done(result) }
      }
    } catch { done(nil) }
  }
  func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
    if request === activationRequest { approval?() }
  }
  func request(
    _ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result
  ) {
    guard request === activationRequest else { return }
    activation?.resume(returning: result == .completed ? .enabled : .restart)
    activation = nil
    approval = nil
    activationRequest = nil
  }
  func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
    if request === statusRequest {
      let cause = error as NSError
      if cause.domain == OSSystemExtensionErrorDomain,
        cause.code == OSSystemExtensionError.extensionNotFound.rawValue
      {
        finishStatus(.missing)
        return
      }
      finishStatus(.failed("확장 상태를 확인하지 못했어요. 시스템 설정에서 확인하세요."))
      return
    }
    guard request === activationRequest else { return }
    activation?.resume(
      throwing: Notice("시스템 설정에서 Passage 네트워크 확장을 허용하세요. (\((error as NSError).code))"))
    activation = nil
    approval = nil
    activationRequest = nil
  }
  func request(
    _ request: OSSystemExtensionRequest,
    actionForReplacingExtension existing: OSSystemExtensionProperties,
    withExtension ext: OSSystemExtensionProperties
  ) -> OSSystemExtensionRequest.ReplacementAction {
    existing.bundleVersion.compare(ext.bundleVersion, options: .numeric) == .orderedDescending
      ? .cancel : .replace
  }
}
