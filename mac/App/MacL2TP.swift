import Foundation
import Network
import SystemConfiguration

actor MacL2TP: L2TPPort {
  private struct Service {
    let profile: L2TPProfile
    let connection: SCNetworkConnection?
  }

  func profiles() throws -> [L2TPProfile] {
    try services().map(\.profile).sorted {
      let comparison = $0.name.localizedStandardCompare($1.name)
      return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
    }
  }

  func reviewRemoval(_ selected: L2TPProfile) async throws -> ProfileRemoval? {
    guard selected.state == .disconnected, try profiles().contains(selected) else { return nil }
    return try await ProfileAgentClient.review(selected.id)
  }

  func remove(_ target: ProfileRemoval) async throws -> Bool {
    guard let item = try profiles().first(where: { $0.id == target.serviceID }),
      item.state == .disconnected, item.name == target.name
    else { return false }
    return try await ProfileAgentClient.remove(target)
  }

  func request(_ selected: L2TPProfile) throws {
    // Never target a service by its display name, or reuse a stale connection handle.
    guard let action = selected.action,
      let service = try services().first(where: { $0.profile == selected }),
      let connection = service.connection,
      Self.state(connection) == selected.state
    else {
      throw Notice("프로필이나 연결 상태가 바뀌었어요. 목록을 다시 확인하세요.")
    }
    let accepted: Bool
    switch action {
    case .connect:
      // Use the system's authentication settings. Leave the VPN up when Passage quits.
      accepted = SCNetworkConnectionStart(connection, nil, true)
    case .disconnect, .cancel:
      // This system-wide stop is only available after explicit, per-service confirmation.
      accepted = SCNetworkConnectionStop(connection, true)
    }
    guard accepted else {
      if SCError() == kSCStatusAccessError {
        throw Notice("macOS가 요청을 허용하지 않았어요. 시스템 설정의 VPN에서 연결을 관리하세요.")
      }
      throw Notice("macOS에서 요청을 처리하지 못했어요. VPN 설정과 인증 정보를 확인하세요.")
    }
  }

  // macOS can store IPsec on the parent PPP service without an explicit transport.
  static func usesIPSec(transport: String?, hasIPSecSettings: Bool) -> Bool {
    guard let transport else { return hasIPSecSettings }
    return transport == kSCValNetL2TPTransportIPSec as String
  }

  private func services() throws -> [Service] {
    guard let preferences = SCPreferencesCreate(nil, "Passage" as CFString, nil),
      let location = SCNetworkSetCopyCurrent(preferences),
      let services = SCNetworkSetCopyServices(location) as? [SCNetworkService]
    else {
      throw Notice("macOS VPN 목록을 불러오지 못했어요.")
    }
    return services.compactMap { service in
      guard let interface = SCNetworkServiceGetInterface(service),
        SCNetworkInterfaceGetInterfaceType(interface) == kSCNetworkInterfaceTypePPP,
        let underlying = SCNetworkInterfaceGetInterface(interface),
        SCNetworkInterfaceGetInterfaceType(underlying) == kSCNetworkInterfaceTypeL2TP,
        let id = SCNetworkServiceGetServiceID(service)
      else { return nil }
      let l2tp = SCNetworkInterfaceGetConfiguration(underlying) as NSDictionary?
      let transport = l2tp?.object(forKey: kSCPropNetL2TPTransport)
      guard transport == nil || transport is String,
        Self.usesIPSec(
          transport: transport as? String,
          hasIPSecSettings: SCNetworkInterfaceGetExtendedConfiguration(interface, kSCEntNetIPSec)
            != nil
            || SCNetworkInterfaceGetExtendedConfiguration(underlying, kSCEntNetIPSec) != nil)
      else { return nil }
      let enabled = SCNetworkServiceGetEnabled(service)
      let connection = enabled ? SCNetworkConnectionCreateWithServiceID(nil, id, nil, nil) : nil
      let state: L2TPProfile.State =
        enabled ? (connection.map(Self.state) ?? .unavailable) : .disabled
      let name =
        (SCNetworkServiceGetName(service) as String?)?.trimmingCharacters(
          in: .whitespacesAndNewlines) ?? ""
      let settings = SCNetworkInterfaceGetConfiguration(interface) as NSDictionary?
      let profile = L2TPProfile(
        id: id as String, name: name.isEmpty ? "L2TP/IPsec" : name, state: state,
        server: settings?[kSCPropNetPPPCommRemoteAddress] as? String,
        lastFailure: state == .disconnected
          ? connection.flatMap {
            Self.failure(SCNetworkConnectionCopyExtendedStatus($0) as NSDictionary?)
          } : nil,
        routes: Self.routes(service, connection: state == .connected ? connection : nil))
      return Service(profile: profile, connection: connection)
    }
  }

  // Apple's pppd.h defines LastCause. Only EXIT_CONNECT_FAILED carries the L2TP
  // device cause from Drivers/L2TP/L2TP-plugin/l2tp.h. Leave unknown codes alone.
  static func failure(_ status: NSDictionary?) -> L2TPFailure? {
    guard let ppp = status?[kSCEntNetPPP] as? NSDictionary,
      let cause = ppp[kSCPropNetPPPLastCause] as? Int
    else { return nil }
    if cause == 19 { return .authentication }
    guard cause == 8, let device = ppp[kSCPropNetPPPDeviceLastCause] as? Int else { return nil }
    switch device {
    case 1: return .address
    case 2: return .noAnswer
    case 5: return .protocolFailure
    case 6: return .networkChanged
    default: return nil
    }
  }

  // Only explicit routes count. An assigned PPP address is not a routed subnet.
  private static func routes(_ service: SCNetworkService, connection: SCNetworkConnection?)
    -> [String]
  {
    let live = connection.flatMap { SCNetworkConnectionCopyExtendedStatus($0) as NSDictionary? }
    var result = Set<String>()
    for family in [kSCNetworkProtocolTypeIPv4, kSCNetworkProtocolTypeIPv6] {
      let v4 = (family as String) == (kSCNetworkProtocolTypeIPv4 as String)
      if let proto = SCNetworkServiceCopyProtocol(service, family),
        SCNetworkProtocolGetEnabled(proto),
        let config = SCNetworkProtocolGetConfiguration(proto) as NSDictionary?
      {
        result.formUnion(explicitRoutes(config, v4: v4))
      }
      if let status = live?[family] as? NSDictionary {
        result.formUnion(explicitRoutes(status, v4: v4))
      }
    }
    return result.sorted()
  }

  static func explicitRoutes(_ config: NSDictionary, v4: Bool) -> [String] {
    if (config[kSCPropNetOverridePrimary] as? NSNumber)?.intValue == 1 {
      return [v4 ? "0.0.0.0/0" : "::/0"]
    }
    return (config["AdditionalRoutes"] as? [[String: Any]] ?? []).compactMap { row in
      guard let target = row["DestinationAddress"] as? String else { return nil }
      let length: Int
      if v4 {
        guard let mask = row["SubnetMask"] as? String, let value = IPv4Address(mask) else {
          return nil
        }
        let bits = value.rawValue.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        length = bits.nonzeroBitCount
        guard bits == UInt32.max << (32 - length) else { return nil }
      } else {
        guard let n = row["PrefixLength"] as? Int else { return nil }
        length = n
      }
      guard let block = AddressBlock(target + "/" + String(length)),
        (block.network.count == 4) == v4
      else { return nil }
      return block.label
    }
  }

  private static func state(_ connection: SCNetworkConnection) -> L2TPProfile.State {
    switch SCNetworkConnectionGetStatus(connection) {
    case .disconnected: return .disconnected
    case .connecting: return .connecting
    case .connected: return .connected
    case .disconnecting: return .disconnecting
    default: return .unavailable
    }
  }
}
