// Capture only the window belonging to this launch, never the desktop.
import AppKit

let config = NSWorkspace.OpenConfiguration()
config.activates = false
config.createsNewApplicationInstance = true
config.arguments = ["-ApplePersistenceIgnoreState", "YES"] + Array(CommandLine.arguments.dropFirst(3))
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let app: NSRunningApplication = try await withCheckedThrowingContinuation { continuation in
    NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
        if let app { continuation.resume(returning: app) }
        else { continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
    }
}
defer { app.terminate() }
try await Task.sleep(for: .seconds(5))
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
guard let window = windows.first(where: {
    $0[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier &&
    $0[kCGWindowLayer as String] as? Int == 0
}), let id = window[kCGWindowNumber as String] as? Int else {
    throw CocoaError(.fileReadNoSuchFile)
}
let capture = Process()
capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
capture.arguments = ["-x", "-o", "-l", String(id), CommandLine.arguments[2]]
try capture.run()
capture.waitUntilExit()
if capture.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
