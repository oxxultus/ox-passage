import NetworkExtension
import SwiftUI

func checkLegacyDNS(plan: Plan, config: Data) throws {
  let p = Profile(id: UUID(), name: "Legacy", starred: false, plan: plan)
  let metadata = try JSONEncoder().encode(p)
  let text = String(decoding: metadata, as: UTF8.self)
  precondition(!text.contains("dnsChoice") && !text.contains("outsideDNS"))
  let restored = try JSONDecoder().decode(Profile.self, from: metadata)
  try restored.verify(config)
  let legacy = try TunnelPlan(config: config, options: restored.startOptions(config: config))
  precondition(legacy.dns == plan.dns && !plan.needsDNSChoice)
  precondition((try? TunnelPlan(plan, choice: .system)) == nil)
}

@MainActor func checkSplitDNS(_ mesh: Tailnet) async throws {
  // Synthetic keys and documentation networks only. No real Keychain, sockets or VPNs.
  let source = """
    [Interface]
    PrivateKey = \(Data(repeating: 11, count: 32).base64EncodedString())
    Address = 10.8.0.8/24
    DNS = 1.1.1.1
    MTU = 1420

    [Peer]
    PublicKey = \(Data(repeating: 12, count: 32).base64EncodedString())
    PresharedKey = \(Data(repeating: 13, count: 32).base64EncodedString())
    AllowedIPs = 192.168.1.0/24, 10.8.0.0/24, 192.0.2.0/24, 198.51.100.0/24, 10.11.32.0/24, 10.11.33.0/24, 203.0.113.0/24
    PersistentKeepalive = 0
    Endpoint = 192.0.2.225:51820
    """
  let bytes = Data(("\u{feff}" + source.replacingOccurrences(of: "\n", with: "\r\n")).utf8)
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    .appendingPathComponent("Studio.conf")
  try FileManager.default.createDirectory(
    at: file.deletingLastPathComponent(), withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
  try bytes.write(to: file)
  let store = TestStore(bytes: bytes)
  let vpn = TestVPN()
  let model = Model(
    store: store, vpn: vpn, mesh: TestMesh(mesh), l2tp: TestL2TP(),
    installer: TestInstaller(), favoriteStore: TestFavorites())
  await model.start()
  model.prepare(file)
  guard let pending = model.pending else { fatalError("Split tunnel import rejected") }
  let plan = pending.plan
  precondition(pending.bytes == bytes && plan.outsideDNS == ["1.1.1.1"] && plan.dns == ["1.1.1.1"])
  precondition(plan.mtu == 1420 && plan.keepalive == nil)
  precondition(plan.dnsNotice(.file).contains("1.1.1.1"))
  precondition((try? TunnelPlan(config: bytes, options: nil)) == nil)
  precondition(
    (try? TunnelPlan(config: bytes, options: ["dnsChoice": "unknown" as NSString])) == nil)
  try sheetSnapshot(AddProfileSheet(m: model), "split-dns")
  model.save("Studio")
  precondition(model.pending != nil && store.items.isEmpty)
  model.save("Studio", dnsChoice: .file)
  guard let saved = model.selected else { fatalError() }
  let metadata = try JSONEncoder().encode(saved)
  let restored = try JSONDecoder().decode(Profile.self, from: metadata)
  precondition(restored == saved && restored.dnsChoice == .file && vpn.starts == 0)
  let unchanged = try Data(contentsOf: file)
  precondition(unchanged == bytes)
  try FileManager.default.removeItem(at: file)
  await model.connect(restored)
  guard let first = vpn.lastTunnel else { fatalError() }
  let settings = first.settings(remote: plan.host)
  precondition(
    settings.dnsSettings?.servers == ["1.1.1.1"] && settings.dnsSettings?.matchDomains == [""])
  let network = settings.ipv4Settings!
  precondition(network.excludedRoutes?.map(\.destinationAddress) == [plan.host])
  precondition(network.includedRoutes?.count == plan.allowed.count)
  precondition(network.includedRoutes?.contains { $0.destinationAddress == "1.1.1.1" } == false)
  model.change(saved, dnsChoice: .system)
  precondition(model.selected?.dnsChoice == .file)
  model.disconnect()
  model.change(saved, dnsChoice: .system)
  model.change(saved, name: "Studio Mac")
  model.reload()
  guard let changed = model.selected else { fatalError() }
  precondition(changed.dnsChoice == .system && changed.plan == saved.plan)
  let updated = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(changed))
  await model.connect(saved)
  precondition(vpn.starts == 1)
  await model.connect(updated)
  guard let second = vpn.lastTunnel else { fatalError() }
  precondition(
    vpn.starts == 2 && second.profile == plan
      && second.settings(remote: plan.host).dnsSettings == nil)
  model.disconnect()
  // File selection follows the same Pending path as dropping the file.
  try bytes.write(to: file)
  model.beginAddition()
  model.addition = .wireGuard(try Pending(file))
  model.save("Second", dnsChoice: .system)
  precondition(model.selected?.dnsChoice == .system && vpn.starts == 2)
  let mixed = try Plan.inspect(
    Data(source.replacingOccurrences(of: "1.1.1.1", with: "10.8.0.1, 1.1.1.1, 2001:db8::53").utf8))
  precondition(mixed.outsideDNS == ["1.1.1.1", "2001:db8::53"])
  let mixedTunnel = try TunnelPlan(mixed, choice: .file)
  precondition(mixedTunnel.dns == ["10.8.0.1", "1.1.1.1", "2001:db8::53"])
  print(
    "Passed: unmodified split DNS import, legacy profiles, consent, persistence, network settings and reconnect"
  )
}
