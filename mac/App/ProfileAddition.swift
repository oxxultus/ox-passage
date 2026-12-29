import Foundation
import Network

enum ProfileAddition {
  case choose
  case wireGuard(Pending)
  case l2tp
  case sending
  case approval(String)
}

@MainActor protocol ProfileInstaller {
  func submit(_ configuration: Data) async throws
}

/// Held only while the sheet is open. Never persist a draft or put it in history.
struct L2TPDraft {
  var name = ""
  var server = ""
  var account = ""
  var password = ""
  var secret = ""

  enum Field: CaseIterable {
    case name, server, account, password, secret
  }

  var profileName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var host: String { server.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var user: String { account.trimmingCharacters(in: .whitespacesAndNewlines) }

  private static func validHost(_ value: String) -> Bool {
    guard !value.isEmpty, value.utf8.count <= 253, !value.contains("%") else { return false }
    if IPv4Address(value) != nil || IPv6Address(value) != nil { return true }
    let labels = value.split(separator: ".", omittingEmptySubsequences: false)
    return labels.last?.contains(where: { $0.isLetter }) == true
      && labels.allSatisfy {
        !$0.isEmpty && $0.utf8.count <= 63 && $0.first != "-" && $0.last != "-"
          && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
      }
  }

  func issue(_ field: Field, existing: [L2TPProfile]) -> String? {
    let value: String
    switch field {
    case .name: value = profileName
    case .server: value = host
    case .account: value = user
    case .password: value = password
    case .secret: value = secret
    }
    if value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
      return "줄바꿈과 제어 문자를 제거하세요."
    }
    switch field {
    case .name:
      if value.isEmpty || value.count > 50 { return "이름을 1~50자로 입력하세요." }
      if existing.contains(where: { $0.name.localizedCaseInsensitiveCompare(value) == .orderedSame }
      ) {
        return "이미 등록된 L2TP 이름이에요. 다른 이름을 입력하세요."
      }
    case .server:
      if !Self.validHost(value) { return "포트와 경로를 제외한 도메인 또는 IP 주소를 입력하세요." }
    case .account:
      if value.isEmpty { return "계정 이름을 입력하세요." }
    case .secret:
      if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return "VPN 관리자에게 받은 공유 키를 입력하세요."
      }
    case .password: break
    }
    if value.utf8.count > 1024 { return "입력값이 너무 길어요. 다시 확인하세요." }
    return nil
  }

  func configuration(existing: [L2TPProfile]) throws -> Data {
    for field in Field.allCases {
      if let message = issue(field, existing: existing) { throw Notice(message) }
    }
    // A new identifier per installation avoids updating unrelated managed profiles.
    let uuid = UUID().uuidString
    let identifier = ProfileRemoval.prefix + uuid
    var ppp = ["AuthName": user, "CommRemoteAddress": host]
    if !password.isEmpty { ppp["AuthPassword"] = password }
    let ipsec: [String: Any] = [
      "AuthenticationMethod": "SharedSecret", "LocalIdentifierType": "KeyID",
      "SharedSecret": Data(secret.utf8),
    ]
    let vpn: [String: Any] = [
      "PayloadType": "com.apple.vpn.managed", "PayloadVersion": 1,
      "PayloadIdentifier": identifier + ".vpn", "PayloadUUID": UUID().uuidString,
      "PayloadDisplayName": profileName, "UserDefinedName": profileName, "VPNType": "L2TP",
      "PPP": ppp, "IPSec": ipsec, "IPv4": ["OverridePrimary": 0],
    ]
    let configuration: [String: Any] = [
      "PayloadType": "Configuration", "PayloadVersion": 1, "PayloadUUID": uuid,
      "PayloadIdentifier": identifier, "PayloadDisplayName": profileName,
      "PayloadDescription": ProfileRemoval.description,
      "PayloadContent": [vpn],
    ]
    return try PropertyListSerialization.data(
      fromPropertyList: configuration, format: .xml, options: 0)
  }
}
