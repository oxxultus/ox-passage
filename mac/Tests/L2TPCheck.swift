import Foundation

actor TestL2TP: L2TPPort {
  private var items: [L2TPProfile] = []
  private var fail = false
  private(set) var commands: [L2TPProfile] = []
  private var target: ProfileRemoval?
  func setTarget(_ target: ProfileRemoval?) { self.target = target }
  func reviewRemoval(_ selected: L2TPProfile) -> ProfileRemoval? { target }
  func remove(_ confirmed: ProfileRemoval) -> Bool {
    guard target == confirmed else { return false }
    items.removeAll { $0.id == confirmed.serviceID }
    return true
  }

  func set(_ profiles: [L2TPProfile], fail: Bool = false) {
    items = profiles
    self.fail = fail
  }
  func profiles() throws -> [L2TPProfile] {
    if fail { throw Notice("test read failure") }
    return items
  }
  func request(_ selected: L2TPProfile) throws {
    guard items.contains(selected), selected.action != nil else { throw Notice("stale selection") }
    commands.append(selected)
  }
}

@MainActor func checkL2TP(
  _ model: Model, _ port: TestL2TP,
  snapshot: (Model, String) throws -> Void
) async throws {
  precondition(MacL2TP.usesIPSec(transport: "IPSec", hasIPSecSettings: false))
  precondition(MacL2TP.usesIPSec(transport: nil, hasIPSecSettings: true))
  precondition(!MacL2TP.usesIPSec(transport: nil, hasIPSecSettings: false))
  precondition(!MacL2TP.usesIPSec(transport: "IP", hasIPSecSettings: true))
  precondition(!MacL2TP.usesIPSec(transport: "unknown", hasIPSecSettings: true))
  func item(_ state: L2TPProfile.State) -> L2TPProfile {
    .init(id: "service-b", name: "연구실", state: state)
  }
  let idle = item(.disconnected)
  func cause(_ reason: Int, _ device: Int) -> L2TPFailure? {
    MacL2TP.failure(["PPP": ["LastCause": reason, "DeviceLastCause": device]])
  }
  precondition(cause(8, 2) == .noAnswer && cause(8, 1) == .address)
  precondition(cause(8, 5) == .protocolFailure && cause(8, 6) == .networkChanged)
  precondition(cause(19, 2) == .authentication && cause(5, 2) == nil && cause(8, 99) == nil)
  precondition(MacL2TP.failure(nil) == nil && MacL2TP.failure(["PPP": [:]]) == nil)
  var failed = idle
  failed.lastFailure = .noAnswer
  var fresh = L2TPRequest(selected: idle, submitted: .now)
  precondition(fresh.observe(failed, now: .now) == .failed(L2TPFailure.noAnswer.title))
  var retry = L2TPRequest(selected: failed, submitted: .now)
  precondition(retry.observe(failed, now: .now) == .waiting)
  print(
    "Passed: L2TP server, DNS, account authentication, cancellation and historical cause isolation")
  let starting = item(.connecting)
  let online = item(.connected)
  let stopping = item(.disconnecting)
  let other = L2TPProfile(id: "service-a", name: "집", state: .disconnected)
  let disabled = L2TPProfile(id: "service-c", name: "보관용", state: .disabled)
  let unavailable = L2TPProfile(id: "service-d", name: "외부 네트워크", state: .unavailable)
  let originalID = model.activeID
  let originalMesh = model.meshOn
  let originalTraffic = model.traffic?.age
  let initialCommands = await port.commands
  precondition(initialCommands.isEmpty && model.l2tp == .ready([]))
  model.screen = .profile(.l2tp(idle.id))
  try snapshot(model, "l2tp-empty")
  await port.set([idle])
  await model.refreshL2TP()
  try snapshot(model, "l2tp")
  let twinName = L2TPProfile(
    id: "service-a", name: "연구실", state: .disconnected, routes: ["10.24.0.128/25"])
  await port.set([idle, twinName])
  await model.refreshL2TP()
  model.toggleFavorite(.l2tp(idle.id))
  model.toggleFavorite(.tailscale)
  precondition(
    !model.isFavorite(.l2tp(twinName.id)) && model.isFavorite(.l2tp(idle.id))
      && model.isFavorite(.tailscale))
  precondition(model.catalog.filter { $0.id == .tailscale }.count == 1)
  model.filter = "L2TP"
  precondition(
    model.sidebarProfiles.count == 2
      && model.sidebarProfiles[0].name != model.sidebarProfiles[1].name)
  model.favoritesOnly = true
  precondition(model.sidebarProfiles.map(\.id) == [.l2tp(idle.id)])
  precondition(model.report.count > model.activeReport.count && model.activeReport.count == 0)
  model.filter = ""
  model.favoritesOnly = false
  await port.set([idle])
  await model.refreshL2TP()
  model.screen = .home
  try snapshot(model, "dashboard")
  model.screen = .ranges
  try snapshot(model, "compare")
  model.toggleFavorite(.l2tp(idle.id))
  model.select(.l2tp(idle.id))
  model.reload()
  precondition(model.screen == .profile(.l2tp(idle.id)))
  await port.set([idle, other, disabled, unavailable])
  await model.refreshL2TP()
  precondition(!model.canRequestL2TP(disabled) && !model.canRequestL2TP(unavailable))
  await model.changeL2TP(idle)
  precondition(!model.l2tpOn && model.l2tpRequest?.submitted != nil)
  await model.changeL2TP(idle)
  await model.changeL2TP(other)
  await port.set([starting, other, disabled])
  await model.refreshL2TP()
  precondition(model.canRequestL2TP(starting) && starting.action == .cancel)
  try snapshot(model, "l2tp-starting")
  await port.set([online, other, disabled, unavailable])
  await model.refreshL2TP()
  precondition(model.l2tpOn && model.l2tpRequest == nil && model.error == nil)
  precondition(model.entries.first?.title == "L2TP/IPsec 연결됨")
  precondition(model.entries.first?.profile == .l2tp(idle.id))
  let count = model.entries.count
  await model.refreshL2TP()
  precondition(model.entries.count == count)
  try snapshot(model, "l2tp-connected")
  await model.changeL2TP(online)
  await port.set([stopping])
  await model.refreshL2TP()
  precondition(!model.canRequestL2TP(stopping) && model.l2tpRequest != nil)
  await port.set([idle])
  await model.refreshL2TP()
  precondition(model.l2tpRequest == nil && !model.l2tpOn && model.error == nil)
  precondition(model.entries.first?.title == "L2TP/IPsec 연결 해제됨")

  // Removing the original service and reusing its name must not retarget a confirmation.
  let twin = L2TPProfile(id: "replacement", name: idle.name, state: .disconnected)
  await port.set([twin])
  await model.changeL2TP(idle)
  precondition(model.error == "stale selection" && model.l2tp == .ready([twin]))
  model.error = nil
  await port.set([idle])
  await model.refreshL2TP()
  await model.changeL2TP(idle)
  await port.set([starting])
  await model.refreshL2TP()
  await model.changeL2TP(starting)
  await port.set([idle])
  await model.refreshL2TP()
  precondition(model.error == nil && !model.l2tpOn && model.l2tpRequest == nil)
  await model.changeL2TP(idle)
  await port.set([starting])
  await model.refreshL2TP()
  await port.set([idle])
  await model.refreshL2TP()
  precondition(model.error == nil && model.l2tpFailure?.id == idle.id && model.l2tpRequest == nil)
  try snapshot(model, "l2tp-rejected")
  try await checkRemoval(model, port, idle, other, online, twinName)
  await port.set([], fail: true)
  await model.refreshL2TP()
  precondition(model.l2tp == .failed && !model.canRequestL2TP(idle))
  try snapshot(model, "l2tp-failed")
  await port.set([])
  await model.refreshL2TP()
  precondition(model.l2tp == .ready([]))
  let commands = await port.commands
  precondition(commands == [idle, online, idle, starting, idle])
  let time = ContinuousClock.now
  var request = L2TPRequest(selected: idle, submitted: time)
  precondition(request.observe(idle, now: time) == .waiting)
  guard case .failed = request.observe(idle, now: time.advanced(by: .seconds(46))) else {
    preconditionFailure("Missing timeout")
  }
  guard case .failed = request.observe(nil, now: time) else {
    preconditionFailure("Missing service should end the request")
  }
  precondition(
    model.activeID == originalID && model.meshOn == originalMesh
      && model.traffic?.age == originalTraffic)
  print(
    "Passed: L2TP list, connect, disconnect, cancel, duplicate guard, stale ID, failure, recovery, timeout and isolation"
  )
}
