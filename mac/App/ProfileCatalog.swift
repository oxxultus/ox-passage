import Foundation

/// IDs are never inferred from display names. Only WireGuard IDs enter ProfileStore.
enum ProfileID: Hashable, Identifiable {
  var id: Self { self }
  case wireGuard(UUID)
  case l2tp(String)
  case tailscale

  var kind: String {
    switch self {
    case .wireGuard: return "WireGuard"
    case .l2tp: return "L2TP/IPsec"
    case .tailscale: return "Tailscale"
    }
  }
  var favoriteKey: String? {
    switch self {
    case .wireGuard: return nil
    case .l2tp(let id): return "l2tp." + id
    case .tailscale: return "tailscale"
    }
  }
}

struct ProfileSummary: Identifiable {
  let id: ProfileID
  let name: String
  let starred: Bool
  let status: String
  let online: Bool
  let detail: String

  var subtitle: String {
    id == .tailscale ? (detail.isEmpty ? "메시 VPN" : detail) : id.kind
  }
}

protocol FavoriteStore {
  func read() -> Set<String>
  func save(_ keys: Set<String>)
}

struct LocalFavorites: FavoriteStore {
  private let key = "externalProfileFavorites.v1"
  func read() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
  func save(_ keys: Set<String>) { UserDefaults.standard.set(keys.sorted(), forKey: key) }
}

extension Model {
  var isReadingMesh: Bool {
    if case .loading = mesh { return true }
    return false
  }
  var isReadingProfiles: Bool { l2tp == .loading || isReadingMesh }
  var catalog: [ProfileSummary] {
    var items = profiles.map { p in
      let state = activeID == p.id ? link : .idle
      return ProfileSummary(
        id: .wireGuard(p.id), name: p.name, starred: p.starred, status: state.rawValue,
        online: state == .online, detail: p.plan.routing)
    }
    for service in l2tp.items {
      let id = ProfileID.l2tp(service.id)
      let waiting = l2tpRequest?.selected == service
      items.append(
        ProfileSummary(
          id: id, name: displayName(service), starred: isFavorite(id),
          status: waiting ? "요청 처리 중" : service.state.rawValue, online: service.state == .connected,
          detail: "macOS"))
    }
    let network = mesh.value?.name ?? ""
    items.append(
      ProfileSummary(
        id: .tailscale, name: "Tailscale", starred: isFavorite(.tailscale),
        status: meshStatus, online: meshOn, detail: network == "Tailscale" ? "" : network))
    return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  var sidebarProfiles: [ProfileSummary] {
    catalog.filter { item in
      (!favoritesOnly || item.starred)
        && (filter.isEmpty || item.name.localizedCaseInsensitiveContains(filter)
          || item.id.kind.localizedCaseInsensitiveContains(filter)
          || item.subtitle.localizedCaseInsensitiveContains(filter))
    }
  }

  var meshStatus: String {
    if meshBusy { return "상태 변경 중" }
    switch mesh {
    case .loading: return "상태 확인 중"
    case .failure(_, let missing): return missing ? "설치 필요" : "상태 확인 불가"
    case .loaded(let net): return net.state.rawValue
    }
  }

  func displayName(_ service: L2TPProfile) -> String {
    guard l2tp.items.contains(where: { $0.name == service.name && $0.id != service.id }) else {
      return service.name
    }
    return "\(service.name) · \(service.id.suffix(6))"
  }

  func select(_ id: ProfileID) {
    if case .wireGuard(let key) = id, !profiles.contains(where: { $0.id == key }) { return }
    pane = .overview
    screen = .profile(id)
  }

  func isFavorite(_ id: ProfileID) -> Bool {
    if case .wireGuard(let uuid) = id { return profiles.first { $0.id == uuid }?.starred == true }
    return id.favoriteKey.map(externalFavorites.contains) ?? false
  }

  func toggleFavorite(_ id: ProfileID) {
    if case .wireGuard(let uuid) = id {
      if let profile = profiles.first(where: { $0.id == uuid }) { change(profile) }
    } else if let key = id.favoriteKey {
      externalFavorites.formSymmetricDifference([key])
      favoriteStore.save(externalFavorites)
    }
  }
}
