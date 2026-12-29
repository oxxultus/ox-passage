import Foundation

/// Scope the lookup to one user and one single-payload Passage configuration.
/// A display name is never passed to the removal command.
struct InstalledConfigurations {
  typealias Row = [String: Any]
  private let rows: [Row]

  init?(data: Data, user: String) {
    guard
      let list = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: [Row]], list.isEmpty || list[user] != nil
    else { return nil }
    rows = list[user] ?? []
  }

  func contains(_ target: ProfileRemoval) -> Bool {
    rows.contains { ($0["ProfileIdentifier"] as? String) == target.identifier }
  }

  func target(serviceID: String, name: String, server: String?) -> ProfileRemoval? {
    let matches = rows.filter { $0["ProfileDisplayName"] as? String == name }
    guard !name.isEmpty, matches.count == 1, let row = matches.first,
      row["ProfileType"] as? String == "Configuration", row["ProfileVersion"] as? Int == 1,
      row["ProfileDescription"] as? String == ProfileRemoval.description,
      row["ProfileRemovalDisallowed"] as? Bool != true,
      row["ProfileIsManaged"] as? Bool != true,
      let date = row["ProfileInstallDate"] as? String, !date.isEmpty,
      let uuid = row["ProfileUUID"] as? String, let root = UUID(uuidString: uuid),
      let id = row["ProfileIdentifier"] as? String, id == ProfileRemoval.prefix + root.uuidString,
      rows.filter({ $0["ProfileIdentifier"] as? String == id }).count == 1,
      let items = row["ProfileItems"] as? [Row], items.count == 1, let vpn = items.first,
      vpn["PayloadType"] as? String == "com.apple.vpn.managed",
      vpn["PayloadIdentifier"] as? String == id + ".vpn", vpn["PayloadVersion"] as? Int == 1,
      let child = vpn["PayloadUUID"] as? String, let payload = UUID(uuidString: child)
    else { return nil }
    // macOS can omit payload details from the summary. Reject any disagreement.
    if let body = vpn["PayloadContent"] as? Row {
      if let type = body["VPNType"] as? String, type != "L2TP" { return nil }
      if let display = body["UserDefinedName"] as? String, display != name { return nil }
      if let ppp = body["PPP"] as? Row, let remote = ppp["CommRemoteAddress"] as? String,
        let server, remote != server
      {
        return nil
      }
    }
    return ProfileRemoval(
      serviceID: serviceID, name: name, profile: root,
      payload: payload, installed: date)
  }
}
