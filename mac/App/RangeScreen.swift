import SwiftUI

struct RangeScreen: View {
  @ObservedObject var m: Model
  @State private var onlineOnly = false
  @State private var expanded = false

  var body: some View {
    let report = onlineOnly ? m.activeReport : m.report
    let profiles = m.catalog.filter { !onlineOnly || $0.online }
    let lookup = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
    let unavailable = profiles.filter { report.blocks[$0.id] == nil }.map(\.name)
    VStack(alignment: .leading, spacing: 22) {
      HStack {
        Text("대역 비교").font(.pageTitle)
        Spacer()
        Picker("비교 범위", selection: $onlineOnly) {
          Text("전체").tag(false)
          Text("연결됨").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 194)
      }
      if case .failed = m.l2tp {
        HStack {
          Text("시스템 VPN 목록을 읽지 못해 비교에서 제외했어요.")
          Button("다시 시도") { Task { await m.refreshL2TP() } }
        }
      }
      if case .failure(_, false) = m.mesh { Text("Tailscale 상태를 확인할 수 없어 비교에서 제외했어요.") }
      if !unavailable.isEmpty && !m.isReadingProfiles {
        Label("대역 미확인 · " + unavailable.joined(separator: ", "), systemImage: "info.circle")
          .foregroundStyle(.secondary).font(.ui(size: 13)).textSelection(.enabled)
      }
      if m.isReadingProfiles {
        LoadingSkeleton(.ranges)
      } else if report.compared < 2 {
        empty(onlineOnly ? "대역을 확인할 수 있는 연결이 두 개 이상 필요해요." : "비교할 대역이 있는 프로필이 두 개 이상 필요해요.")
      } else if report.count == 0 {
        empty("확인한 프로필 \(report.compared)개 사이에 겹치는 대역이 없어요.")
      } else {
        Text("프로필 간 대역 겹침 \(report.count)건").font(.ui(size: 14, weight: .medium)).foregroundStyle(
          .secondary)
        LazyVStack(spacing: 18) {
          ForEach(report.matches.indices, id: \.self) { index in
            let match = report.matches[index]
            if let a = lookup[match.outer.owner], let b = lookup[match.inner.owner] {
              OverlapCard(match: match, outer: a, inner: b, select: { m.select($0) })
            }
          }
        }
        if report.count > report.matches.count { Text("처음 \(report.matches.count)개만 표시했어요.") }
      }

      Text("비교한 대역").heading()
      VStack(alignment: .leading, spacing: 12) {
        Label(
          "WireGuard 허용 IP, Tailscale 기본 대역과 피어 경로, macOS가 제공한 L2TP/IPsec 경로를 비교해요.",
          systemImage: "info.circle"
        )
        .fixedSize(horizontal: false, vertical: true)
        Text("겹침은 설정에 공통 주소가 있다는 뜻이에요. 실제 통신 경로는 연결 상태와 시스템 우선순위에 따라 달라요.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if !profiles.isEmpty {
          DisclosureGroup("프로필별 대역 보기", isExpanded: $expanded) {
            ForEach(profiles) { item in
              Divider().padding(.vertical, 6)
              VStack(alignment: .leading, spacing: 5) {
                Button(item.id == .tailscale ? item.name : item.name + " · " + item.id.kind) {
                  m.select(item.id)
                }.buttonStyle(.link)
                Text(
                  report.blocks[item.id]?.map(\.label).joined(separator: "   ") ?? "확인 가능한 경로가 없어요."
                )
                .monospacedDigit().textSelection(.enabled).fixedSize(
                  horizontal: false, vertical: true)
              }.frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
      }.font(.ui(size: 13)).padding(22).frame(maxWidth: .infinity, alignment: .leading).panel()
    }.revealWhenLoaded(m.isReadingProfiles)
  }
  private func empty(_ label: String) -> some View {
    VStack(spacing: 16) {
      Image(systemName: "square.3.layers.3d").font(.system(size: 27)).foregroundStyle(.secondary)
      Text(label)
      if onlineOnly {
        Button("전체 프로필 비교") { onlineOnly = false }
      } else if m.report.compared < 2 {
        Button("프로필 추가") { m.beginAddition() }
      }
    }.frame(maxWidth: .infinity, minHeight: 166).panel()
  }
}

private struct OverlapCard: View {
  let match: RouteReport.Match
  let outer, inner: ProfileSummary
  let select: (ProfileID) -> Void
  var body: some View {
    let placement = match.outer.block.placement(of: match.inner.block)
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Image(systemName: "circle.lefthalf.filled").foregroundStyle(Color.overlap)
        Text(match.inner.block.label).font(.ui(size: 16, weight: .semibold)).monospacedDigit()
          .textSelection(.enabled)
        Spacer(minLength: 6)
        Text(match.inner.block.family).font(.ui(size: 12)).foregroundStyle(.secondary)
      }
      HStack(spacing: 16) {
        VStack(spacing: 0) {
          legend(outer, match.outer.block.label, .passage)
          legend(inner, match.inner.block.label, .online)
        }.frame(minWidth: 306, idealWidth: 340, maxWidth: 376)
        GeometryReader { proxy in
          let w = proxy.size.width
          let width = min(w, max(3, w * placement.width))
          let x = min(w - width, w * placement.offset)
          ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.16)).frame(width: width)
              .offset(x: x)
            VStack(spacing: 0) {
              Capsule().fill(Color.passage).frame(height: 9).frame(height: 46)
              ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(Color.online).frame(width: width).offset(x: x)
              }.frame(height: 9).frame(height: 46)
            }
          }
        }.frame(height: 92).accessibilityHidden(true)
      }
      if placement.width < 0.02 {
        Text("좁은 구간은 위치를 알아볼 수 있도록 최소 너비로 표시해요.").font(.ui(size: 12)).foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 22).padding(.vertical, 18).panel()
  }

  func legend(_ item: ProfileSummary, _ cidr: String, _ color: Color) -> some View {
    HStack(spacing: 9) {
      Circle().fill(color).frame(width: 8, height: 8)
      Button {
        select(item.id)
      } label: {
        Text(item.name).lineLimit(1).truncationMode(.middle).frame(
          minWidth: 74, maxWidth: .infinity, alignment: .leading)
      }.buttonStyle(.plain).help(item.name + " · " + item.id.kind)
      Text(cidr).font(.ui(size: 13)).lineLimit(2).monospacedDigit().foregroundStyle(.secondary)
        .frame(maxWidth: 207, alignment: .leading).textSelection(.enabled).help(cidr)
    }.frame(height: 46)
  }
}
