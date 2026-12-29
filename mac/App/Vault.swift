import Foundation
import Security

struct Profile: Identifiable, Codable, Equatable {
  let id: UUID
  var name: String
  var starred: Bool
  let plan: Plan
  var dnsChoice: DNSChoice?

  func verify(_ config: Data) throws {
    guard try Plan.inspect(config) == plan else {
      throw Notice("설정이 변경됐어요. 파일을 다시 가져오세요.")
    }
    _ = try TunnelPlan(plan, choice: dnsChoice)
  }

  func startOptions(config: Data) -> [String: NSObject] {
    var options: [String: NSObject] = [
      "config": config as NSData, "profile": id.uuidString as NSString,
    ]
    if let dnsChoice { options["dnsChoice"] = dnsChoice.rawValue as NSString }
    return options
  }
}

protocol ProfileStore {
  func list() throws -> [Profile]
  func insert(_ profile: Profile, config: Data) throws
  func change(_ profile: Profile) throws
  func replace(_ profile: Profile, config: Data) throws
  func config(_ id: UUID) throws -> Data
  func remove(_ id: UUID) throws
}

// Store the original file and the index in one Keychain item. Listing does not
// request password data. Metadata changes never rewrite the password.
struct KeychainStore: ProfileStore {
  var service = "com.oxxultus.passage.wireguard.v1"
  private func query(_ id: UUID? = nil) -> [String: Any] {
    var q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecUseDataProtectionKeychain as String: true, kSecAttrSynchronizable as String: false,
    ]
    if let id { q[kSecAttrAccount as String] = id.uuidString }
    return q
  }
  private func require(_ status: OSStatus) throws {
    if status != errSecSuccess {
      throw Notice("키체인에 접근할 수 없어요. 로그인 키체인의 잠금과 접근 권한을 확인하세요. (\(status))")
    }
  }
  func list() throws -> [Profile] {
    var q = query()
    q[kSecReturnAttributes as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitAll
    var result: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &result)
    if status == errSecItemNotFound { return [] }
    try require(status)
    guard let rows = result as? [[String: Any]] else { throw Notice("프로필 목록을 읽을 수 없어요.") }
    return try rows.map { item in
      guard let data = item[kSecAttrGeneric as String] as? Data,
        let entry = try? JSONDecoder().decode(Profile.self, from: data),
        entry.id.uuidString == item[kSecAttrAccount as String] as? String
      else {
        throw Notice("프로필 정보를 읽지 못했어요. 키체인 항목을 확인하세요.")
      }
      return entry
    }
  }
  func insert(_ profile: Profile, config: Data) throws {
    try profile.verify(config)
    var q = query(profile.id)
    q[kSecAttrGeneric as String] = try JSONEncoder().encode(profile)
    q[kSecAttrLabel as String] = "Passage • WireGuard"
    q[kSecValueData as String] = config
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    try require(SecItemAdd(q as CFDictionary, nil))
  }
  func config(_ id: UUID) throws -> Data {
    var q = query(id)
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    try require(SecItemCopyMatching(q as CFDictionary, &result))
    guard let bytes = result as? Data else { throw Notice("설정을 읽을 수 없어요.") }
    return bytes
  }
  func change(_ profile: Profile) throws {
    let attrs = [kSecAttrGeneric as String: try JSONEncoder().encode(profile)]
    try require(SecItemUpdate(query(profile.id) as CFDictionary, attrs as CFDictionary))
  }
  func replace(_ profile: Profile, config: Data) throws {
    try profile.verify(config)
    // Update the key material and its validated public index atomically.
    let attrs = [
      kSecAttrGeneric as String: try JSONEncoder().encode(profile),
      kSecValueData as String: config,
    ]
    try require(SecItemUpdate(query(profile.id) as CFDictionary, attrs as CFDictionary))
  }
  func remove(_ id: UUID) throws { try require(SecItemDelete(query(id) as CFDictionary)) }
}

final class Pending: Identifiable {
  let id = UUID()
  let file: String
  let plan: Plan
  private(set) var bytes: Data
  init(_ url: URL) throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL, url.pathExtension.lowercased() == "conf" else {
      throw Notice("확장자가 .conf인 파일을 선택하세요.")
    }
    let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
    guard fd >= 0 else { throw Notice("설정 파일을 열 수 없어요.") }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size > 0, info.st_size <= 65536,
      let data = try handle.read(upToCount: 65537), data.count == info.st_size
    else {
      throw Notice("비어 있지 않은 64KB 이하의 일반 설정 파일을 선택하세요.")
    }
    plan = try Plan.inspect(data)
    file = url.lastPathComponent
    bytes = data
  }
  deinit { bytes.resetBytes(in: 0..<bytes.count) }
}
