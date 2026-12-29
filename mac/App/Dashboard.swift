import SwiftUI

struct Dashboard: View {
  @ObservedObject var m: Model
  @State private var onlineOnly = false

  var body: some View {
    let items = m.catalog.filter { !m.isReadingMesh || $0.id != .tailscale }.sorted {
      $0.online && !$1.online
    }
    let active = items.filter(\.online)
    let visible = onlineOnly ? active : items
    VStack(alignment: .leading, spacing: 24) {
      HStack {
        Text("네트워크 개요").font(.pageTitle)
        Spacer()
        Action("프로필 추가", "plus") { m.beginAddition() }
      }
      if m.isReadingProfiles {
        LoadingSkeleton(.metrics)
      } else {
        HStack(spacing: 0) {
          metric("전체 프로필", items.count, "square.3.layers.3d", .passage) { onlineOnly = false }
          Divider().frame(height: 56)
          metric("연결됨", active.count, "checkmark.circle", .online) { onlineOnly = true }
          Divider().frame(height: 56)
          metric(
            "대역 겹침", m.report.compared < 2 ? nil : m.report.count, "circle.lefthalf.filled",
            m.report.count > 0 ? .overlap : .secondary, link: true
          ) { m.screen = .ranges }
        }.panel()
      }
      if case .failed = m.l2tp {
        HStack {
          Label("macOS VPN 목록을 읽지 못해 일부 프로필이 빠졌어요.", systemImage: "exclamationmark.circle")
          Spacer()
          Button("다시 시도") { Task { await m.refreshL2TP() } }
        }.foregroundStyle(.secondary)
      }
      VStack(spacing: 16) {
        HStack {
          Text(onlineOnly ? "연결된 프로필" : "내 프로필").heading()
          Spacer()
          if onlineOnly {
            Button("전체 보기") { onlineOnly = false }.buttonStyle(.link)
          } else {
            Text("연결된 프로필 우선").font(.ui(size: 13)).foregroundStyle(.secondary)
          }
        }
        if m.isReadingProfiles && visible.isEmpty {
          LoadingSkeleton(.profiles)
        } else if visible.isEmpty {
          Text("현재 연결된 프로필이 없어요.").foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 128).panel()
        } else {
          LazyVStack(spacing: 0) {
            ForEach(visible) { item in
              if item.id != visible.first?.id {
                Divider().padding(.leading, 82).padding(.trailing, 22)
              }
              profile(item)
            }
            if m.isReadingProfiles { LoadingSkeleton(.pendingRow) }
          }.padding(.vertical, 6).panel()
        }
      }
      if !m.isReadingProfiles && m.profiles.isEmpty && m.l2tp.items.isEmpty {
        Text("프로필 추가에서 WireGuard 설정 파일을 가져오거나 L2TP/IPsec 정보를 입력하세요.")
          .foregroundStyle(.secondary).font(.ui(size: 13))
      }
    }.revealWhenLoaded(m.isReadingProfiles)
  }

  private func metric(
    _ label: String, _ value: Int?, _ icon: String, _ color: Color, link: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack {
        VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(color)
            Text(label).font(.ui(size: 13, weight: .medium)).foregroundStyle(.secondary)
          }
          Text(value.map(String.init) ?? "—").font(.ui(size: 26, weight: .semibold))
            .foregroundStyle(color)
            .monospacedDigit()
        }
        Spacer()
        if link { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
      }.padding(.horizontal, 22).frame(maxWidth: .infinity, minHeight: 104).modifier(Hover())
    }.buttonStyle(.plain).accessibilityLabel(label + (value.map { " \($0)개" } ?? " 비교할 대역 부족"))
  }

  private func profile(_ item: ProfileSummary) -> some View {
    let secondary =
      item.id == .tailscale
      ? (item.online ? "기기 \(m.mesh.value?.peers.filter(\.online).count ?? 0)대 온라인" : "")
      : item.detail
    return Button {
      m.select(item.id)
    } label: {
      HStack(spacing: 16) {
        CustomProfileMark(m: m, id: item.id).font(.system(size: 17)).foregroundStyle(Color.passage).frame(
          width: 41, height: 41
        )
        .background(Color.passage.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 5) {
          Text(item.name).font(.ui(size: 14, weight: .medium)).truncationMode(.middle)
          Text(item.subtitle).font(.ui(size: 12)).foregroundStyle(.secondary)
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        Text(secondary).font(.ui(size: 13)).foregroundStyle(.secondary).lineLimit(1)
          .frame(maxWidth: 174, alignment: .leading)
        Status(title: item.status, on: item.online).fixedSize().frame(
          minWidth: 105, alignment: .leading)
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(
          .secondary)
      }.padding(.horizontal, 22).frame(height: 76).modifier(Hover())
    }.buttonStyle(.plain).help(item.name)
      .contextMenu { Button(item.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") { m.toggleFavorite(item.id) } }
  }
}
