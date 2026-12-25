import AppKit

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
        Snapshot.run(path: args[i + 1])
    }
    if args.contains("--dump-system") {
        DumpSystem.run()
    }
    if args.contains("--dump-windows") {
        DumpWindows.run()
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
