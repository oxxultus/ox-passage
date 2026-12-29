import AppKit

/// Only ProfileHelper receives the URL. Never use the user's default file handler for secrets.
@MainActor final class MacProfileInstaller: NSObject, ProfileInstaller {
  typealias OpenProfile = @MainActor (URL) async throws -> Void
  private let directory: URL
  private let openProfile: OpenProfile
  private let lifetime: Duration
  private var cleanup: Task<Void, Never>?
  private var isSubmitting = false

  init(
    root: URL = FileManager.default.temporaryDirectory, lifetime: Duration = .seconds(30),
    openProfile: OpenProfile? = nil
  ) {
    directory = root.appendingPathComponent(
      "com.oxxultus.passage.profile-install", isDirectory: true)
    self.openProfile = openProfile ?? Self.openWithApple
    self.lifetime = lifetime
    super.init()
    removeStagedFile()
    NotificationCenter.default.addObserver(
      self, selector: #selector(removeStagedFile), name: NSApplication.willTerminateNotification,
      object: nil)
  }

  private static func openWithApple(_ file: URL) async throws {
    let helper = URL(fileURLWithPath: "/System/Library/CoreServices/ProfileHelper.app")
    guard Bundle(url: helper)?.bundleIdentifier == "com.apple.mcx.ProfileHelper" else {
      throw Notice("macOS 프로필 설치 도구를 찾지 못했어요. VPN 설정에서 직접 추가하세요.")
    }
    let options = NSWorkspace.OpenConfiguration()
    options.addsToRecentItems = false
    _ = try await NSWorkspace.shared.open([file], withApplicationAt: helper, configuration: options)
  }

  @objc private func removeStagedFile() {
    cleanup?.cancel()
    cleanup = nil
    // Never recurse into the staging directory or follow a substituted directory link.
    var info = stat()
    guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
      info.st_uid == getuid(), info.st_mode & 0o077 == 0
    else { return }
    let contents = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    for name in contents where name.hasPrefix("Passage-") && name.hasSuffix(".mobileconfig") {
      unlink(directory.appendingPathComponent(name).path)
    }
    rmdir(directory.path)
  }

  func submit(_ configuration: Data) async throws {
    guard !isSubmitting else { throw Notice("macOS로 전달하고 있어요. 잠시 기다려 주세요.") }
    isSubmitting = true
    defer { isSubmitting = false }
    removeStagedFile()
    guard mkdir(directory.path, 0o700) == 0 else { throw Notice("임시 폴더를 만들 수 없어요. 다시 시도하세요.") }
    do {
      let file = directory.appendingPathComponent("Passage-\(UUID().uuidString).mobileconfig")
      let fd = Darwin.open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
      guard fd >= 0 else { throw Notice("설치 파일을 만들 수 없어요. 저장 공간을 확인하세요.") }
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      try handle.write(contentsOf: configuration)
      try handle.close()
      // LaunchServices can acknowledge the open before the helper reads the file.
      cleanup = Task { [weak self, lifetime] in
        do { try await Task.sleep(for: lifetime) } catch { return }
        self?.removeStagedFile()
      }
      try await openProfile(file)
    } catch {
      removeStagedFile()
      throw (error as? Notice) ?? Notice("macOS에 전달하지 못했어요. 잠시 후 다시 시도하세요.")
    }
  }
}
