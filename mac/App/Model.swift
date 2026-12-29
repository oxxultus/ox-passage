import SwiftUI

enum Screen: Hashable {
  case home
  case profile(ProfileID)
  case usage, history, settings, ranges
  var isProfile: Bool {
    if case .profile = self { return true }
    return false
  }
  var isL2TP: Bool {
    if case .profile(.l2tp) = self { return true }
    return false
  }
}
enum Pane: String, CaseIterable {
  case overview = "개요"
  case routes = "라우팅"
  case history = "연결 기록"
}
enum MeshState {
  case loading
  case loaded(Tailnet)
  case failure(String, Bool)
  var value: Tailnet? {
    if case .loaded(let t) = self { return t }
    return nil
  }
}
struct Entry: Identifiable {
  let id = UUID(), time = Date()
  let profile: ProfileID?
  let title, detail, symbol: String
}
struct Rate: Identifiable {
  let id = UUID(), time: Date
  let down, up: Double
}

@MainActor final class Model: ObservableObject {
  private let store: ProfileStore
  private let vpn: VPNPort
  private let meshPort: MeshPort
  private let l2tpPort: L2TPPort
  private var l2tpRead: UUID?
  @Published private(set) var l2tp = L2TPList.loading
  @Published private(set) var l2tpRequest: L2TPRequest?
  @Published private(set) var removingL2TP: String?
  @Published private(set) var l2tpFailure: (id: String, message: String)?
  var l2tpOn: Bool { l2tp.items.contains { $0.state == .connected } }
  private var loaded = false
  private var sampleTime: Date?
  private var requestAt: Date?
  @Published var profiles: [Profile] = []
  @Published private(set) var report = RouteReport([:])
  @Published private(set) var activeReport = RouteReport([:])

  private func updateReports() {
    var input: [ProfileID: [String]] = [:]
    var active: [ProfileID: [String]] = [:]
    if vaultError == nil {
      for p in profiles {
        input[.wireGuard(p.id)] = p.plan.allowed
        if activeID == p.id && link == .online { active[.wireGuard(p.id)] = p.plan.allowed }
      }
    }
    for p in l2tp.items {
      input[.l2tp(p.id)] = p.routes
      if p.state == .connected { active[.l2tp(p.id)] = p.routes }
    }
    if let net = mesh.value {
      input[.tailscale] = ["100.64.0.0/10", "fd7a:115c:a1e0::/48"] + net.primaryRoutes
      if meshOn { active[.tailscale] = input[.tailscale] }
    }
    if report.input != input { report = RouteReport(input) }
    if activeReport.input != active { activeReport = RouteReport(active) }
  }
  @Published var screen = Screen.home
  @Published var pane = Pane.overview
  let favoriteStore: FavoriteStore
  @Published var externalFavorites: Set<String>
  @Published var profileIcons: [String: ProfileIconChoice] = ProfileIconChoice.load()
  @Published var iconPicker: ProfileID?
  @Published var showingSetup = false
  @Published private(set) var extensionState = ExtensionState.checking
  @Published private(set) var installingExtension = false
  private var extensionRead: UUID?
  private let installer: ProfileInstaller
  @Published var addition: ProfileAddition?
  var pending: Pending? {
    if case .wireGuard(let item) = addition { return item }
    return nil
  }
  var submitting: Bool {
    if case .sending = addition { return true }
    return false
  }
  @Published var error: String?
  @Published var vaultError: String?
  @Published var link = Link.idle
  @Published var activeID: UUID?
  @Published var systemStartHint: WireGuardStartHint?
  private var externalStart: WireGuardStartHint?
  @Published var since: Date?
  @Published var traffic: Snapshot?
  @Published var rates: [Rate] = []
  @Published var entries: [Entry] = []
  @Published var mesh = MeshState.loading
  @Published var meshBusy = false
  @Published var refreshing = false
  @Published var filter = ""
  @Published var favoritesOnly = false

