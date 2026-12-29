import Foundation
import SystemConfiguration

/// Only the current, uniquely named, disconnected PPP/L2TP service may be removed.
struct ServiceSnapshot {
  let id: String
  let name: String
  let server: String?

  static func disconnected(_ selected: String) -> Self? {
    guard let prefs = SCPreferencesCreate(nil, "Passage" as CFString, nil),
      let location = SCNetworkSetCopyCurrent(prefs),
      let services = SCNetworkSetCopyServices(location) as? [SCNetworkService],
      let service = services.first(where: {
        SCNetworkServiceGetServiceID($0) as String? == selected
      }),
      SCNetworkServiceGetEnabled(service),
      let name = SCNetworkServiceGetName(service) as String?,
      services.filter({ SCNetworkServiceGetName($0) as String? == name }).count == 1,
      let ppp = SCNetworkServiceGetInterface(service),
      SCNetworkInterfaceGetInterfaceType(ppp) == kSCNetworkInterfaceTypePPP,
      let underlying = SCNetworkInterfaceGetInterface(ppp),
      SCNetworkInterfaceGetInterfaceType(underlying) == kSCNetworkInterfaceTypeL2TP,
      let connection = SCNetworkConnectionCreateWithServiceID(nil, selected as CFString, nil, nil),
      SCNetworkConnectionGetStatus(connection) == .disconnected
    else { return nil }
    let configuration = SCNetworkInterfaceGetConfiguration(ppp) as NSDictionary?
    return Self(
      id: selected, name: name, server: configuration?[kSCPropNetPPPCommRemoteAddress] as? String)
  }
}

struct ProfileOperations {
  var list: () -> InstalledConfigurations?
  var lookup: (String) -> ServiceSnapshot?
  var erase: (ProfileRemoval) -> Bool

  func review(_ serviceID: String) -> ProfileRemoval? {
    guard let catalog = list(), let service = lookup(serviceID) else { return nil }
    return catalog.target(serviceID: service.id, name: service.name, server: service.server)
  }

  func remove(_ expected: ProfileRemoval) -> Bool {
    // Always resolve from live system data after user confirmation, never from the client's input.
    guard let fresh = review(expected.serviceID), fresh == expected, erase(fresh),
      let after = list()
    else { return false }
    return !after.contains(fresh)
  }
}
