import Foundation

private enum Profiles {
  static let operations = ProfileOperations(
    list: {
      guard let data = run(["list", "-type", "configuration", "-output", "stdout-xml"])
      else { return nil }
      return InstalledConfigurations(data: data, user: NSUserName())
    },
    lookup: ServiceSnapshot.disconnected,
    erase: { target in
      // The host has confirmed this single user profile. No elevation, password or wildcard.
      run(["remove", "-type", "configuration", "-identifier", target.identifier, "-forced"]) != nil
    })

  private static func run(_ arguments: [String]) -> Data? {
    guard getuid() != 0, getuid() == geteuid() else { return nil }
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/profiles")
    process.arguments = arguments
    process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
    process.standardInput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    process.standardOutput = output
    do { try process.run() } catch { return nil }
    let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
    defer { timeout.cancel() }
    var result = Data()
    let handle = output.fileHandleForReading
    do {
      while let bytes = try handle.read(upToCount: 65536), !bytes.isEmpty {
        guard result.count + bytes.count <= 8 * 1024 * 1024 else {
          process.terminate()
          return nil
        }
        result.append(bytes)
      }
    } catch {
      if process.isRunning { process.terminate() }
      return nil
    }
    process.waitUntilExit()
    return process.terminationReason == .exit && process.terminationStatus == 0 ? result : nil
  }
}

final class Agent: NSObject, NSXPCListenerDelegate, ProfileManagement {
  private let queue = DispatchQueue(label: "com.oxxultus.passage.profiles.requests")

  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    guard connection.effectiveUserIdentifier == geteuid() else { return false }
    connection.setCodeSigningRequirement(ProfileService.requirement(ProfileService.app))
    connection.exportedInterface = NSXPCInterface(with: ProfileManagement.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }

  func review(_ serviceID: String, reply: @escaping (Data?) -> Void) {
    queue.async {
      guard let target = Profiles.operations.review(serviceID) else { return reply(nil) }
      reply(try? JSONEncoder().encode(target))
    }
  }

  func remove(_ confirmation: Data, reply: @escaping (Bool) -> Void) {
    queue.async {
      guard confirmation.count <= 4096,
        let target = try? JSONDecoder().decode(ProfileRemoval.self, from: confirmation)
      else { return reply(false) }
      reply(Profiles.operations.remove(target))
    }
  }
}

let agent = Agent()
let listener = NSXPCListener.service()
listener.delegate = agent
listener.resume()