  var vpnReady: Bool { vpn.available }
  var selected: Profile? {
    guard case .profile(.wireGuard(let id)) = screen else { return nil }
    return profiles.first { $0.id == id }
  }
  var connected: Profile? { profiles.first { $0.id == activeID } }
  var meshOn: Bool { mesh.value?.state == .running }
  var conflict: Bool { connected?.plan.overlaps_mesh == true && meshOn }

  init(
    store: ProfileStore, vpn: VPNPort, mesh: MeshPort, l2tp: L2TPPort, installer: ProfileInstaller,
    favoriteStore: FavoriteStore
  ) {
    self.store = store
    self.vpn = vpn
    self.meshPort = mesh
    self.l2tpPort = l2tp
    self.favoriteStore = favoriteStore
    self.externalFavorites = favoriteStore.read()
    self.installer = installer
    vpn.stateChanged = { [weak self] id, state, start in self?.update(id, state, start) }
  }
  func start() async {
    guard !loaded else { return }
    loaded = true
    reload()
    do { try await vpn.restore() } catch { report(error, "시스템 VPN 설정을 읽을 수 없어요.") }
    async let system: Void = refreshL2TP()
    await refreshMesh()
    await system
  }
  func reload() {
    defer { updateReports() }
    do {
      profiles = try store.list().sorted {
        $0.name.localizedStandardCompare($1.name) == .orderedAscending
      }
      vaultError = nil
      if case .profile(.wireGuard) = screen, selected == nil { screen = .home }
    } catch { vaultError = (error as? Notice)?.text ?? "키체인에 접근할 수 없어요." }
  }
  func select(_ profile: Profile) {
    select(.wireGuard(profile.id))
  }
  func beginAddition() {
    guard addition == nil, !showingSetup, iconPicker == nil else { return }
    addition = .choose
  }

  func prepare(_ url: URL) {
    guard addition == nil, !showingSetup, iconPicker == nil else { return }
    do { addition = .wireGuard(try Pending(url)) } catch {
      report(error, "파일을 읽을 수 없어요. 접근 권한을 확인하세요.")
    }
  }

