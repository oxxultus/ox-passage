import SwiftUI

struct L2TPScreen: View {
  @ObservedObject var m: Model
  let id: String
  @State private var selection: L2TPProfile?
  @State private var reviewing = false
  @State private var removal: RemovalPrompt?
  private struct RemovalPrompt {
    let profile: L2TPProfile
    let target: ProfileRemoval
  }
  @State private var removalNotice: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 26) {
      if let profile = m.l2tp.items.first(where: { $0.id == id }) {
        let key = ProfileID.l2tp(id)
        let pending = m.l2tpRequest?.selected.id == id
        let canAct = m.canRequestL2TP(profile)
        HStack(spacing: 18) {
          VStack(alignment: .leading, spacing: 13) {
            ProfileTitle(m: m, id: key, name: m.displayName(profile))
            HStack(spacing: 12) {
              Status(
                title: m.l2tpRequest?.selected == profile ? "요청 처리 중" : profile.state.rawValue,
                on: profile.state == .connected)
              Text("·   L2TP/IPsec").font(.ui(size: 13)).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 4)
          if (pending && !canAct) || profile.state == .disconnecting {
            ProgressView().controlSize(.small).accessibilityLabel("요청 처리 중")
          } else if let action = profile.action {
            Action(action.rawValue, "power") { selection = profile }.fixedSize().disabled(!canAct)
          }
          if reviewing || m.removingL2TP == id {
            ProgressView().controlSize(.small).accessibilityLabel("프로필 확인 중")
          } else {
            Menu {
              Button("VPN 설정 열기", action: openSettings)
              Button("기기 관리 열기", action: openManagement)
              Divider()
              Button("프로필 삭제…", role: .destructive) {
                Task { await review(profile) }
              }.disabled(!m.canRemoveL2TP(profile))
            } label: {
              Image(systemName: "ellipsis").font(.title3).frame(width: 31, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("프로필 관리")
          }
        }
        if !pending, profile.state == .disconnected, let cause = profile.lastFailure {
          HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.overlap)
            VStack(alignment: .leading, spacing: 6) {
              Text("마지막 연결 시도 · \(cause.title)").fontWeight(.medium)
              Text(cause.guidance).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
            }
            Spacer(minLength: 0)
          }.font(.ui(size: 13)).padding(17).panel(14)
        } else if let failure = m.l2tpFailure, failure.id == id {
          Label(failure.message, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.secondary).font(.ui(size: 13))
        }
        if let removalNotice {
          HStack {
            Text(removalNotice).foregroundStyle(.secondary)
            Spacer()
            Button("기기 관리 열기", action: openManagement).buttonStyle(.link)
          }.font(.ui(size: 13))
        }
        VStack(spacing: 16) {
          Detail("macOS VPN 항목", value: profile.name)
          Divider()
          Detail("VPN 유형", value: "L2TP/IPsec")
          if let server = profile.server {
            Divider()
            Detail("VPN 서버", value: server)
          }
          Divider()
          Detail(
            "확인된 대역",
            value: profile.routes.isEmpty ? "정보 없음" : profile.routes.joined(separator: ", "))
          Divider()
          HStack {
            Label(
              profile.state == .disabled || profile.state == .unavailable
                ? "VPN 설정에서 이 프로필의 상태를 확인하세요." : "인증 정보는 macOS에서 관리해요.", systemImage: "lock"
            ).foregroundStyle(.secondary)
            Spacer()
            Button("VPN 설정 열기", action: openSettings).buttonStyle(.link)
          }
        }.padding(24).panel()
        History(entries: m.entries.filter { $0.profile == key })
      } else {
        VStack(spacing: 16) {
          switch m.l2tp {
          case .loading: LoadingSkeleton(.profile)
          case .failed: Text("macOS VPN 목록을 불러오지 못했어요.").heading()
          case .ready: Text("현재 네트워크 위치에서 이 프로필을 찾지 못했어요.").heading()
          }
          if m.l2tp != .loading {
            HStack {
              Button("홈으로") { m.screen = .home }
              Button("다시 확인") { Task { await m.refreshL2TP() } }
            }
          }
        }.frame(maxWidth: .infinity, minHeight: 236).panel()
      }
    }
    .revealWhenLoaded(m.l2tp == .loading)
    .onChange(of: id) { _, _ in
      removal = nil
      selection = nil
      removalNotice = nil
    }
    .alert(
      "‘\(removal?.profile.name ?? "")’ 프로필을 삭제할까요?",
      isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
      presenting: removal
    ) { prompt in
      Button("취소", role: .cancel) {}
      Button("이 Mac에서 삭제", role: .destructive) {
        guard prompt.profile.id == id else { return }
        Task {
          do { try await m.removeL2TP(prompt.profile, confirmed: prompt.target) } catch {
            removalNotice = (error as? Notice)?.text ?? "삭제 결과를 확인할 수 없어요."
            await m.refreshL2TP()
          }
        }
      }
    } message: { prompt in
      Text(
        "이 Mac의 L2TP/IPsec VPN 구성과 Passage의 연결 기록을 삭제해요. 다시 사용하려면 프로필을 새로 설치해야 해요.\n\n구성 ID 끝자리  \(prompt.target.profile.uuidString.suffix(8))"
      )
    }
    .confirmationDialog(
      dialogTitle,
      isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } }),
      titleVisibility: .visible, presenting: selection
    ) { profile in
      if let action = profile.action {
        Button(action.rawValue, role: action == .connect ? nil : .destructive) {
          Task { await m.changeL2TP(profile) }
        }
      }
      Button("돌아가기", role: .cancel) {}
    } message: { profile in
      if profile.action == .connect {
        Text("이 Mac의 VPN 설정을 사용해요. 연결하면 네트워크 경로와 DNS가 달라질 수 있어요. Passage를 종료해도 연결은 유지돼요.")
      } else {
        Text("이 Mac에서 해당 VPN을 사용하는 다른 앱의 통신이나 원격 접속이 끊길 수 있어요.")
      }
    }
  }

  private var dialogTitle: String {
    guard let selection, let action = selection.action else { return "L2TP/IPsec" }
    let name = m.displayName(selection)
    switch action {
    case .connect: return "‘\(name)’에 연결할까요?"
    case .disconnect: return "‘\(name)’ 연결을 해제할까요?"
    case .cancel: return "‘\(name)’ 연결을 취소할까요?"
    }
  }

  private func review(_ profile: L2TPProfile) async {
    guard !reviewing else { return }
    reviewing = true
    removalNotice = nil
    defer { reviewing = false }
    do {
      let target = try await m.reviewL2TP(profile)
      guard m.screen == .profile(.l2tp(profile.id)) else { return }
      if let target {
        removal = RemovalPrompt(profile: profile, target: target)
      } else {
        removalNotice = "Passage에서 만든 구성인지 확인할 수 없어요. 기기 관리에서 확인하세요."
      }
    } catch {
      removalNotice = "설치된 구성 정보를 읽을 수 없어요."
    }
  }

  private func openManagement() {
    let url = URL(string: "x-apple.systempreferences:com.apple.Profiles-Settings.extension")!
    if !NSWorkspace.shared.open(url) { m.error = "시스템 설정 → 일반 → 기기 관리를 열어 주세요." }
  }

  private func openSettings() {
    let url = URL(
      string: "x-apple.systempreferences:com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension"
    )!
    if !NSWorkspace.shared.open(url) { m.error = "시스템 설정에서 VPN을 열어 주세요." }
  }
}
