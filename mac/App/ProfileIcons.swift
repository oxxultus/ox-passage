import SwiftUI

extension ProfileID {
  var iconKey: String {
    switch self {
    case .wireGuard(let uuid): return "wireguard." + uuid.uuidString
    case .l2tp(let serviceID): return "l2tp." + serviceID
    case .tailscale: return "tailscale"
    }
  }
}

struct ProfileIconChoice: Codable, Equatable {
  enum Kind: String, Codable { case lucide, emoji, monogram }
  let kind: Kind
  let value: String
  var color = "blue"

  static func letters(_ input: String) -> String? {
    let value = input.precomposedStringWithCompatibilityMapping
      .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard (1...2).contains(value.count), value.utf8.count <= 32,
      value.allSatisfy({ $0.isLetter || $0.isNumber })
    else { return nil }
    return value
  }

  static func emoji(_ input: String) -> String? {
    guard let first = input.trimmingCharacters(in: .whitespacesAndNewlines).first else {
      return nil
    }
    let scalars = first.unicodeScalars
    guard let base = scalars.first, base.properties.isEmoji, scalars.count <= 32,
      base.value > 127 || scalars.last?.value == 0x20E3
    else { return nil }
    return String(first)
  }

  fileprivate var valid: Bool {
    guard IconTone.all.contains(where: { $0.id == color }) else { return false }
    switch kind {
    case .lucide: return LucideIcons.paths[value] != nil
    case .emoji: return Self.emoji(value) == value
    case .monogram: return Self.letters(value) == value
    }
  }

  private static let key = "profileIcons.v1"
  #if PASSAGE_TEST
    @MainActor private static var testData: Data?
  #endif

  @MainActor static func load() -> [String: Self] {
    #if PASSAGE_TEST
      let data = testData
    #else
      let data = UserDefaults.standard.data(forKey: key)
    #endif
    guard let data, let icons = try? JSONDecoder().decode([String: Self].self, from: data) else {
      return [:]
    }
    return icons.filter { $0.value.valid }
  }

  @MainActor fileprivate static func save(_ icons: [String: Self]) {
    guard let data = try? JSONEncoder().encode(icons) else { return }
    #if PASSAGE_TEST
      testData = data
    #else
      UserDefaults.standard.set(data, forKey: key)
    #endif
  }
}

extension Model {
  func setProfileIcon(_ id: ProfileID, choice: ProfileIconChoice?) {
    guard choice?.valid != false, profileIcons[id.iconKey] != choice else { return }
    profileIcons[id.iconKey] = choice
    ProfileIconChoice.save(profileIcons)
  }
}

// Cadre projectIconColors.ts, using the 600/400 foreground pair and the 500 swatch.
private struct IconTone: Identifiable {
  let id: String, label: String
  let light: Int, dark: Int, swatch: Int

  static let all = [
    IconTone(id: "gray", label: "회색", light: 0x4b5563, dark: 0x9ca3af, swatch: 0x6b7280),
    IconTone(id: "red", label: "빨강", light: 0xdc2626, dark: 0xf87171, swatch: 0xef4444),
    IconTone(id: "orange", label: "주황", light: 0xea580c, dark: 0xfb923c, swatch: 0xf97316),
    IconTone(id: "amber", label: "호박색", light: 0xd97706, dark: 0xfbbf24, swatch: 0xf59e0b),
    IconTone(id: "yellow", label: "노랑", light: 0xca8a04, dark: 0xfacc15, swatch: 0xeab308),
    IconTone(id: "lime", label: "연두", light: 0x65a30d, dark: 0xa3e635, swatch: 0x84cc16),
    IconTone(id: "green", label: "초록", light: 0x16a34a, dark: 0x4ade80, swatch: 0x22c55e),
    IconTone(id: "emerald", label: "에메랄드", light: 0x059669, dark: 0x34d399, swatch: 0x10b981),
    IconTone(id: "teal", label: "청록", light: 0x0d9488, dark: 0x2dd4bf, swatch: 0x14b8a6),
    IconTone(id: "cyan", label: "옥색", light: 0x0891b2, dark: 0x22d3ee, swatch: 0x06b6d4),
    IconTone(id: "sky", label: "하늘색", light: 0x0284c7, dark: 0x38bdf8, swatch: 0x0ea5e9),
    IconTone(id: "blue", label: "파랑", light: 0x2563eb, dark: 0x60a5fa, swatch: 0x3b82f6),
    IconTone(id: "indigo", label: "남색", light: 0x4f46e5, dark: 0x818cf8, swatch: 0x6366f1),
    IconTone(id: "violet", label: "보라", light: 0x7c3aed, dark: 0xa78bfa, swatch: 0x8b5cf6),
    IconTone(id: "purple", label: "자주", light: 0x9333ea, dark: 0xc084fc, swatch: 0xa855f7),
    IconTone(id: "fuchsia", label: "푸크시아", light: 0xc026d3, dark: 0xe879f9, swatch: 0xd946ef),
    IconTone(id: "pink", label: "분홍", light: 0xdb2777, dark: 0xf472b6, swatch: 0xec4899),
    IconTone(id: "rose", label: "장미색", light: 0xe11d48, dark: 0xfb7185, swatch: 0xf43f5e),
  ]

