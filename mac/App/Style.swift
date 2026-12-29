import SwiftUI

extension Font {
  // Match Cadre's Inter Latin face with macOS fallback for Korean and symbols.
  private static let inter: Bool = {
    guard let url = Bundle.main.url(forResource: "Inter", withExtension: "woff2") else {
      return false
    }
    return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
      || NSFont(name: "Inter-Regular", size: 14) != nil
  }()
  static func ui(size: CGFloat, weight: Font.Weight = .regular) -> Font {
    guard inter else { return .system(size: size, weight: weight) }
    let face =
      weight == .semibold
      ? "_SemiBold" : weight == .medium ? "_Medium" : weight == .bold ? "_Bold" : ""
    return .custom("Inter-Regular" + face, fixedSize: size)
  }
  static var pageTitle: Font { .ui(size: 24, weight: .semibold) }
}
extension Color {
  static let overlap = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 1, green: 0.73, blue: 0.39, alpha: 1)
        : NSColor(srgbRed: 0.63, green: 0.33, blue: 0.04, alpha: 1)
    })
  init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  static let passage = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.52, green: 0.72, blue: 1, alpha: 1)
        : NSColor(srgbRed: 0.12, green: 0.33, blue: 0.88, alpha: 1)
    })
  static let online = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.3, green: 0.85, blue: 0.7, alpha: 1)
        : NSColor(srgbRed: 0.01, green: 0.45, blue: 0.32, alpha: 1)
    })
}
struct Wash: View {
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let dark = scheme == .dark
    GeometryReader { proxy in
      let w = proxy.size.width
      let h = proxy.size.height
      Color(rgb: dark ? 0x151821 : 0xf3f6fb)
        .overlay(glow(dark ? 0x385D94 : 0xBCD9FA, 0.14, 0.09, w * 0.44, dark ? 0.48 : 0.75))
        .overlay(glow(dark ? 0x624C91 : 0xDBC9F6, 0.82, 0, w * 0.42, dark ? 0.34 : 0.52))
        .overlay(glow(dark ? 0x237D8B : 0xBCEBE8, 0.95, 1, h * 0.69, dark ? 0.24 : 0.45))
        .overlay(glow(dark ? 0x723E58 : 0xFFD8C6, 0.28, 1, h * 0.55, dark ? 0.22 : 0.44))
    }.ignoresSafeArea()
  }
  func glow(_ c: Int, _ x: Double, _ y: Double, _ r: CGFloat, _ opacity: Double) -> some View {
    RadialGradient(
      colors: [Color(rgb: c).opacity(opacity), Color(rgb: c).opacity(0)],
      center: UnitPoint(x: x, y: y), startRadius: 0, endRadius: r)
  }
}
private struct Panel: ViewModifier {
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceTransparency) var reduce
  var radius: CGFloat
  var selected: Bool
  func body(content: Content) -> some View {
    let dark = scheme == .dark
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    content
      .background(
        (dark ? Color(rgb: selected ? 0x38435a : 0x252a37) : .white)
          .opacity(reduce ? 1 : selected ? 0.92 : dark ? 0.71 : 0.61), in: shape
      )
      .overlay(
        shape.strokeBorder(.white.opacity(dark ? 0.13 : 0.82), lineWidth: 0.9).allowsHitTesting(
          false)
      )
      .shadow(color: Color(rgb: 0x132743).opacity(selected ? 0.07 : 0.045), radius: 8, y: 3)
  }
}
extension View {
  func panel(_ radius: CGFloat = 19, selected: Bool = false) -> some View {
    modifier(Panel(radius: radius, selected: selected))
  }
  @ViewBuilder func liquid(_ radius: CGFloat = 13) -> some View {
    if #available(macOS 26, *) {
      self.glassEffect(.regular.interactive(), in: .rect(cornerRadius: radius))
    } else {
      self.panel(radius, selected: true)
    }
  }
  func heading() -> some View { font(.ui(size: 16, weight: .semibold)) }
}
struct Brand: View {
  // The menu bar may infer its color from a different screen's appearance.
  // Preserve the white artwork there, and tint the sidebar copy independently.
  static let artwork: NSImage = {
    let image =
      Bundle.main.url(forResource: "menubar", withExtension: "svg")
      .flatMap { NSImage(contentsOf: $0) } ?? NSImage(
        systemSymbolName: "lock.shield.fill", accessibilityDescription: "Passage")!
    image.isTemplate = false
    image.size = NSSize(width: 20, height: 18)
    return image
  }()
  var body: some View {
    Image(nsImage: Self.artwork).renderingMode(.template).resizable().scaledToFit()
  }
}
struct ProfileMark: View {
  let id: ProfileID
  var body: some View {
    switch id {
    case .wireGuard: Image(systemName: "server.rack")
    case .l2tp: Image(systemName: "lock.shield")
    case .tailscale: MeshMark().frame(width: 18, height: 18)
    }
  }
}
struct ProfileTitle: View {
  @ObservedObject var m: Model
  let id: ProfileID
  let name: String
  var body: some View {
    let starred = m.isFavorite(id)
    HStack {
      Button { m.iconPicker = id } label: {
        CustomProfileMark(m: m, id: id, size: 21).font(.system(size: 20))
          .frame(width: 32, height: 32).modifier(Hover())
      }.buttonStyle(.plain).help("아이콘 변경").accessibilityLabel("아이콘 변경")
      Text(name).font(.pageTitle).lineLimit(1).truncationMode(.middle).help(name)
      Glyph(starred ? "star.fill" : "star", starred ? "즐겨찾기 해제" : "즐겨찾기에 추가") {
        m.toggleFavorite(id)
      }.foregroundStyle(starred ? Color.yellow : Color.secondary).fixedSize()
    }
  }
}
struct MeshMark: View {
  var body: some View {
    Canvas { context, size in
      let step = min(size.width, size.height) / 3
      for i in 0..<9 {
        let rect = CGRect(
          x: CGFloat(i % 3) * step + 0.10 * step, y: CGFloat(i / 3) * step + 0.10 * step,
          width: 0.80 * step, height: 0.80 * step)
        context.opacity = [3, 4, 5, 7].contains(i) ? 1 : 0.3
        context.fill(Path(ellipseIn: rect), with: .foreground)
      }
    }
  }
}
struct Hover: ViewModifier {
  @State private var over = false
  func body(content: Content) -> some View {
    content.contentShape(Rectangle()).background(
      Color.primary.opacity(over ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 10)
    )
    .onHover { over = $0 }
  }
}
struct Glyph: View {
  let icon, title: String
  let action: () -> Void
  init(_ icon: String, _ title: String, action: @escaping () -> Void) {
    self.icon = icon
    self.title = title
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 30, height: 30)
        .modifier(Hover())
    }
    .buttonStyle(.plain).help(title).accessibilityLabel(title)
  }
}
struct Action: View {
  let title, icon: String
  let action: () -> Void
  init(_ title: String, _ icon: String, action: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 7) {
        Image(systemName: icon).foregroundStyle(Color.passage).accessibilityHidden(true)
        Text(title).foregroundStyle(Color.primary)
      }.font(.ui(size: 13, weight: .semibold))
        .padding(.horizontal, 17).frame(height: 39).contentShape(Rectangle()).background(
          .background.opacity(0.40), in: RoundedRectangle(cornerRadius: 13)
        ).liquid()
    }.buttonStyle(.plain)
  }
}
struct Status: View {
  let title: String, on: Bool
  var body: some View {
    HStack(spacing: 7) {
      Circle().fill(on ? Color(rgb: 0x10a67b) : Color.secondary).frame(width: 8, height: 8)
      Text(title).foregroundStyle(on ? Color.online : Color.secondary).fontWeight(.semibold)
    }.font(.ui(size: 13))
  }
}
struct RowIcon: View {
  let system: String
  var body: some View {
    Image(systemName: system).font(.system(size: 18, weight: .medium)).foregroundStyle(
      Color.passage
    )
    .frame(width: 41, height: 41).background(
      Color.passage.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
  }
}

struct Detail: View {
  let key, value: String
  init(_ key: String, value: String) {
    self.key = key
    self.value = value
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 24) {
      Text(key).foregroundStyle(.secondary).fixedSize()
      Spacer(minLength: 0)
      Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
    }.frame(maxWidth: .infinity)
  }
}
