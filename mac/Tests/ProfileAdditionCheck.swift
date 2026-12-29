import SwiftUI

@MainActor final class TestInstaller: ProfileInstaller {
  var fail = false
  var submissions = 0
  func submit(_ configuration: Data) async throws {
    submissions += 1
    if fail { throw Notice("test handoff failure") }
    precondition(!configuration.isEmpty)
  }
}

@MainActor func checkProfileAddition(
  _ model: Model, _ port: TestL2TP, _ installer: TestInstaller
) async throws {
  let original = model.entries.count
  model.beginAddition()
  guard case .choose = model.addition else { fatalError() }
  try sheetSnapshot(AddProfileSheet(m: model), "choose")
  model.addition = .l2tp
  model.beginAddition()
  guard case .l2tp = model.addition else { fatalError() }
  let draft = L2TPDraft(
    name: " Studio ", server: "vpn.example.com", account: " tester ", password: " a<& ",
    secret: " 키<& ")
  try sheetSnapshot(L2TPForm(m: model, draft: draft), "l2tp")
  let duplicate = L2TPProfile(id: "one", name: "STUDIO", state: .disconnected)
  precondition(draft.issue(.name, existing: [duplicate]) != nil)
  for field in L2TPDraft.Field.allCases where field != .password {
    precondition(L2TPDraft().issue(field, existing: []) != nil)
  }
  for host in ["vpn.example.com", "192.0.2.4", "2001:db8::1", "host-1"] {
    precondition(L2TPDraft(server: host).issue(.server, existing: []) == nil)
  }
  for host in [
    "https://vpn.example.com", "vpn:123", "host/path", "999.0.0.1", "a..b", "-vpn", "x y",
    "user@host",
  ] {
    precondition(L2TPDraft(server: host).issue(.server, existing: []) != nil)
  }
  precondition(L2TPDraft(secret: "a\nb").issue(.secret, existing: []) != nil)
  precondition(L2TPDraft(password: "a\0b").issue(.password, existing: []) != nil)

  func payload(_ configuration: Data) throws -> [String: Any] {
    let root =
      try PropertyListSerialization.propertyList(from: configuration, format: nil) as! [String: Any]
    precondition(root["PayloadType"] as? String == "Configuration")
    let items = root["PayloadContent"] as! [[String: Any]]
    precondition(items.count == 1)
    return items[0]
  }
  let bytes = try draft.configuration(existing: [])
  let vpn = try payload(bytes)
  precondition(vpn["PayloadType"] as? String == "com.apple.vpn.managed")
  precondition(vpn["UserDefinedName"] as? String == "Studio" && vpn["VPNType"] as? String == "L2TP")
  precondition(
    vpn["OnDemandEnabled"] == nil && (vpn["IPv4"] as? [String: Int])?["OverridePrimary"] == 0)
  let ppp = vpn["PPP"] as! [String: String]
  precondition(
    ppp["AuthName"] == "tester" && ppp["AuthPassword"] == draft.password
      && ppp["CommRemoteAddress"] == draft.server)
  let auth = vpn["IPSec"] as! [String: Any]
  precondition(
    auth["AuthenticationMethod"] as? String == "SharedSecret"
      && auth["SharedSecret"] as? Data == Data(draft.secret.utf8))
  var optional = draft
  optional.password = ""
  let second = try payload(optional.configuration(existing: []))
  precondition((second["PPP"] as? [String: String])?["AuthPassword"] == nil)
  precondition(second["PayloadIdentifier"] as? String != vpn["PayloadIdentifier"] as? String)
  try await checkStaging(bytes)

  for failedRead in [false, true] {
    await port.set([duplicate], fail: failedRead)
    do {
      try await model.submitL2TP(draft)
      fatalError()
    } catch is Notice {}
    guard case .l2tp = model.addition else { fatalError() }
    precondition(installer.submissions == 0)
  }
  await port.set([])
  installer.fail = true
  do {
    try await model.submitL2TP(draft)
    fatalError()
  } catch is Notice {}
  guard case .l2tp = model.addition else { fatalError() }
  installer.fail = false
  try await model.submitL2TP(draft)
  try await model.submitL2TP(draft)
  guard case .approval("Studio") = model.addition else { fatalError() }
  precondition(installer.submissions == 2 && model.screen == .home && model.l2tp.items.isEmpty)
  try sheetSnapshot(AddProfileSheet(m: model), "approval")
  await port.set([.init(id: "added", name: "Studio", state: .disconnected)])
  await model.refreshL2TP()
  try sheetSnapshot(AddProfileSheet(m: model), "listed")
  let commands = await port.commands
  precondition(
    commands.isEmpty && model.entries.count == original && model.profiles.isEmpty
      && model.l2tp.items.count == 1)
  model.addition = nil
  model.screen = .home
  await port.set([])
  await model.refreshL2TP()
  print(
    "Passed: profile selection, L2TP payload, staging, duplicate and failure handling, approval without connecting"
  )
}

@MainActor private func checkStaging(_ bytes: Data) async throws {
  let fm = FileManager.default
  let root = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(
    ".work/tmp/" + UUID().uuidString)
  try fm.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  var staged: URL?
  var fail = true
  let installer = MacProfileInstaller(root: root, lifetime: .milliseconds(80)) { file in
    staged = file
    let mode = try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as! NSNumber
    let directoryMode =
      try fm.attributesOfItem(atPath: file.deletingLastPathComponent().path)[.posixPermissions]
      as! NSNumber
    let data = try Data(contentsOf: file)
    precondition(mode.intValue == 0o600 && directoryMode.intValue == 0o700 && data == bytes)
    if fail { throw CocoaError(.fileReadUnknown) }
  }
  do {
    try await installer.submit(bytes)
    fatalError()
  } catch is Notice {}
  precondition(!fm.fileExists(atPath: staged!.path))
  fail = false
  try await installer.submit(bytes)
  precondition(fm.fileExists(atPath: staged!.path))
  try await Task.sleep(for: .milliseconds(240))
  precondition(!fm.fileExists(atPath: staged!.path))
  try await installer.submit(bytes)
  let previous = staged!
  let next = MacProfileInstaller(root: root) { _ in fatalError() }
  precondition(!fm.fileExists(atPath: previous.path))
  let link = previous.deletingLastPathComponent()
  let sentinel = root.appendingPathComponent(previous.lastPathComponent)
  try Data().write(to: sentinel)
  try fm.createSymbolicLink(at: link, withDestinationURL: root)
  do {
    try await next.submit(bytes)
    fatalError()
  } catch is Notice {}
  precondition(fm.fileExists(atPath: sentinel.path))
}

@MainActor func sheetSnapshot<V: View>(_ view: V, _ label: String) throws {
  guard CommandLine.arguments.contains("--screenshots") else { return }
  let host = NSHostingView(
    rootView: view.environment(\.colorScheme, .light).tint(Color.passage).fixedSize())
  let window = NSWindow(
    contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless],
    backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  host.displayIfNeeded()
  let bmp = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
  host.cacheDisplay(in: host.bounds, to: bmp)
  try bmp.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: ".work/actual-add-\(label).png"))
  window.orderOut(nil)
}
