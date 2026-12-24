import AppKit
import Security

enum Keychain {
    /// A downloaded Alice carries the helper inside and sets it up once. It is never replaced by an update.
    private static let packed = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/keyhelper")
    private static let helper: String = {
        let dir = NSHomeDirectory() + "/Library/Application Support/Alice", fm = FileManager.default
        guard fm.fileExists(atPath: packed.path) else { return dir + "/keyhelper" }
        let at = dir + "/keyhelper-" + (Bundle.main.bundleIdentifier ?? "alice")
        if !fm.isExecutableFile(atPath: at), let d = try? Data(contentsOf: packed) {
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            fm.createFile(atPath: at, contents: d, attributes: [.posixPermissions: 0o755])
        }
        return at
    }()
    /// Alice --check-key: proves a key can be saved and read back, without touching one that is already there.
    static func check() -> String {
        guard hasHelper else { return "no helper" }
        if read() != nil { return "a key is saved and readable" }
        let ok = save("check-only"); _ = run("clear")
        return ok && read() == nil ? "saving, reading and clearing a key works" : "saving a key failed"
    }
    /// Used only when the app was built without a signing certificate, so there is no helper. macOS then asks again after each update.
    private static let own: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Bundle.main.bundleIdentifier ?? "alice", kSecAttrAccount as String: "anthropic"]
    private static var hasHelper: Bool { FileManager.default.isExecutableFile(atPath: helper) }

    /// The helper never changes, so macOS never has a reason to ask again. See helper/keyhelper.swift.
    private static func run(_ arg: String, input: String? = nil) -> String? {
        let p = Process(), out = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: helper); p.arguments = [arg]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = inp
        guard (try? p.run()) != nil else { return nil }
        if let input { inp.fileHandleForWriting.write(Data(input.utf8)) }
        try? inp.fileHandleForWriting.close()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: d, encoding: .utf8) : nil
    }

    static func read() -> String? {
        #if TESTCLI
        return nil      // tests never touch the real key
        #else
        if hasHelper { return run("get").flatMap { $0.isEmpty ? nil : $0 } }
        var q = own, out: AnyObject?
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
        #endif
    }
    static func save(_ s: String) -> Bool {
        #if TESTCLI
        return false
        #else
        if hasHelper { return run("set", input: s) != nil && run("get") == s }
        SecItemDelete(own as CFDictionary)
        var q = own
        q[kSecValueData as String] = Data(s.utf8); q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        #endif
    }

    /// Native secure field. The key goes straight to the Keychain.
    @MainActor static func ask() -> String? {
        #if TESTCLI
        return nil
        #endif
        let a = NSAlert()
        a.messageText = "Claude API key"
        a.informativeText = "Paste your key from platform.claude.com. It is stored only in your Mac's Keychain."
        let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        f.placeholderString = "sk-ant-..."
        a.accessoryView = f
        a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let k = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return !k.isEmpty && save(k) ? k : nil
    }
}
