import SwiftUI

/// Only a placeholder is editable for each existing secret. It can be replaced with a new
/// value, but can never be used to substitute a private key into a different field.
final class ConfigurationDraft: Identifiable {
  let profile: Profile
  private(set) var original: Data
  let masked: String
  private let crlf: Bool
  private static let tokens = ["PrivateKey": "<private-key>", "PresharedKey": "<preshared-key>"]

  init(_ profile: Profile, original: Data) throws {
    try profile.verify(original)
    self.profile = profile
    self.original = original
    let source = String(decoding: original, as: UTF8.self)
    crlf = source.contains("\r\n")
    var privateFound = false
    masked = Self.mapKeys(source) { name, _ in
      if name == "PrivateKey" { privateFound = true }
      return Self.tokens[name]!
    }
    guard privateFound else { throw Notice("개인 키를 가릴 수 없어 편집기를 열지 않았어요.") }
  }

  deinit { original.resetBytes(in: 0..<original.count) }

  private static func mapKeys(_ text: String, _ transform: (String, String) -> String) -> String {
    text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { line in
      let field = line.prefix { $0 != "#" }
      guard let separator = field.firstIndex(of: "=") else { return line }
      let key = field[..<separator].trimmingCharacters(in: .whitespacesAndNewlines)
      guard tokens[key] != nil else { return line }
      let value = field[field.index(after: separator)...].trimmingCharacters(
        in: .whitespacesAndNewlines)
      guard !value.isEmpty,
        let range = field.range(
          of: value, options: .literal,
          range: field.index(after: separator)..<field.endIndex)
      else { return line }
      return line.replacingCharacters(in: range, with: transform(key, value))
    }.joined(separator: "\n")
  }

  func restore(_ text: String) throws -> Data {
    guard text.utf8.count <= 65536 else { throw Notice("설정은 64KB 이하여야 해요.") }
    var keys = [String: String]()
    _ = Self.mapKeys(String(decoding: original, as: UTF8.self)) { key, value in
      keys[key] = value
      return ""
    }
    let restored = Self.mapKeys(text) { name, value in
      value == Self.tokens[name] ? (keys[name] ?? "") : value
    }
    return Data((crlf ? restored.replacingOccurrences(of: "\n", with: "\r\n") : restored).utf8)
  }
}

struct ConfigurationEditor: View {
  @ObservedObject var m: Model
  let draft: ConfigurationDraft
  @Environment(\.dismiss) private var dismiss
  @State private var text: String
  @State private var choice: DNSChoice
  @State private var plan: Plan?
  @State private var message: String?
  @State private var discard = false

  init(m: Model, draft: ConfigurationDraft) {
    self.m = m
    self.draft = draft
    _text = State(initialValue: draft.masked)
    _choice = State(initialValue: draft.profile.dnsChoice ?? .file)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(plan == nil ? "WireGuard 설정 편집" : "변경 내용 확인").font(.ui(size: 19, weight: .semibold))
        Spacer()
        Text(draft.profile.name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
      }
      if let plan {
        ScrollView {
          VStack(spacing: 14) {
            Detail("VPN 서버", value: plan.endpoint)
            Detail("VPN 주소", value: plan.addresses.joined(separator: ", "))
            Detail("허용 IP", value: plan.allowed.joined(separator: ", "))
            Detail("DNS", value: plan.dns.isEmpty ? "시스템 기본값" : plan.dns.joined(separator: ", "))
            Detail("MTU", value: String(plan.mtu))
            Detail("Keepalive", value: plan.keepalive.map { "\($0)초" } ?? "끔")
          }.padding(18).panel(14)
        }.frame(height: 235)
        if plan.needsDNSChoice { DNSSelection(plan: plan, choice: $choice) }
        if draft.masked.contains("<preshared-key>") && !text.contains("<preshared-key>") {
          Label(
            "사전 공유 키가 변경되거나 삭제돼요. 서버 설정과 일치하는지 확인하세요.",
            systemImage: "key"
          ).foregroundStyle(Color.overlap)
        }
        if plan.overlaps_mesh {
          Label("Tailscale과 경로가 겹쳐요.", systemImage: "exclamationmark.triangle").foregroundStyle(
            Color.overlap)
        }
        Text("이 Mac의 키체인에 저장하고 다음 연결부터 적용해요. 원본 .conf 파일은 유지돼요.")
          .foregroundStyle(.secondary)
      } else {
        Text("기존 개인 키와 사전 공유 키는 가려져 있어요. 그대로 두면 유지되고, 새로 입력한 키는 화면에 표시돼요.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        PlainConfigText(text: $text).frame(height: 330).padding(10).panel(13)
        Text("저장하면 Passage에만 적용돼요. 원본 .conf 파일은 유지돼요.").font(.ui(size: 13)).foregroundStyle(
          .secondary)
      }
      if let message {
        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Color.overlap)
          .fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        if plan != nil {
          Button("다시 편집") {
            plan = nil
            message = nil
          }
        }
        Spacer()
        Button("취소") {
          if text != draft.masked { discard = true } else { dismiss() }
        }.keyboardShortcut(.cancelAction)
        Button(plan == nil ? "변경 내용 확인" : "저장") {
          do {
            message = nil
            if plan == nil {
              var bytes = try draft.restore(text)
              defer { bytes.resetBytes(in: 0..<bytes.count) }
              plan = try Plan.inspect(bytes)
            } else {
              try m.saveConfig(draft, text: text, choice: choice)
              dismiss()
            }
          } catch { message = (error as? Notice)?.text ?? "설정을 저장하지 못했어요." }
        }.disabled(text == draft.masked || m.activeID == draft.profile.id)
          .keyboardShortcut("s", modifiers: .command)
      }.controlSize(.large)
    }
    .font(.ui(size: 14)).padding(26).frame(width: 620).background { Wash() }
    .interactiveDismissDisabled(text != draft.masked)
    .confirmationDialog("변경한 내용을 버릴까요?", isPresented: $discard, titleVisibility: .visible) {
      Button("변경 내용 버리기", role: .destructive) { dismiss() }
      Button("계속 편집", role: .cancel) {}
    }
  }
}

private struct PlainConfigText: NSViewRepresentable {
  @Binding var text: String
  class Coordinator: NSObject, NSTextViewDelegate {
    let value: Binding<String>
    init(_ value: Binding<String>) { self.value = value }
    func textDidChange(_ notification: Notification) {
      if let view = notification.object as? NSTextView { value.wrappedValue = view.string }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator($text) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    scroll.drawsBackground = false
    let view = scroll.documentView as! NSTextView
    view.drawsBackground = false
    view.isRichText = false
    view.importsGraphics = false
    view.allowsUndo = true
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isAutomaticDataDetectionEnabled = false
    if #available(macOS 15, *) { view.writingToolsBehavior = .none }
    view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    view.textColor = .labelColor
    view.setAccessibilityLabel("WireGuard .conf")
    view.string = text
    view.delegate = context.coordinator
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {}
}
