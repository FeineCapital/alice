import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
#if !TESTCLI
if CommandLine.arguments.contains("--check-key") { print(Keychain.check()); exit(0) }
if CommandLine.arguments.contains("--check-claude") { Task { @MainActor in print(await Brain().check()); exit(0) }; dispatchMain() }
#endif
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = MainActor.assumeIsolated { Controller() }
#if TESTCLI
MainActor.assumeIsolated { TestCLI.run(controller) }
#else
app.delegate = controller
#endif
app.run()