  static func ink(_ name: String, _ scheme: ColorScheme) -> Color {
    guard let tone = all.first(where: { $0.id == name }) else { return .passage }
    return Color(rgb: scheme == .dark ? tone.dark : tone.light)
  }
}

struct IconGroup: Identifiable {
  let id: String
  let items: [String]
  init(_ title: String, _ items: [String]) {
    id = title
    self.items = items
  }
  init(_ title: String, _ values: String) {
    self.init(title, values.split(separator: " ").map(String.init))
  }
}

// Categories and order mirror Cadre's projectIconOptions.ts. Paths are from
// lucide-react 0.564.0 dynamicIconImports and __iconNode (see Lucide-LICENSE.txt).
enum LucideIcons {
  static let groups = [
    IconGroup(
      "업무",
      "briefcase kanban list-todo clipboard-list calendar target flag trophy presentation chart-line chart-pie users message-square mail inbox megaphone handshake"
    ),
    IconGroup(
      "개발",
      "folder-code code-2 terminal braces bug git-branch git-pull-request git-merge git-commit-horizontal server database cpu bot sparkles workflow blocks puzzle cloud-cog"
    ),
    IconGroup(
      "파일",
      "folder folder-open folder-git-2 file file-text file-code files archive book-open notebook-pen bookmark image paperclip package"
    ),
    IconGroup(
      "상태",
      "circle-check circle-alert circle-dot clock hourglass timer eye shield-check lock flame zap star heart pin bell"
    ),
    IconGroup(
      "사물",
      "rocket wrench cog lightbulb flask-conical key palette pen-tool camera music gamepad-2 gift coffee shopping-bag brain"
    ),
    IconGroup(
      "장소", "globe-2 cloud smartphone monitor layers-3 house map compass plane leaf sun moon"),
  ]
  static let emojis = [
    IconGroup("업무와 기술", "💻 🖥️ ⌨️ 📱 🌐 🤖 🧠 ⚙️ 🛠️ 🧪 🗄️ ☁️ 📦 🔒"),
    IconGroup("아이디어와 상태", "🚀 ✨ ⚡ 🔥 💡 🧩 📊 📚"),
    IconGroup("취미와 일상", "🎮 🎵 🎬 🖼️ 🛍️ 🦄 🐙 🌱"),
  ]
  static let paths: [String: String] = {
    guard
      let url = Bundle.main.url(
        forResource: "LucideIcons", withExtension: "json", subdirectory: "ProfileIcons"),
      let data = try? Data(contentsOf: url),
      let icons = try? JSONDecoder().decode([String: String].self, from: data)
    else { return [:] }
    return icons
  }()
  private static let names = paths.keys.sorted()
  private static let titles: [String: String] = {
    let labels = """
      서류가방 칸반 할일 체크리스트 달력 목표 깃발 트로피 발표 꺾은선그래프 원형그래프 사용자 메시지 메일 받은편지함 확성기 악수
      코드폴더 코드 터미널 괄호 버그 브랜치 풀리퀘스트 병합 커밋 서버 데이터베이스 프로세서 로봇 반짝임 워크플로 블록 퍼즐 클라우드설정
      폴더 열린폴더 깃폴더 파일 문서 코드파일 파일목록 보관함 책 노트 책갈피 사진 클립 상자
      확인 경고 점 시계 모래시계 타이머 눈 보안방패 자물쇠 불꽃 번개 별 하트 핀 알림
      로켓 렌치 설정 전구 실험 열쇠 팔레트 펜 카메라 음악 게임 선물 커피 쇼핑 두뇌
      지구 구름 휴대폰 모니터 레이어 집 지도 나침반 비행기 나뭇잎 해 달
      """
    return Dictionary(
      uniqueKeysWithValues: zip(
        groups.flatMap(\.items),
        labels.split(whereSeparator: \.isWhitespace).map(String.init)))
  }()

