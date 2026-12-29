import SwiftUI

struct Workspace: View {
  private let topBarHeight: CGFloat = 52
  private let sidebarInset: CGFloat = 10
  @ObservedObject var m: Model
  @State private var hidden = false
  @State private var searching = false
  @State private var targeted = false
  @AppStorage("appearance") private var appearance = 0
  @AppStorage("hideOffline") private var hideOffline = false
  @AppStorage("reviewedNetworkExtensionSetup") private var reviewedSetup = false
  @Environment(\.accessibilityReduceMotion) private var reducedMotion
  @Environment(\.colorScheme) private var scheme
  @Environment(\.scenePhase) private var phase
  var body: some View {
    ZStack {
      Wash()
      HStack(spacing: 0) {
        if !hidden {
          sidebar.frame(width: 264).panel(20).padding(.vertical, sidebarInset).padding(
            .leading, sidebarInset
          )
          .transition(reducedMotion ? .identity : .move(edge: .leading).combined(with: .opacity))
        }
        VStack(spacing: 0) {
          HStack(spacing: 11) {
            if case .profile(let id) = m.screen {
              CustomProfileMark(m: m, id: id, size: 16)
            } else {
              Image(systemName: "network").font(.system(size: 16))
            }
            Text(m.screen.isProfile ? "프로필" : "네트워크")
            Text("/").opacity(0.6)
            Text(title).foregroundStyle(.primary).fontWeight(.semibold).lineLimit(1)
            Spacer()
            if m.refreshing && !m.screen.isL2TP { ProgressView().controlSize(.small) }
            Glyph("arrow.clockwise", "새로 고침") { m.refreshWorkspace() }.disabled(
              m.refreshing && !m.screen.isL2TP)
          }
          .foregroundStyle(.secondary).font(.ui(size: 13)).padding(.trailing, 27).padding(
            .leading, hidden ? 132 : 27
          ).frame(
            height: topBarHeight)
          if let hint = m.systemStartHint {
            HStack(spacing: 12) {
              Image(systemName: "info.circle").foregroundStyle(Color.passage)
              VStack(alignment: .leading, spacing: 4) {
                Text("‘Passage’ 스위치는 WireGuard 전용이에요.").fontWeight(.medium)
                if case .profile(.l2tp(let id)) = m.screen,
                  let profile = m.l2tp.items.first(where: { $0.id == id })
                {
                  Text("L2TP/IPsec은 아래 연결 버튼이나 macOS VPN의 ‘\(profile.name)’ 항목을 사용하세요.")
                    .foregroundStyle(.secondary)
                } else {
                  Text("WireGuard는 Passage 앱에서 프로필을 선택한 뒤 연결하세요.")
                    .foregroundStyle(.secondary)
                }
              }.fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
              if let profile = m.profiles.first(where: { $0.id == hint.profileID }),
                !m.screen.isL2TP && m.screen != .profile(.wireGuard(profile.id))
              {
                Button("WireGuard 보기") {
                  m.select(profile)
                  m.systemStartHint = nil
                }.fixedSize()
              }
              Glyph("xmark", "안내 닫기") { m.systemStartHint = nil }
            }.font(.ui(size: 13)).padding(14).panel(14).padding(.horizontal, 36)
          }
          if let error = m.vaultError {
            HStack {
              Label(error, systemImage: "lock.trianglebadge.exclamationmark")
              Spacer()
              Button("재시도") { m.reload() }
            }
            .padding(14).panel(14).padding(.horizontal, 36)
          }
          ZStack(alignment: .top) {
            ScrollView {
              detail.frame(maxWidth: 940, alignment: .leading).padding(.horizontal, 48).padding(
                .top, 23
              ).padding(.bottom, 35)
                .frame(maxWidth: .infinity)
            }.id(m.screen).transition(PassageMotion.page(reduced: reducedMotion))
          }.clipped().animation(
            reducedMotion ? .easeOut(duration: 0.1) : .easeOut(duration: 0.22), value: m.screen)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .animation(PassageMotion.sidebar(closing: hidden, reduced: reducedMotion), value: hidden)
      if targeted {
        RoundedRectangle(cornerRadius: 20).strokeBorder(
          Color.passage, style: StrokeStyle(lineWidth: 3, dash: [8, 5])
        ).padding(15).allowsHitTesting(false)
      }
    }
    .overlay(alignment: .topLeading) {
      // Keep a single hit target beyond the traffic lights in both layouts.
      Glyph("sidebar.left", hidden ? "사이드바 보기" : "사이드바 숨기기") { hidden.toggle() }
        .foregroundStyle(.secondary)
        .keyboardShortcut("s", modifiers: [.control, .command])
        .accessibilityIdentifier("Passage.ToggleSidebar")
        .frame(width: 30, height: topBarHeight).padding(.leading, 92)
    }
    .frame(minWidth: 980, minHeight: 680)
    .ignoresSafeArea(.container, edges: .top)
    // Keep native unified window controls and let the glass header show through.
    .toolbarBackground(.hidden, for: .windowToolbar)
    .toolbar {
      ToolbarItem(placement: .automatic) { Spacer() }
    }
    .font(.ui(size: 14)).tint(.passage)
    .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
    .dropDestination(for: URL.self) { urls, _ in
      guard m.addition == nil, urls.count == 1, let url = urls.first else { return false }
      m.prepare(url)
      return true
    } isTargeted: {
      targeted = $0
    }
    .sheet(item: $m.iconPicker) { id in ProfileIconPicker(m: m, id: id) }
    .sheet(isPresented: $m.showingSetup, onDismiss: { reviewedSetup = true }) {
      ExtensionSetup(m: m)
    }
    .sheet(
      isPresented: Binding(
        get: { m.addition != nil }, set: { if !$0 && !m.submitting { m.addition = nil } })
    ) {
      AddProfileSheet(m: m)
    }
    .alert(
      "Passage", isPresented: Binding(get: { m.error != nil }, set: { if !$0 { m.error = nil } })
    ) {
      Button("확인") { m.error = nil }
    } message: {
      Text(m.error ?? "")
    }
    .onChange(of: phase) { _, v in
      if v == .active {
        m.refreshWorkspace()
        if m.showingSetup || m.screen == .settings { Task { await m.checkExtension() } }
      }
    }
    .task(id: l2tpInterval) {
      if m.screen.isL2TP || m.screen == .home || m.screen == .ranges { await m.refreshL2TP() }
      while !Task.isCancelled {
        do { try await Task.sleep(for: l2tpInterval) } catch { return }
        if m.l2tpRequest != nil || NSApp.isActive { await m.refreshL2TP() }
      }
    }
    .onChange(of: m.screen) { _, v in
      if v == .settings { Task { await m.checkExtension() } }
      if [.home, .ranges, .profile(.tailscale)].contains(v) { Task { await m.refreshMesh() } }
    }
  }
  private var l2tpInterval: Duration {
    if m.l2tpRequest != nil { return .seconds(1) }
    return .seconds(m.screen.isL2TP || m.screen == .home || m.screen == .ranges ? 3 : 20)
  }
  private var title: String {
    switch m.screen {
    case .home: return "홈"
    case .ranges: return "대역 비교"
    case .usage: return "사용량"
    case .settings: return "설정"
    case .history: return "연결 기록"
    case .profile(let id): return m.catalog.first { $0.id == id }?.name ?? id.kind
    }
  }
  private var sidebar: some View {
    VStack(spacing: 2) {
      Color.clear.frame(height: topBarHeight - 2 * sidebarInset)
      HStack(spacing: 6) {
        Brand().frame(width: 26, height: 24).fixedSize().padding(.trailing, 1)
        Text("Passage").font(.ui(size: 18, weight: .semibold)).fixedSize()
        Spacer()
        Glyph(
          m.favoritesOnly
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease",
          "즐겨찾기만 보기"
        ) { m.favoritesOnly.toggle() }
        .foregroundStyle(m.favoritesOnly ? Color.passage : .secondary)
        Glyph("magnifyingglass", "프로필 검색") {
          searching.toggle()
          m.filter = ""
        }.foregroundStyle(.secondary)
      }.frame(height: 36).padding(.horizontal, 6).padding(.top, 14).padding(.bottom, 11)
      row("프로필 추가", "plus.square", nil) { m.beginAddition() }
      if searching {
        TextField("프로필 검색", text: $m.filter).textFieldStyle(.roundedBorder).padding(.bottom, 5)
      }
      row("홈", "house", .home)
      row("사용량", "chart.bar", .usage)
      row("대역 비교", "square.3.layers.3d", .ranges)
      row("연결 기록", "clock.arrow.circlepath", .history)
      ScrollView {
        let items = m.sidebarProfiles.filter { !m.isReadingMesh || $0.id != .tailscale }
        LazyVStack(spacing: 4) {
          group("즐겨찾기", items: items.filter(\.starred), starred: true)
          if !m.favoritesOnly { group("프로필", items: items.filter { !$0.starred }, starred: false) }
          if m.isReadingProfiles && m.filter.isEmpty && !m.favoritesOnly {
            LoadingSkeleton(.sidebar)
          } else if items.isEmpty {
            Text(!m.filter.isEmpty ? "일치하는 프로필이 없어요." : "즐겨찾기가 비어 있어요.")
              .font(.ui(size: 13)).foregroundStyle(.secondary).padding(.top, 12)
          }
          if case .failed = m.l2tp {
            Button("시스템 VPN 다시 확인") { Task { await m.refreshL2TP() } }.buttonStyle(.link).padding(
              .top, 10)
          }
        }.revealWhenLoaded(m.isReadingProfiles)
      }
      row("설정", "gearshape", .settings)
    }.padding(.horizontal, 12).padding(.bottom, 16)
  }

  @ViewBuilder private func group(_ title: String, items: [ProfileSummary], starred: Bool)
    -> some View
  {
    if !items.isEmpty {
      HStack {
        Text(title).font(.ui(size: 12, weight: .semibold))
        Spacer()
        if starred {
          Image(systemName: "star").padding(.trailing, 8)
        } else {
          Glyph("plus", "프로필 추가") { m.beginAddition() }
        }
      }.foregroundStyle(.secondary).frame(height: 28).padding(.leading, 8).padding(.top, 15)
      ForEach(items) { item in
        let chosen = m.screen == .profile(item.id)
        Button {
          m.select(item.id)
        } label: {
          HStack(spacing: 11) {
            CustomProfileMark(m: m, id: item.id).font(.system(size: 16)).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
              Text(item.name).fontWeight(chosen ? .medium : .regular).truncationMode(.middle)
              Text(item.subtitle).font(.ui(size: 12)).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer(minLength: 2)
            if item.online { Circle().fill(Color(rgb: 0x0da477)).frame(width: 7, height: 7) }
          }
          .foregroundStyle(Color.primary.opacity(0.89))
          .padding(.horizontal, 10).frame(height: 48)
          .background {
            if chosen {
              RoundedRectangle(cornerRadius: 7).fill(
                Color.white.opacity(scheme == .dark ? 0.09 : 0.72))
            }
          }.modifier(Hover())
        }.buttonStyle(.plain)
          .accessibilityValue(item.status).help(
            item.name + " · " + item.id.kind + " · " + item.status
          )
          .contextMenu {
            Button("아이콘 변경…") { m.iconPicker = item.id }
            Button(item.starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") { m.toggleFavorite(item.id) }
          }
      }
    }
  }
  private func row(
    _ label: String, _ icon: String, _ destination: Screen?, action: (() -> Void)? = nil
  ) -> some View {
    let chosen = destination == m.screen
    return Button {
      if let action { action() } else if let destination { m.screen = destination }
    } label: {
      HStack(spacing: 11) {
        Image(systemName: icon).font(.system(size: 15, weight: .regular)).frame(width: 18)
        Text(label).lineLimit(1).fontWeight(chosen ? .medium : .regular)
        Spacer()
        if destination == nil { Text("⌘O").font(.ui(size: 12)).foregroundStyle(.secondary) }
      }.foregroundStyle(Color.primary.opacity(0.89))
        .padding(.horizontal, 13).frame(height: 36)
        .background {
          if chosen {
            RoundedRectangle(cornerRadius: 7).fill(
              Color.white.opacity(scheme == .dark ? 0.09 : 0.72))
          }
        }.modifier(Hover())
    }.buttonStyle(.plain)
  }

  @ViewBuilder private var detail: some View {
    switch m.screen {
    case .home: Dashboard(m: m)
    case .ranges: RangeScreen(m: m)
    case .profile(.l2tp(let id)): L2TPScreen(m: m, id: id)
    case .profile(.tailscale): MeshScreen(m: m)
    case .profile(.wireGuard): if let p = m.selected { ProfileScreen(m: m, p: p) }
    case .usage: UsageScreen(m: m)
    case .history:
      VStack(alignment: .leading, spacing: 27) {
        HStack {
          Text(title).font(.pageTitle)
          Spacer()
          Button("기록 지우기") { m.entries = [] }.disabled(m.entries.isEmpty)
        }
        History(entries: m.entries)
      }
    case .settings:
      VStack(alignment: .leading, spacing: 24) {
        Text(title).font(.pageTitle)
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Label("화면 모드", systemImage: "circle.lefthalf.filled")
            Spacer()
            Picker("", selection: $appearance) {
              Text("시스템").tag(0)
              Text("라이트").tag(1)
              Text("다크").tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 240)
          }
          Divider()
          Toggle("Tailscale에서 온라인 기기만 보기", isOn: $hideOffline).toggleStyle(.switch)
          Divider()
          HStack {
            Label("WireGuard 네트워크 확장", systemImage: "shield")
            Spacer()
            Text(m.extensionState.label).foregroundStyle(.secondary)
            Button("초기 설정…") { m.showingSetup = true }
          }
        }.padding(25).panel()
        Label("WireGuard 프로필은 이 Mac의 키체인에 저장해요. 연결 기록은 앱을 종료하면 지워져요.", systemImage: "lock")
          .foregroundStyle(
            .secondary)
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
          as? String
        {
          Text("Passage  ·  \(version)").font(.ui(size: 12)).foregroundStyle(.secondary)
        }
      }
    }
  }
}
