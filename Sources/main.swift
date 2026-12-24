import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = MainActor.assumeIsolated { Controller() }
#if TESTCLI
MainActor.assumeIsolated { TestCLI.run(controller) }
#else
app.delegate = controller
#endif
app.run()
