import AppKit
import OSLog

let log = Logger(subsystem: "io.github.leekasm.AttachedRefresh", category: "Flash")
let osVersion = ProcessInfo.processInfo.operatingSystemVersion

let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"

if CommandLine.arguments.contains("--test") {
    runRegressionTests()
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if CommandLine.arguments.contains("--diag") {
    runDiagnostics()
    exit(0)
}
if CommandLine.arguments.contains("--flash") {
    DispatchQueue.main.async { flashIcons { app.terminate(nil) } }
    app.run()
} else {
    let companion = AppDelegate()
    app.delegate = companion
    withExtendedLifetime(companion) { app.run() }
}
