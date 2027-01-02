import AppKit

// A small helper that puts windows back if Joindow ends while a group is in the Dock.
if let i = CommandLine.arguments.firstIndex(of: "--guard"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) { Stash.guardProcess(pid) }

// Says whether macOS allows Joindow to move windows. A running app isn't always told when that changes, but a new one knows.
if CommandLine.arguments.contains("--allowed") { exit(AXIsProcessTrusted() ? 0 : 1) }

MainActor.assumeIsolated {
    if let i = CommandLine.arguments.firstIndex(of: "--lookup"), i + 1 < CommandLine.arguments.count {
        Pointer.test(CommandLine.arguments[i + 1])
        exit(0)
    }
    if let i = CommandLine.arguments.firstIndex(of: "--practice"), case let n = CommandLine.arguments[(i + 1)...].compactMap({ Int($0) }), n.count == 8 { Practice.run(n) }
    let app = NSApplication.shared
    if let i = CommandLine.arguments.firstIndex(of: "--card-test"), i + 2 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await cardTest(pid, URL(fileURLWithPath: CommandLine.arguments[i + 2]))
            exit(0)
        }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--fit-test"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await FitWindows(listening: false).selfTest(pid, i + 2 < CommandLine.arguments.count ? pid_t(CommandLine.arguments[i + 2]) : nil)
            exit(0)
        }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--sibling-test"), i + 2 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]), let other = pid_t(CommandLine.arguments[i + 2]) {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await FitWindows(listening: false).siblingTest(pid, other, i + 3 < CommandLine.arguments.count ? CommandLine.arguments[i + 3] : nil)
            exit(0)
        }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--real-test"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await realTest(pid); exit(0) }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--edit-test"), i + 1 < CommandLine.arguments.count {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await editTest(URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0) }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--install-over"), i + 1 < CommandLine.arguments.count {
        let copy = URL(fileURLWithPath: CommandLine.arguments[i + 1])
        Task { @MainActor in
            _ = await Updates.shared.test(as: "0.0.1")
            guard let v = Updates.shared.found else { print("found nothing"); exit(1) }
            do { try await Installer.install(v, over: copy); print("installed \(v)"); exit(0) } catch { print(error.localizedDescription); exit(1) }
        }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--update-test"), i + 1 < CommandLine.arguments.count {
        Task { @MainActor in print(await Updates.shared.test(as: CommandLine.arguments[i + 1])); exit(0) }
        app.run()
    }
    if CommandLine.arguments.contains("--clip-test") {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await FitWindows(listening: false).clipTestOnly(); exit(0) }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--perf-test"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        app.setActivationPolicy(.accessory)
        Task { @MainActor in await FitWindows().perfTest(pid); exit(0) }
        app.run()
    }
    if let i = CommandLine.arguments.firstIndex(of: "--park-test"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        app.setActivationPolicy(.accessory)
        let fit = FitWindows(listening: false)
        Task { @MainActor in await fit.parkTest(pid) }
        withExtendedLifetime(fit) { app.run() }
    }
    if let i = CommandLine.arguments.firstIndex(of: "--where-test"), i + 1 < CommandLine.arguments.count, let pid = pid_t(CommandLine.arguments[i + 1]) {
        FitWindows.writeFrames(pid, "Joindow-where.txt")
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    if CommandLine.arguments.contains("--install-test") { Task { @MainActor in try? await Task.sleep(for: .seconds(2)); await Updates.shared.installNow() } }
    if CommandLine.arguments.contains("--menu-test") { Task { @MainActor in await delegate.menuTest() } }
    withExtendedLifetime(delegate) { app.run() }
}
