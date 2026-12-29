import Foundation

enum L2TPFailure: Equatable, Sendable {
  case address, noAnswer, protocolFailure, networkChanged, authentication

  var title: String {
    switch self {
    case .address: return "서버 주소를 찾지 못했어요"
    case .noAnswer: return "VPN 서버가 응답하지 않았어요"
    case .protocolFailure: return "서버와 L2TP 연결을 설정하지 못했어요"
    case .networkChanged: return "연결 중 네트워크가 바뀌었어요"
    case .authentication: return "VPN 계정 인증에 실패했어요"
    }
  }

  var guidance: String {
    switch self {
    case .address: return "VPN 서버 주소의 철자와 현재 네트워크의 DNS 설정을 확인하세요."
    case .noAnswer:
      return "이 Mac은 IPsec 연결을 먼저 시도해요. 다른 네트워크에서도 같다면 관리자에게 L2TP/IPsec 지원 여부와 UDP 500·4500 통신을 확인해 달라고 요청하세요."
    case .protocolFailure: return "서버가 L2TP/IPsec을 지원하는지 관리자에게 확인하세요."
    case .networkChanged: return "Wi-Fi나 유선 연결이 안정되면 다시 시도하세요."
    case .authentication: return "VPN 설정에서 계정 이름과 암호를 확인하세요."
    }
  }
}

/// Only the current network location's PPP/L2TP services cross this port.
struct L2TPProfile: Identifiable, Equatable, Sendable {
  enum State: String, Sendable {
    case disconnected = "연결 안 됨"
    case connecting = "연결 중"
    case connected = "연결됨"
    case disconnecting = "해제 중"
    case disabled = "비활성화됨"
    case unavailable = "상태 확인 불가"
  }
  enum Action: String, Sendable {
    case connect = "연결"
    case disconnect = "연결 해제"
    case cancel = "연결 취소"
  }
  let id: String
  let name: String
  let state: State
  var server: String? = nil
  var lastFailure: L2TPFailure? = nil
  var routes: [String] = []
  var action: Action? {
    switch state {
    case .disconnected: return .connect
    case .connected: return .disconnect
    case .connecting: return .cancel
    default: return nil
    }
  }
}

protocol L2TPPort: Sendable {
  func profiles() async throws -> [L2TPProfile]
  /// Revalidate the selected snapshot before requesting its action.
  func request(_ selected: L2TPProfile) async throws
  func reviewRemoval(_ selected: L2TPProfile) async throws -> ProfileRemoval?
  func remove(_ target: ProfileRemoval) async throws -> Bool
}

enum L2TPList: Equatable {
  case loading
  case ready([L2TPProfile])
  case failed

  var items: [L2TPProfile] {
    if case .ready(let items) = self { return items }
    return []
  }
}

/// An accepted request is not a confirmed change in network state.
struct L2TPRequest {
  let selected: L2TPProfile
  var submitted: ContinuousClock.Instant?
  var sawTransition = false

  enum Outcome: Equatable {
    case waiting, completed
    case failed(String)
  }

  mutating func observe(_ current: L2TPProfile?, now: ContinuousClock.Instant) -> Outcome {
    guard let submitted else { return .waiting }
    guard let current, current.id == selected.id, current.name == selected.name,
      current.state != .disabled, current.state != .unavailable
    else {
      return .failed("프로필이 변경됐거나 상태를 읽을 수 없어요. macOS VPN 설정을 확인하세요.")
    }
    let starting = selected.action == .connect
    if current.state == (starting ? .connected : .disconnected) { return .completed }
    if current.state == (starting ? .connecting : .disconnecting) { sawTransition = true }
    if !starting && sawTransition && current.state == .connected {
      return .failed("연결이 유지되고 있어요. macOS VPN 설정에서 연결을 확인하세요.")
    }
    if starting && current.state == .disconnected
      && (sawTransition
        || (current.lastFailure != nil && current.lastFailure != selected.lastFailure))
    {
      return .failed(
        current.lastFailure?.title ?? "L2TP/IPsec에 연결하지 못했어요. macOS의 안내와 VPN 서버 주소를 확인하세요.")
    }
    if submitted.duration(to: now) >= .seconds(45) {
      return .failed("요청 결과를 확인하지 못했어요. macOS VPN 설정에서 현재 상태를 확인하세요.")
    }
    return .waiting
  }
}
