import SwiftUI
import UniformTypeIdentifiers

struct AddProfileSheet: View {
  @ObservedObject var m: Model
  @State private var picking = false
  @State private var fileError: String?

  var body: some View {
    Group {
      switch m.addition {
      case .choose:
        chooser
      case .wireGuard(let item):
        ImportPanel(m: m, item: item) { picking = true }.id(item.id)
      case .l2tp, .sending:
        L2TPForm(m: m)
      case .approval(let name):
        ProfileApproval(m: m, name: name)
      case nil: EmptyView()
      }
    }
    .tint(.passage)
    .interactiveDismissDisabled(m.submitting)
    .fileImporter(
      isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "conf") ?? .data]
    ) { result in
      do {
        let file = try result.get()
        m.addition = .wireGuard(try Pending(file))
      } catch CocoaError.userCancelled {
        return
      } catch {
        fileError = (error as? Notice)?.text ?? "선택한 파일을 읽지 못했어요. 접근 권한을 확인하세요."
      }
    }
    .alert(
      "WireGuard 설정을 확인하세요",
      isPresented: Binding(
        get: { fileError != nil }, set: { if !$0 { fileError = nil } })
    ) {
      Button("다른 파일 선택") { picking = true }
      Button("닫기", role: .cancel) {}
    } message: {
      Text(fileError ?? "")
    }
  }

  private var chooser: some View {
    VStack(alignment: .leading, spacing: 22) {
      HStack {
        Text("프로필 추가").font(.ui(size: 19, weight: .semibold))
        Spacer()
        Glyph("xmark", "닫기") { m.addition = nil }.keyboardShortcut(.cancelAction)
      }
      VStack(spacing: 0) {
        choice("WireGuard", "설정 파일(.conf) 가져오기", "doc.text") {
          picking = true
        }
        Divider().padding(.leading, 74).padding(.trailing, 16)
        choice("L2TP/IPsec", "서버 주소와 인증 정보 직접 입력", "lock.shield") {
          m.addition = .l2tp
        }
      }.panel(17)
    }.padding(26).frame(width: 462).background { Wash() }
  }

  private func choice(
    _ title: String, _ message: String, _ icon: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 15) {
        RowIcon(system: icon)
        VStack(alignment: .leading, spacing: 5) {
          Text(title).font(.ui(size: 14, weight: .semibold))
          Text(message).font(.ui(size: 13)).foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 17).frame(height: 82).modifier(Hover())
    }.buttonStyle(.plain)
  }
}

struct L2TPForm: View {
  @ObservedObject var m: Model
  @State var draft = L2TPDraft()
  @State private var error: String?
  @FocusState private var focus: L2TPDraft.Field?

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 10) {
        Glyph("chevron.left", "유형 다시 선택") { m.addition = .choose }.disabled(m.submitting)
        Text("L2TP/IPsec 프로필 추가").font(.ui(size: 19, weight: .semibold))
        Spacer()
      }
      VStack(spacing: 0) {
        field(.name, "프로필 이름", "예시 네트워크", $draft.name)
        Divider()
        field(.server, "서버 주소", "vpn.example.com", $draft.server)
        Divider()
        field(.account, "계정 이름", "사용자 이름", $draft.account)
        Divider()
        field(.password, "암호", "선택 사항", $draft.password, secure: true)
        Divider()
        field(.secret, "사전 공유 키", "VPN 관리자에게 받은 키", $draft.secret, secure: true)
      }
      .padding(.horizontal, 18).panel(16).disabled(m.submitting)
      if let error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).font(
          .ui(size: 13))
      }
      Label {
        Text("공유 키와 입력한 암호는 임시 파일에 암호화 없이 포함돼요. Passage가 30초 후 파일을 삭제해요. 설치는 macOS에서 직접 승인하세요.")
          .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "lock")
      }
      .foregroundStyle(.secondary).font(.ui(size: 13))
      HStack {
        Spacer()
        Button("취소") { m.addition = nil }.keyboardShortcut(.cancelAction)
        Button(action: submit) {
          HStack {
            if m.submitting { ProgressView().controlSize(.small) }
            Text(m.submitting ? "전달 중…" : "macOS에서 검토")
          }
        }
        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
      }.disabled(m.submitting).controlSize(.large)
    }
    .font(.ui(size: 14)).padding(26).frame(width: 540).background { Wash() }
    .onAppear { focus = .name }
    .onDisappear { draft = L2TPDraft() }
  }

  private func field(
    _ id: L2TPDraft.Field, _ label: String, _ hint: String, _ value: Binding<String>,
    secure: Bool = false
  ) -> some View {
    HStack(spacing: 16) {
      Text(label).fontWeight(.medium).foregroundStyle(focus == id ? Color.passage : .primary).frame(
        width: 102, alignment: .leading)
      Group {
        if secure { SecureField(hint, text: value) } else { TextField(hint, text: value) }
      }
      .textFieldStyle(.plain).accessibilityLabel(label).focused($focus, equals: id)
      .onChange(of: value.wrappedValue) { _, _ in error = nil }
    }.frame(height: 50)
  }

  private func submit() {
    guard !m.submitting else { return }
    for field in L2TPDraft.Field.allCases {
      if let issue = draft.issue(field, existing: m.l2tp.items) {
        error = issue
        focus = field
        return
      }
    }
    error = nil
    Task {
      do { try await m.submitL2TP(draft) } catch {
        self.error = (error as? Notice)?.text ?? "macOS로 전달하지 못했어요. 다시 시도하세요."
      }
    }
  }
}

private struct ProfileApproval: View {
  @ObservedObject var m: Model
  let name: String
  @State private var settingsError = false
  private var match: L2TPProfile? {
    let items = m.l2tp.items.filter { $0.name == name }
    return items.count == 1 ? items.first : nil
  }
  private var visible: Bool { match != nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        RowIcon(system: visible ? "checkmark.circle" : "gearshape")
        VStack(alignment: .leading, spacing: 4) {
          Text(visible ? "목록에서 프로필을 확인했어요" : "macOS에서 설치를 승인하세요")
            .font(.ui(size: 18, weight: .bold))
          Text(name).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      if visible {
        Text("설치가 끝났어요. 연결하려면 이 프로필을 열고 연결을 누르세요. 시스템 설정 → VPN에서도 ‘\(name)’을 켤 수 있어요.")
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text("시스템 설정 → 일반 → 기기 관리에서 방금 만든 프로필을 열고 이름과 서버를 확인한 뒤 설치하세요.")
          .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        if case .failed = m.l2tp {
          Button("VPN 목록 다시 확인") { Task { await m.refreshL2TP() } }
        } else if settingsError {
          Text("시스템 설정에서 기기 관리를 직접 열어 주세요.").foregroundStyle(.red)
        } else {
          Text("설치를 취소했다면 이 창을 닫아도 돼요.").foregroundStyle(.secondary)
        }
      }
      HStack {
        Spacer()
        if let match {
          Button("프로필 보기") {
            m.addition = nil
            m.filter = ""
            m.favoritesOnly = false
            m.select(.l2tp(match.id))
          }.keyboardShortcut(.defaultAction)
        } else {
          Button("닫기") { m.addition = nil }.keyboardShortcut(.cancelAction)
          Button("기기 관리 열기") {
            settingsError = !NSWorkspace.shared.open(
              URL(string: "x-apple.systempreferences:com.apple.Profiles-Settings.extension")!)
          }.keyboardShortcut(.defaultAction)
        }
      }.controlSize(.large)
    }.font(.ui(size: 14)).padding(28).frame(width: 480).background { Wash() }
  }
}
