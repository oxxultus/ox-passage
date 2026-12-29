import SwiftUI

extension ExtensionState {
  var label: String {
    switch self {
    case .checking: return "확인 중"
    case .missing: return "허용 필요"
    case .requesting: return "요청 중"
    case .waiting: return "승인 대기 중"
    case .enabled: return "허용됨"
    case .restart: return "재시동 필요"
    case .unavailable: return "확장 없음"
    case .failed: return "확인 필요"
    }
  }
}

struct ExtensionSetup: View {
  @ObservedObject var m: Model
  @Environment(\.dismiss) private var dismiss
  @State private var openFailed = false
  private var state: ExtensionState { m.extensionState }

  @discardableResult static func openSettings() -> Bool {
    let pane: String
    if #available(macOS 15, *) {
      pane = "com.apple.LoginItems-Settings.extension"
    } else {
      pane = "com.apple.settings.PrivacySecurity.extension"
    }
    return NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:" + pane)!)
  }

  private var instructions: String {
    if #available(macOS 15, *) {
      return "일반 → 로그인 항목 및 확장 프로그램 → 네트워크 확장 프로그램 ⓘ에서 Passage를 켜세요."
    }
    return "개인정보 보호 및 보안에서 Passage 시스템 확장 프로그램을 허용하세요."
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 10) {
        Brand().frame(width: 30, height: 26)
        Text(state == .enabled ? "Passage 준비 완료" : "Passage 시작하기").font(.pageTitle)
        Spacer()
        if state == .checking || state == .requesting { ProgressView().controlSize(.small) }
        Text(state.label).foregroundStyle(state == .enabled ? Color.green : .secondary)
      }
      Text(
        state == .enabled
          ? "이 Mac에서 WireGuard 네트워크 확장이 허용됐어요."
          : "WireGuard로 연결하려면 이 Mac에서 Passage 네트워크 확장을 허용해야 해요."
      )
      .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if state != .enabled {
        VStack(alignment: .leading, spacing: 16) {
          step(
            "1", "확장 허용 요청", "macOS에 Passage 확장 설치를 요청해요. VPN은 연결되지 않아요.",
            done: state == .waiting || state == .enabled || state == .restart)
          Divider()
          step("2", "시스템 설정에서 허용", instructions, done: state == .enabled)
        }.padding(19).panel(16)
      }
      Group {
        switch state {
        case .enabled: Text("첫 연결 때 macOS에서 VPN 구성 추가를 요청하면 허용하세요.")
        case .restart: Text("Mac을 재시동하면 확장 설정이 완료돼요.")
        case .failed(let message): Text(message).foregroundStyle(Color.overlap)
        case .unavailable: Text("서명된 네트워크 확장이 포함된 Passage를 설치하세요.")
        case .waiting: Text("허용한 뒤 Passage로 돌아오면 상태를 다시 확인해요.")
        default: Text("L2TP/IPsec과 Tailscale만 사용한다면 이 단계는 건너뛰어도 돼요.")
        }
      }.font(.ui(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if openFailed {
        Text("시스템 설정을 직접 열어 위 경로로 이동하세요.").foregroundStyle(Color.overlap)
      }
      HStack {
        if state != .enabled {
          Button("나중에") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        Spacer()
        if state == .enabled {
          Button("시스템 설정 열기") { openFailed = !Self.openSettings() }
          Button("완료") { dismiss() }.keyboardShortcut(.defaultAction)
        } else if state == .restart || state == .unavailable {
          Button("완료") { dismiss() }.keyboardShortcut(.defaultAction)
        } else if state == .waiting || m.link == .permission {
          Button("시스템 설정 열기") { openFailed = !Self.openSettings() }.keyboardShortcut(.defaultAction)
        } else {
          if case .failed = state {
            Button("시스템 설정 열기") { openFailed = !Self.openSettings() }
          }
          Button("확장 허용 요청") { Task { await m.installExtension() } }
            .disabled(m.installingExtension || state == .checking || m.link != .idle)
            .keyboardShortcut(.defaultAction)
        }
      }.controlSize(.large)
    }.font(.ui(size: 14)).padding(28).frame(width: 510).background { Wash() }
      .task(id: state) {
        guard state == .waiting && !m.installingExtension else { return }
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
          await m.checkExtension()
        }
      }
  }

  private func step(_ number: String, _ title: String, _ description: String, done: Bool)
    -> some View
  {
    HStack(alignment: .top, spacing: 13) {
      Image(systemName: done ? "checkmark.circle.fill" : number + ".circle")
        .font(.system(size: 19)).foregroundStyle(done ? Color.green : Color.passage)
      VStack(alignment: .leading, spacing: 5) {
        Text(title).fontWeight(.semibold)
        Text(description).font(.ui(size: 13)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
      }
    }
  }
}