  func submitL2TP(_ draft: L2TPDraft) async throws {
    guard case .l2tp = addition else { return }
    addition = .sending
    do {
      // Check the live network location again before creating a configuration.
      let current = try await l2tpPort.profiles()
      var data = try draft.configuration(existing: current)
      defer { data.resetBytes(in: 0..<data.count) }
      try await installer.submit(data)
      screen = .home
      addition = .approval(draft.profileName)
      await refreshL2TP()
    } catch {
      addition = .l2tp
      throw (error as? Notice) ?? Notice("프로필을 준비하지 못했어요. 다시 시도하세요.")
    }
  }
  func canSave(_ name: String, except id: UUID? = nil) -> Bool {
    let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return !text.isEmpty && text.count <= 50
      && !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
      && !profiles.contains {
        $0.id != id && $0.name.localizedCaseInsensitiveCompare(text) == .orderedSame
      }
  }
  func save(_ name: String, dnsChoice: DNSChoice? = nil) {
    guard let pending, canSave(name), pending.plan.needsDNSChoice == (dnsChoice != nil) else {
      return
    }
    do {
      let p = Profile(
        id: pending.id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), starred: false,
        plan: pending.plan, dnsChoice: dnsChoice)
      try store.insert(p, config: pending.bytes)
      self.addition = nil
      favoritesOnly = false
      filter = ""
      reload()
      select(p)
      record("프로필 저장", p.name, "square.and.arrow.down", .wireGuard(p.id))
    } catch {
      self.addition = nil
      report(error, "프로필을 저장할 수 없어요.")
    }
  }
  func change(_ profile: Profile, name: String? = nil, dnsChoice: DNSChoice? = nil) {
    guard var updated = profiles.first(where: { $0.id == profile.id }) else { return }
    if let dnsChoice {
      guard activeID != updated.id, updated.plan.needsDNSChoice else { return }
      updated.dnsChoice = dnsChoice
    } else if let name {
      guard canSave(name, except: profile.id) else { return }
      updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    } else {
      updated.starred.toggle()
    }
    do {
      try store.change(updated)
      reload()
    } catch { report(error, "프로필 변경을 저장할 수 없어요.") }
  }
  func remove(_ p: Profile) {
    guard p.id != activeID else { return }
    do {
      try store.remove(p.id)
      setProfileIcon(.wireGuard(p.id), choice: nil)
      entries.removeAll { $0.profile == .wireGuard(p.id) }
      reload()
    } catch { report(error, "프로필을 삭제할 수 없어요.") }
  }
  func editConfig(_ profile: Profile) throws -> ConfigurationDraft {
    guard activeID != profile.id, profiles.contains(profile) else {
      throw Notice("연결을 해제한 뒤 프로필을 다시 선택하세요.")
    }
    return try ConfigurationDraft(profile, original: store.config(profile.id))
  }

  func saveConfig(_ draft: ConfigurationDraft, text: String, choice: DNSChoice) throws {
    let profile = draft.profile
    guard activeID != profile.id, profiles.contains(profile),
      try store.list().contains(profile), try store.config(profile.id) == draft.original
    else { throw Notice("프로필이나 연결 상태가 바뀌었어요. 편집기를 다시 열어 주세요.") }
    var data = try draft.restore(text)
    defer { data.resetBytes(in: 0..<data.count) }
    let plan = try Plan.inspect(data)
    let updated = Profile(
      id: profile.id, name: profile.name, starred: profile.starred,
      plan: plan, dnsChoice: plan.needsDNSChoice ? choice : nil)
    try store.replace(updated, config: data)
    reload()
    record("WireGuard 설정 변경", updated.name, "square.and.pencil", .wireGuard(profile.id))
  }
  func record(_ title: String, _ detail: String, _ symbol: String, _ id: ProfileID?) {
    entries.insert(Entry(profile: id, title: title, detail: detail, symbol: symbol), at: 0)
    if entries.count > 150 { entries.removeLast() }
  }
  private func report(_ e: Error, _ fallback: String) {
    error = (e as? Notice)?.text ?? (e as? MeshFailure)?.errorDescription ?? fallback
  }
  private func update(_ id: UUID?, _ new: Link, _ start: Date?) {
    defer { updateReports() }
    let before = link
    // App starts always pass through .preparing. Settings can jump directly
    // from idle to starting without supplying any WireGuard configuration.
    if before == .idle && new == .starting {
      externalStart = WireGuardStartHint(profileID: id)
    }
    if [.preparing, .online, .retrying].contains(new) {
      externalStart = nil
      systemStartHint = nil
    }
    activeID = new == .idle ? nil : id
    link = new
    since = start
    if new != .online {
      traffic = nil
      sampleTime = nil
      requestAt = nil
      rates = []
    }
    if before != new {
      let name = profiles.first(where: { $0.id == id })?.name ?? "WireGuard"
      if new == .idle, let hint = externalStart {
        externalStart = nil
        systemStartHint = hint
        record(
          "WireGuard · 앱에서 연결 필요", name, "info.circle", hint.profileID.map(ProfileID.wireGuard))
        return
      }
      record(
        new.rawValue, name, new == .online ? "checkmark.shield" : "power",
        id.map(ProfileID.wireGuard))
      if new == .idle && [.starting, .retrying].contains(before) {
        error = "WireGuard 연결에 실패했어요. 서버 주소와 키, 네트워크 상태를 확인하세요."
      }
    }
  }
  func connect(_ p: Profile) async {
    guard link == .idle, vpn.available, profiles.contains(p) else { return }
    if installingExtension {
      showingSetup = true
      return
    }
    update(p.id, .preparing, nil)
    do {
      var config = try store.config(p.id)
      defer { config.resetBytes(in: 0..<config.count) }
      try p.verify(config)
      try await vpn.connect(p, config: config)
    } catch {
      update(p.id, .idle, nil)
      report(error, "VPN 연결을 시작하지 못했어요. 시스템 설정에서 Passage 권한을 확인하세요.")
    }
  }

  func checkExtension(firstLaunch: Bool = false) async {
    guard !installingExtension, extensionState != .restart else { return }
    let token = UUID()
    extensionRead = token
    let state = await vpn.extensionStatus()
    guard token == extensionRead else { return }
    extensionState = state
    if firstLaunch && state != .enabled && state != .unavailable && link == .idle
      && addition == nil && iconPicker == nil && error == nil
    {
      showingSetup = true
    }
  }

  func installExtension() async {
    guard vpn.available, link == .idle, !installingExtension,
      extensionState != .enabled, extensionState != .restart
    else { return }
    extensionRead = nil
    installingExtension = true
    extensionState = .requesting
    defer { installingExtension = false }
    do {
      extensionState = try await vpn.requestExtension { [weak self] in
        self?.extensionState = .waiting
      }
    } catch {
      extensionState = .failed((error as? Notice)?.text ?? "확장 허용을 요청하지 못했어요.")
    }
  }
  func disconnect() {
    guard [.online, .starting, .retrying].contains(link) else { return }
    externalStart = nil
    update(activeID, .ending, nil)
    vpn.disconnect()
  }
  func sample() {
    guard link == .online, let id = activeID else { return }
    let now = Date()
    if let requestAt, now.timeIntervalSince(requestAt) < 4 { return }
    requestAt = now
    vpn.sample { [weak self] stats in
      guard let self, self.requestAt == now, self.activeID == id, self.link == .online else {
        return
      }
      self.requestAt = nil
      if let prev = self.traffic, let stats, let last = self.sampleTime {
        let dt = max(0.01, now.timeIntervalSince(last))
        let down = Double(stats.received - min(stats.received, prev.received)) * 8e-6 / dt
        let up = Double(stats.sent - min(stats.sent, prev.sent)) * 8e-6 / dt
        self.rates.append(Rate(time: now, down: down, up: up))
        self.rates.removeAll { now.timeIntervalSince($0.time) > 300 }
      }
      self.traffic = stats
      self.sampleTime = now
    }
  }
  func refreshMesh() async {
    defer { updateReports() }
    guard !refreshing, !meshBusy else { return }
    refreshing = true
    defer { refreshing = false }
    do {
      let status = try await meshPort.status()
      if let old = mesh.value?.state, old != status.state {
        record("Tailscale", status.state.rawValue, "network", .tailscale)
      }
      mesh = .loaded(status)
    } catch {
      let e = error as? MeshFailure ?? .failed
      mesh = .failure(e.localizedDescription, e == .missing)
    }
  }
  func setMesh(_ on: Bool) async {
    guard !meshBusy, !refreshing, mesh.value?.state == (on ? .stopped : .running) else { return }
    meshBusy = true
    do { try await meshPort.setConnected(on) } catch {
      report(error, "Tailscale에서 직접 연결 상태를 확인하세요.")
    }
    meshBusy = false
    await refreshMesh()
  }
  func openMesh() async {
    do { try await meshPort.open() } catch { report(error, "Tailscale을 열지 못했어요.") }
  }
}