  static func title(_ name: String) -> String {
    titles[name] ?? name.replacingOccurrences(of: "-", with: " ")
  }

  static func search(_ query: String) -> [String] {
    let term = query.lowercased().replacingOccurrences(of: " ", with: "-")
    var seen = Set<String>()
    return names.filter { name in
      guard let path = paths[name], name.contains(term) || titles[name]?.contains(term) == true
      else { return false }
      return seen.insert(path).inserted
    }
  }

  @MainActor private static let cache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 192
    return cache
  }()

  @MainActor static func image(_ name: String) -> NSImage? {
    if let image = cache.object(forKey: name as NSString) { return image }
    guard let path = paths[name] else { return nil }
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"
      fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">\(path)</svg>
      """
    guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
    image.isTemplate = true
    cache.setObject(image, forKey: name as NSString)
    return image
  }
}

private struct IconGlyph: View {
  let choice: ProfileIconChoice
  let size: CGFloat
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    Group {
      switch choice.kind {
      case .lucide:
        if let image = LucideIcons.image(choice.value) {
          Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
        } else {
          Image(systemName: "network")
        }
      case .emoji: Text(choice.value).font(.system(size: size * 0.92))
      case .monogram:
        Text(choice.value).font(.ui(size: size * 0.78, weight: .bold))
          .lineLimit(1).minimumScaleFactor(0.5)
      }
    }
    .frame(width: size, height: size)
    .foregroundStyle(IconTone.ink(choice.color, scheme))
  }
}

struct CustomProfileMark: View {
  @ObservedObject var m: Model
  let id: ProfileID
  var size: CGFloat = 18

  var body: some View {
    if let choice = m.profileIcons[id.iconKey] {
      IconGlyph(choice: choice, size: size)
    } else {
      ProfileMark(id: id)
    }
  }
}

struct ProfileIconPicker: View {
  @ObservedObject var m: Model
  let id: ProfileID
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var scheme
  @State private var kind: ProfileIconChoice.Kind
  @State private var icon: String
  @State private var color: String
  @State private var emoji: String
  @State private var customEmoji = ""
  @State private var letters: String
  @State private var query = ""

  init(m: Model, id: ProfileID) {
    self.m = m
    self.id = id
    let saved = m.profileIcons[id.iconKey]
    _kind = State(initialValue: saved?.kind ?? .lucide)
    _color = State(initialValue: saved?.color ?? "blue")
    func value(_ kind: ProfileIconChoice.Kind) -> String? {
      saved?.kind == kind ? saved?.value : nil
    }
    _icon = State(initialValue: value(.lucide) ?? "shield-check")
    _emoji = State(initialValue: value(.emoji) ?? "🌐")
    _letters = State(initialValue: value(.monogram) ?? "")
  }

  private var iconGroups: [IconGroup] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !term.isEmpty { return [IconGroup("검색 결과", LucideIcons.search(term))] }
    let groups = LucideIcons.groups
    if groups.contains(where: { $0.items.contains(icon) }) { return groups }
    return [IconGroup("현재 선택", [icon])] + groups
  }

  private var draft: ProfileIconChoice? {
    switch kind {
    case .lucide: return ProfileIconChoice(kind: kind, value: icon, color: color)
    case .emoji:
      return ProfileIconChoice.emoji(customEmoji.isEmpty ? emoji : customEmoji).map {
        ProfileIconChoice(kind: kind, value: $0)
      }
    case .monogram:
      return ProfileIconChoice.letters(letters).map {
        ProfileIconChoice(kind: kind, value: $0, color: color)
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 13) {
        Group {
          if let draft {
            IconGlyph(choice: draft, size: 27)
          } else {
            ProfileMark(id: id).foregroundStyle(.secondary)
          }
        }.frame(width: 48, height: 48).panel(14)
        VStack(alignment: .leading, spacing: 4) {
          Text("프로필 아이콘 변경").font(.ui(size: 18, weight: .semibold))
          Text(m.catalog.first { $0.id == id }?.name ?? id.kind)
            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        }
        Spacer()
      }
      Picker("종류", selection: $kind) {
        Text("아이콘").tag(ProfileIconChoice.Kind.lucide)
        Text("이모지").tag(ProfileIconChoice.Kind.emoji)
        Text("이니셜").tag(ProfileIconChoice.Kind.monogram)
      }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
      if kind != .emoji { palette }
      switch kind {
      case .lucide:
        field("아이콘 검색", text: $query, search: true)
        grid(iconGroups).id(query)
      case .emoji:
        grid(LucideIcons.emojis)
        field("다른 이모지 붙여넣기", text: $customEmoji)
      case .monogram:
        field("이니셜", text: $letters)
        Text("한글, 영문 또는 숫자를 한두 글자 입력하세요.")
          .foregroundStyle(draft == nil && !letters.isEmpty ? Color.red : .secondary)
      }
      HStack {
        Button("기본값으로 복원") {
          m.setProfileIcon(id, choice: nil)
          dismiss()
        }.disabled(m.profileIcons[id.iconKey] == nil)
        Spacer()
        Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("저장") {
          guard let draft else { return }
          m.setProfileIcon(id, choice: draft)
          dismiss()
        }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(draft == nil)
      }.controlSize(.large)
    }
    .font(.ui(size: 13)).padding(24).frame(width: 504).background { Wash() }.tint(.passage)
  }

  private func field(_ prompt: String, text: Binding<String>, search: Bool = false) -> some View {
    HStack(spacing: 9) {
      if search { Image(systemName: "magnifyingglass").foregroundStyle(.secondary) }
      TextField(prompt, text: text).textFieldStyle(.plain)
      if !text.wrappedValue.isEmpty {
        Button {
          text.wrappedValue = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel("지우기")
      }
    }.padding(.horizontal, 13).frame(height: 36).panel(11)
  }

  private var palette: some View {
    HStack(spacing: 0) {
      ForEach(IconTone.all) { tone in
        let selected = color == tone.id
        Button {
          color = tone.id
        } label: {
          Circle().fill(Color(rgb: tone.swatch)).frame(width: 17, height: 17)
            .padding(2.5).overlay(
              Circle().stroke(Color.primary.opacity(selected ? 0.75 : 0), lineWidth: 1.5)
            )
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(tone.label).accessibilityLabel(tone.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }

  private func grid(_ groups: [IconGroup]) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(groups) { group in
          if group.items.isEmpty {
            Text("검색 결과가 없어요.").foregroundStyle(.secondary)
              .frame(maxWidth: .infinity).padding(.top, 90)
          } else {
            Text(group.id).font(.ui(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 37), spacing: 5)], spacing: 3) {
              ForEach(group.items, id: \.self) { item in option(item) }
            }
          }
        }
      }.padding(14)
    }.frame(height: kind == .emoji ? 276 : 238).panel(15)
  }

  private func option(_ item: String) -> some View {
    let isEmoji = kind == .emoji
    let selected = draft?.value == item
    let name = isEmoji ? item : LucideIcons.title(item)
    let ink = isEmoji ? Color.passage : IconTone.ink(color, scheme)
    return Button {
      if isEmoji {
        emoji = item
        customEmoji = ""
      } else {
        icon = item
      }
    } label: {
      Group {
        if isEmoji {
          Text(item).font(.system(size: 21))
        } else if let image = LucideIcons.image(item) {
          Image(nsImage: image).renderingMode(.template).resizable()
            .frame(width: 19, height: 19)
            .foregroundStyle(selected ? ink : Color.primary.opacity(0.73))
        }
      }
      .frame(width: 37, height: 35).modifier(Hover())
      .background(ink.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(ink.opacity(selected ? 0.6 : 0)))
    }
    .buttonStyle(.plain).help(name).accessibilityLabel(name)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
