import SwiftUI

@MainActor func checkProfileIcons(_ model: Model) throws {
  let curated = LucideIcons.groups.flatMap(\.items)
  precondition(curated.count == 91 && Set(curated).count == 91)
  precondition(curated.allSatisfy { LucideIcons.image($0) != nil })
  precondition(LucideIcons.search("wiFi").contains("wifi"))
  precondition(LucideIcons.search("서버").contains("server"))
  precondition(LucideIcons.search("git branch").contains("git-branch"))
  precondition(ProfileIconChoice.letters(" kr ") == "KR")
  precondition(ProfileIconChoice.letters("서울") == "서울")
  precondition(ProfileIconChoice.letters("abc") == nil && ProfileIconChoice.letters("!") == nil)
  precondition(ProfileIconChoice.emoji(" 🇰🇷abc") == "🇰🇷" && ProfileIconChoice.emoji("1") == nil)
  precondition(LucideIcons.emojis.flatMap(\.items).allSatisfy { ProfileIconChoice.emoji($0) == $0 })

  // PASSAGE_TEST stores the serialized preferences in memory.
  let uuid = UUID()
  let wg = ProfileID.wireGuard(uuid)
  let l2tp = ProfileID.l2tp(uuid.uuidString)
  let icon = ProfileIconChoice(kind: .lucide, value: "briefcase", color: "indigo")
  let emoji = ProfileIconChoice(kind: .emoji, value: "🚀")
  let letters = ProfileIconChoice(kind: .monogram, value: "서울", color: "emerald")
  let original = model.profileIcons
  model.setProfileIcon(wg, choice: emoji)
  model.setProfileIcon(l2tp, choice: letters)
  model.setProfileIcon(.tailscale, choice: icon)
  let loaded = ProfileIconChoice.load()
  precondition(loaded[wg.iconKey] == emoji && loaded[l2tp.iconKey] == letters)
  precondition(loaded[ProfileID.tailscale.iconKey] == icon)
  try iconSnapshot(model, "picker")
  try iconSnapshot(model, "picker-dark", scheme: .dark)
  model.setProfileIcon(.tailscale, choice: emoji)
  try iconSnapshot(model, "emoji")
  model.setProfileIcon(.tailscale, choice: letters)
  try iconSnapshot(model, "monogram")
  for id in [wg, l2tp, .tailscale] {
    model.setProfileIcon(id, choice: original[id.iconKey])
  }
  precondition(model.profileIcons == original && ProfileIconChoice.load() == original)
  print("Passed: profile icon catalog, rendering, search, editing, reset and persistence")
}

@MainActor private func iconSnapshot(_ model: Model, _ label: String, scheme: ColorScheme = .light)
  throws
{
  guard CommandLine.arguments.contains("--screenshots") else { return }
  let host = NSHostingView(
    rootView: ProfileIconPicker(m: model, id: .tailscale)
      .environment(\.colorScheme, scheme).fixedSize())
  let window = NSWindow(
    contentRect: NSRect(origin: .zero, size: host.fittingSize),
    styleMask: [.borderless], backing: .buffered, defer: false)
  window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  host.displayIfNeeded()
  let bmp = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
  host.cacheDisplay(in: host.bounds, to: bmp)
  try bmp.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: ".work/actual-icon-\(label).png"))
  window.orderOut(nil)
}