extension Model {
  func refreshWorkspace() {
    reload()
    Task { await refreshL2TP() }
    Task { await refreshMesh() }
  }

  func refreshL2TP() async {
    defer { updateReports() }
    guard removingL2TP == nil, l2tpRead == nil, l2tpRequest == nil || l2tpRequest?.submitted != nil
    else { return }
    let token = UUID()
    l2tpRead = token
    defer { if l2tpRead == token { l2tpRead = nil } }
    do {
      let items = try await l2tpPort.profiles()
      guard l2tpRead == token else { return }
      if l2tp != .ready(items) {
        let previous = l2tp.items
        l2tp = .ready(items)
        if let failure = l2tpFailure,
          !items.contains(where: { $0.id == failure.id && $0.state == .disconnected })
        {
          l2tpFailure = nil
        }
        for item in items {
          guard let before = previous.first(where: { $0.id == item.id }), before.state != item.state
          else { continue }
          if item.state == .connected {
            record("L2TP/IPsec 연결됨", item.name, "lock.shield", .l2tp(item.id))
          } else if item.state == .disconnected
            && [.connected, .disconnecting].contains(before.state)
          {
            record("L2TP/IPsec 연결 해제됨", item.name, "lock.shield", .l2tp(item.id))
          }
        }
      }
      if var request = l2tpRequest {
        let current = items.first { $0.id == request.selected.id }
        switch request.observe(current, now: .now) {
        case .waiting: l2tpRequest = request
        case .completed: l2tpRequest = nil
        case .failed(let message):
          l2tpRequest = nil
          if request.selected.action == .connect, current?.state == .disconnected {
            l2tpFailure = (request.selected.id, message)
          } else {
            error = message
          }
        }
      }
    } catch {
      guard l2tpRead == token else { return }
      l2tp = .failed
      if l2tpRequest != nil {
        l2tpRequest = nil
        self.error = "요청 결과를 읽을 수 없어요. macOS VPN 설정에서 실제 연결 상태를 확인하세요."
      }
    }
  }

