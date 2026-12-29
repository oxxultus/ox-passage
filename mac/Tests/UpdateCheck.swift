import SwiftUI

@MainActor func checkConfigurationEditor(_ mesh: Tailnet, _ bytes: Data) async throws {
  let psk = Data(repeating: 22, count: 32).base64EncodedString()
  let key = Data(repeating: 11, count: 32).base64EncodedString()
  let config = Data(
    (String(decoding: bytes, as: UTF8.self) + "\nPresharedKey=\(psk) # test\n")
      .replacingOccurrences(of: "\n", with: "\r\n").utf8)
  let store = TestStore(bytes: config)
  let item = Profile(id: UUID(), name: "개발 환경", starred: true, plan: try Plan.inspect(config))
  try store.insert(item, config: config)
  let model = Model(
    store: store, vpn: TestVPN(), mesh: TestMesh(mesh), l2tp: TestL2TP(),
    installer: TestInstaller(), favoriteStore: TestFavorites())
  await model.start()
  model.select(item)
  let draft = try model.editConfig(item)
  precondition(!draft.masked.contains(key) && !draft.masked.contains(psk))
  let unchanged = try draft.restore(draft.masked)
  precondition(unchanged == config)
  try sheetSnapshot(ConfigurationEditor(m: model, draft: draft), "editor")
  for invalid in [
    draft.masked + "\nPostUp = echo",
    draft.masked.replacingOccurrences(of: "<private-key>", with: "<preshared-key>"),
    draft.masked.replacingOccurrences(of: "192.0.2.8:51820", with: "bad"),
    String(repeating: "x", count: 65537),
  ] {
    do {
      try model.saveConfig(draft, text: invalid, choice: .file)
      fatalError("invalid config")
    } catch is Notice {}
    precondition(store.bytes == config && store.items == [item])
  }
  let edited = draft.masked.replacingOccurrences(of: "10.24.0.3", with: "1.1.1.1")
    .replacingOccurrences(of: "192.0.2.8", with: "192.0.2.18")
  store.rejectChanges = true
  do {
    try model.saveConfig(draft, text: edited, choice: .system)
    fatalError()
  } catch is Notice {}
  precondition(store.items == [item] && store.bytes == config)
  store.rejectChanges = false
  await model.connect(item)
  precondition((try? model.editConfig(item)) == nil)
  do {
    try model.saveConfig(draft, text: edited, choice: .system)
    fatalError()
  } catch is Notice {}
  model.disconnect()
  try model.saveConfig(draft, text: edited, choice: .system)
  let saved = model.selected!
  precondition(saved.starred && saved.id == item.id && saved.name == item.name)
  precondition(saved.dnsChoice == .system && saved.plan.host == "192.0.2.18")
  precondition(String(decoding: store.bytes, as: UTF8.self).contains(psk))
  try saved.verify(store.bytes)
  do {
    try model.saveConfig(draft, text: edited, choice: .file)
    fatalError()
  } catch is Notice {}
  print(
    "Passed: masked keys, CRLF roundtrip, editor validation, atomic failure, active and stale guards, DNS choice"
  )
}

func checkCatalog() throws {
  typealias Row = [String: Any]
  let root = UUID()
  let child = UUID()
  let id = ProfileRemoval.prefix + root.uuidString
  let server = "vpn.example.org"
  let name = "연구실"
  let body: Row = [
    "VPNType": "L2TP", "UserDefinedName": name, "PPP": ["CommRemoteAddress": server],
  ]
  let vpn: Row = [
    "PayloadIdentifier": id + ".vpn", "PayloadUUID": child.uuidString,
    "PayloadType": "com.apple.vpn.managed", "PayloadVersion": 1, "PayloadContent": body,
  ]
  let profile: Row = [
    "ProfileUUID": root.uuidString, "ProfileType": "Configuration",
    "ProfileIdentifier": id, "ProfileDescription": ProfileRemoval.description,
    "ProfileDisplayName": name, "ProfileVersion": 1, "ProfileInstallDate": "2026",
    "ProfileItems": [vpn],
  ]
  func catalog(_ items: [Row], user: String = "test") -> InstalledConfigurations? {
    let data = try! PropertyListSerialization.data(
      fromPropertyList: [user: items], format: .xml, options: 0)
    return InstalledConfigurations(data: data, user: "test")
  }
  var records = catalog([profile])
  var service: ServiceSnapshot? = .init(id: "service-b", name: name, server: server)
  var calls: [String] = []
  let operations = ProfileOperations(
    list: { records }, lookup: { _ in service },
    erase: {
      calls.append($0.identifier)
      records = catalog([])
      return true
    })
  let target = operations.review("service-b")!
  precondition(target.payload == child && target.profile == root && calls.isEmpty)
  precondition(catalog([profile], user: "_computerlevel") == nil)
  for amendment: Row in [
    ["ProfileItems": [vpn, vpn]], ["ProfileIdentifier": id + ".fake"],
    ["ProfileInstallDate": "changed"], ["ProfileRemovalDisallowed": true],
    ["ProfileItems": [vpn.merging(["PayloadIdentifier": "other"]) { _, b in b }]],
    ["ProfileItems": [vpn.merging(["PayloadContent": ["VPNType": "IPSec"]]) { _, b in b }]],
    ["ProfileDescription": "other"],
  ] {
    records = catalog([profile.merging(amendment) { _, b in b }])
    precondition(!operations.remove(target))
  }
  records = catalog([profile, profile])
  precondition(!operations.remove(target))
  records = catalog([profile])
  let idle = service
  service = nil
  precondition(!operations.remove(target) && calls.isEmpty)
  service = idle
  precondition(operations.remove(target) && calls == [id] && !operations.remove(target))
  print(
    "Passed: individual current-user configuration identity, stale, ambiguous, protected and foreign rejection"
  )
}

@MainActor func checkRemoval(
  _ model: Model, _ port: TestL2TP, _ idle: L2TPProfile,
  _ other: L2TPProfile, _ online: L2TPProfile, _ twin: L2TPProfile
) async throws {
  let key = ProfileID.l2tp(idle.id)
  model.select(key)
  model.toggleFavorite(key)
  let confirmed = ProfileRemoval(
    serviceID: idle.id, name: idle.name, profile: UUID(),
    payload: UUID(), installed: "today")
  let foreign = try await model.reviewL2TP(idle)
  precondition(foreign == nil)
  await port.setTarget(confirmed)
  let review = try await model.reviewL2TP(idle)
  precondition(review == confirmed && model.l2tp.items == [idle])
  await port.set([idle, twin])
  await model.refreshL2TP()
  precondition(!model.canRemoveL2TP(idle))
  await port.set([online])
  await model.refreshL2TP()
  do {
    try await model.removeL2TP(idle, confirmed: confirmed)
    fatalError()
  } catch is Notice {}
  await port.set([idle, other])
  await model.refreshL2TP()
  await port.setTarget(nil)
  do {
    try await model.removeL2TP(idle, confirmed: confirmed)
    fatalError()
  } catch is Notice {}
  precondition(
    model.isFavorite(key) && model.l2tp.items == [idle, other] && model.removingL2TP == nil)
  await port.setTarget(confirmed)
  try await model.removeL2TP(idle, confirmed: confirmed)
  precondition(model.l2tp.items == [other] && model.screen == .home && !model.isFavorite(key))
  precondition(!model.entries.contains { $0.profile == key })
  model.screen = .profile(key)
  print("Passed: mock removal confirmation, failure, connected guard, scoped cleanup")
}
