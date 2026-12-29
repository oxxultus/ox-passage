import Foundation

/// Only the selected service and non-secret identifiers cross the XPC boundary.
struct ProfileRemoval: Codable, Equatable, Sendable {
  static let prefix = "com.oxxultus.passage.l2tp."
  static let description = "Passage에서 만든 L2TP/IPsec VPN 구성입니다."
  let serviceID: String
  let name: String
  let profile: UUID
  let payload: UUID
  let installed: String
  var identifier: String { Self.prefix + profile.uuidString }
}

// Both ends must use the same Objective-C name even though they have separate modules.
@objc(PassageProfileManagement) protocol ProfileManagement {
  func review(_ serviceID: String, reply: @escaping (Data?) -> Void)
  func remove(_ confirmation: Data, reply: @escaping (Bool) -> Void)
}

enum ProfileService {
  static let app = "com.oxxultus.passage"
  static let agent = app + ".profiles"
  static func requirement(_ identifier: String) -> String {
    #"anchor apple generic and certificate leaf[subject.OU] = "R5HYV86AV6" and identifier "\#(identifier)""#
  }
}