  func canRequestL2TP(_ profile: L2TPProfile) -> Bool {
    guard removingL2TP == nil, profile.action != nil, l2tp.items.contains(profile) else {
      return false
    }
    guard let request = l2tpRequest else { return true }
    return request.submitted != nil && request.selected.id == profile.id
      && request.selected.action == .connect && profile.action == .cancel
  }

  func changeL2TP(_ profile: L2TPProfile) async {
    guard canRequestL2TP(profile) else {
      if l2tpRequest == nil { error = "연결 상태가 바뀌었어요. 프로필을 다시 확인하세요." }
      return
    }
    // Discard any passive read started before the user confirmed the request.
    l2tpRead = nil
    l2tpFailure = nil
    l2tpRequest = L2TPRequest(selected: profile)
    do {
      try await l2tpPort.request(profile)
      l2tpRequest?.submitted = .now
    } catch {
      l2tpRequest = nil
      report(error, "macOS에서 VPN 요청을 처리하지 못했어요.")
    }
    await refreshL2TP()
  }

  func canRemoveL2TP(_ profile: L2TPProfile) -> Bool {
    guard removingL2TP == nil, l2tpRequest == nil, profile.state == .disconnected,
      l2tp.items.contains(profile)
    else { return false }
    return l2tp.items.filter { $0.name == profile.name }.count == 1
  }

  func reviewL2TP(_ profile: L2TPProfile) async throws -> ProfileRemoval? {
    guard canRemoveL2TP(profile),
      let target = try await l2tpPort.reviewRemoval(profile),
      target.serviceID == profile.id, target.name == profile.name, canRemoveL2TP(profile)
    else { return nil }
    return target
  }

  func removeL2TP(_ profile: L2TPProfile, confirmed target: ProfileRemoval) async throws {
    guard canRemoveL2TP(profile), target.serviceID == profile.id, target.name == profile.name else {
      throw Notice("프로필이나 연결 상태가 바뀌었어요. 다시 확인하세요.")
    }
    l2tpRead = nil
    removingL2TP = profile.id
    defer { removingL2TP = nil }
    guard try await l2tpPort.remove(target) else {
      throw Notice("삭제 결과를 확인할 수 없어요. 시스템 설정의 기기 관리에서 확인하세요.")
    }
    // SystemConfiguration can lag behind the profile store.
    for attempt in 0...6 {
      if attempt > 0 { try await Task.sleep(for: .milliseconds(250)) }
      let current = try await l2tpPort.profiles()
      guard !current.contains(where: { $0.id == profile.id }) else { continue }
      l2tp = .ready(current)
      let key = ProfileID.l2tp(profile.id)
      setProfileIcon(key, choice: nil)
      if let favorite = key.favoriteKey, externalFavorites.remove(favorite) != nil {
        favoriteStore.save(externalFavorites)
      }
      entries.removeAll { $0.profile == key }
      if l2tpFailure?.id == profile.id { l2tpFailure = nil }
      if screen == .profile(key) { screen = .home }
      updateReports()
      return
    }
    throw Notice("VPN 목록에 프로필이 남아 있어요. 시스템 설정에서 상태를 확인하세요.")
  }
}
