import Foundation

/// Small local action log. Records what was done and to whom, never message bodies or keys.
enum Log {
    static let url: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Alice")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("actions.log")
    }()
    private static let q = DispatchQueue(label: "log", qos: .utility)
    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f }()

    /// The last few lines, in memory only. They reach the disk only inside a bug report.
    private static var ring: [String] = []
    private static let lock = NSLock()
    static var recent: [String] { lock.lock(); defer { lock.unlock() }; return ring }
    private static func remember(_ s: String) { lock.lock(); ring.append(s); if ring.count > 40 { ring.removeFirst() }; lock.unlock() }

    /// Off by default. Turned on with: defaults write <bundle id> debug -bool true
    static func debug(_ s: String) { if UserDefaults.standard.bool(forKey: "debug") { action("debug " + s) } else { remember("\(fmt.string(from: Date())) \(s)") } }

    static func action(_ s: String) {
        let line = "\(fmt.string(from: Date())) \(s.replacingOccurrences(of: "\n", with: " ").prefix(300))\n"
        remember(String(line.dropLast()))
        #if TESTCLI
        print("LOG", line, terminator: "")
        #else
        q.async {
            let fm = FileManager.default
            if let n = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, n > 500_000 {
                let old = url.appendingPathExtension("old")
                try? fm.removeItem(at: old); try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        }
        #endif
    }
}
