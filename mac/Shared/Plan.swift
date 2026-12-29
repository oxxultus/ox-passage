import Foundation

struct Notice: LocalizedError {
  let text: String
  init(_ text: String) { self.text = text }
  var errorDescription: String? { text }
}

// Only public, validated configuration crosses the inspection boundary.
struct Plan: Codable, Equatable {
  let addresses, allowed: [String]
  let host: String
  let port: UInt16
  let dns: [String]
  // Absent for older profiles and when every resolver is covered by AllowedIPs.
  let outsideDNS: [String]?
  var needsDNSChoice: Bool { outsideDNS?.isEmpty == false }
  let mtu: UInt16
  let keepalive: UInt16?
  let overlaps_mesh: Bool
  var endpoint: String { (host.contains(":") ? "[\(host)]" : host) + ":\(port)" }
  var routing: String {
    let v4 = allowed.contains("0.0.0.0/0")
    let v6 = allowed.contains("::/0")
    if v4 && v6 { return "전체 터널링" }
    if v4 { return "IPv4 전체" }
    if v6 { return "IPv6 전체" }
    return "분할 터널링"
  }
  static func inspect(_ data: Data) throws -> Plan {
    var buffer = [UInt8](repeating: 0, count: 65536)
    let count = data.withUnsafeBytes {
      passage_inspect($0.bindMemory(to: UInt8.self).baseAddress, data.count, &buffer, 65536)
    }
    guard count > 0 else {
      let messages: [Int32: String] = [
        -2: "키 형식이나 피어 공개 키를 확인하세요.",
        -3: "VPN 서버의 주소와 포트를 확인하세요.",
        -4: "인터페이스 주소를 확인하세요.",
        -5: "허용 IP와 일치하는 IPv4 또는 IPv6 인터페이스 주소가 필요해요.",
        -6: "피어 한 개의 WireGuard 설정만 지원해요. 실행 명령과 미지원 옵션은 사용할 수 없어요.",
        -7: "중복된 설정 항목이 있어요.",
        -8: "DNS에는 서버의 IPv4 또는 IPv6 주소를 최대 8개까지 입력하세요. 루프백, 미지정, 멀티캐스트 주소는 사용할 수 없어요.",
        -9: "설정 파일은 최대 64KB까지 지원해요.",
        -10: "MTU는 1280에서 9000 사이여야 해요.",
      ]
      throw Notice(messages[count] ?? "WireGuard 설정 파일의 형식을 확인하세요.")
    }
    return try JSONDecoder().decode(Plan.self, from: Data(buffer.prefix(Int(count))))
  }
}

enum DNSChoice: String, Codable {
  case file, system
}

/// Resolve the preference against the freshly parsed file in both processes.
/// Only this type can produce Network Extension settings.
struct TunnelPlan {
  let profile: Plan
  let dns: [String]

  init(_ plan: Plan, choice: DNSChoice? = nil) throws {
    guard plan.needsDNSChoice == (choice != nil) else {
      throw Notice("DNS 설정을 확인한 뒤 프로필을 다시 가져오세요.")
    }
    profile = plan
    dns = choice == .system ? [] : plan.dns
  }

  init(config: Data, options: [String: NSObject]?) throws {
    let option = options?["dnsChoice"]
    let choice = (option as? String).flatMap(DNSChoice.init(rawValue:))
    guard option == nil || choice != nil else { throw Notice("DNS 설정을 확인하세요.") }
    try self.init(Plan.inspect(config), choice: choice)
  }
}

struct Snapshot: Codable {
  let sent, received: UInt64
  let age, rtt: Int64
  let remote: String
}
