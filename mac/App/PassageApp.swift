import SwiftUI

#if !PASSAGE_TEST
  @main struct PassageApp: App {
    @AppStorage("reviewedNetworkExtensionSetup") private var reviewedSetup = false
    @StateObject private var model = Model(
      store: KeychainStore(), vpn: MacVPN(), mesh: TailscaleCLI(), l2tp: MacL2TP(),
      installer: MacProfileInstaller(), favoriteStore: LocalFavorites())
    var body: some Scene {
      Window("Passage", id: "main") {
        Workspace(m: model)
          .task {
            await model.start()
            await model.checkExtension(firstLaunch: !reviewedSetup)
            if model.extensionState == .enabled { reviewedSetup = true }
          }
          .task {
            while !Task.isCancelled {
              try? await Task.sleep(for: .seconds(1))
              if !Task.isCancelled { model.sample() }
            }
          }
          .task {
            while !Task.isCancelled {
              try? await Task.sleep(
                for: .seconds(
                  [.home, .ranges, .profile(.tailscale)].contains(model.screen) ? 8 : 30))
              if !Task.isCancelled && NSApp.isActive { await model.refreshMesh() }
            }
          }
      }
      .windowStyle(.titleBar)
      .windowToolbarStyle(.unified(showsTitle: false))
      .defaultSize(width: 1200, height: 800)
      .commands {
        CommandGroup(replacing: .newItem) {
          Button("프로필 추가…") { model.beginAddition() }.keyboardShortcut("o").disabled(
            model.addition != nil)
          Button("홈") { model.screen = .home }.keyboardShortcut("1").disabled(model.addition != nil)
          Button("새로 고침") {
            model.refreshWorkspace()
          }.keyboardShortcut("r")
        }
        CommandGroup(replacing: .appSettings) {
          Button("설정…") { model.screen = .settings }.keyboardShortcut(",")
        }
      }
      MenuBarExtra {
        MenuContent(m: model)
      } label: {
        Image(nsImage: Brand.artwork).renderingMode(.original).accessibilityLabel("Passage")
      }
    }
  }
  private struct MenuContent: View {
    @ObservedObject var m: Model
    @Environment(\.openWindow) private var open
    var body: some View {
      Button("프로필 추가…") {
        show()
        m.beginAddition()
      }.disabled(m.addition != nil)
      Button("Passage 열기") { show() }
      if let active = m.connected {
        Text("\(active.name) · \(m.link.rawValue)")
        if [.online, .starting, .retrying].contains(m.link) {
          Button("WireGuard 연결 해제") { m.disconnect() }
        }
      }
      Button("홈") {
        m.screen = .home
        show()
      }.disabled(m.addition != nil)
      Menu("프로필") {
        ForEach(m.catalog) { item in
          Button {
            m.select(item.id)
            show()
          } label: {
            Text(
              (item.starred ? "★ " : "") + item.name
                + (item.id == .tailscale ? "" : " · " + item.id.kind) + "  –  " + item.status)
          }
        }
      }.disabled(m.addition != nil)
      Divider()
      Button("설정…") {
        m.screen = .settings
        show()
      }
      Divider()
      Button("Passage 종료") { NSApp.terminate(nil) }
    }
    private func show() {
      open(id: "main")
      NSApp.activate(ignoringOtherApps: true)
    }
  }

#endif
