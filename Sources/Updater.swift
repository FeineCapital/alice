import AppKit
import Security

/// One-click updates from the project's GitHub releases. A new version is only installed when it carries the same
/// signature as this copy and is newer, so whoever controls the download still can't slip in something else.
@MainActor
final class Updater {
    private unowned let c: Controller
    private(set) var ready: (version: String, url: URL)?
    private(set) var busy = false
    private var timer: Timer?
    private static let latest = URL(string: "https://api.github.com/repos/FeineCapital/alice/releases/latest")!
    private static let page = URL(string: "https://github.com/FeineCapital/alice/releases/latest")!
    private static let files = "https://github.com/FeineCapital/alice/releases/download/"
    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    init(_ c: Controller) { self.c = c }

    /// A copy built from source is updated by building it again.
    func start() {
        guard !Fixer.canFix else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in _ = Task { @MainActor in await self?.check() } }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in _ = Task { @MainActor in await self?.check() } }
        t.tolerance = 900; RunLoop.main.add(t, forMode: .common); timer = t
    }

    func check() async {
        guard !busy else { return }
        var r = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200, let found = Self.parse(d) else { return }
        ready = Self.newer(found.version, than: Self.current) ? found : nil
        c.dash.refresh()
        let d2 = UserDefaults.standard
        if let v = ready?.version, d2.string(forKey: "toldUpdate") != v, c.state == .idle { d2.set(v, forKey: "toldUpdate"); c.pill.say("Update ready", secs: 8) }
    }

    static func parse(_ d: Data) -> (version: String, url: URL)? {
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let tag = j["tag_name"] as? String,
              let a = (j["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Alice.dmg" }), let s = a["browser_download_url"] as? String, s.hasPrefix(files), let u = URL(string: s) else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return v.range(of: "^\\d+(\\.\\d+){1,3}$", options: .regularExpression) == nil ? nil : (v, u)
    }
    /// 2.10 is newer than 2.9.
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }
        return false
    }

    #if TESTCLI
    func pretend(_ v: String) { ready = (v, Self.page) }
    #endif

    /// The button, or "update yourself".
    func install() {
        guard !busy else { return }
        if Fixer.canFix { c.pill.say("Built from source"); return }
        Task {
            if ready == nil { await check() }
            guard let r = ready else { c.pill.say("Up to date"); return }
            busy = true; c.dash.refresh(); c.pill.say("Updating", secs: 30)
            do {
                try await Self.fetch(r.url, version: r.version)
                Log.action("updated to \(r.version)")
                Self.reopen(); NSApp.terminate(nil)
            } catch {
                busy = false; Log.action("update failed: \(error.localizedDescription)"); c.dash.refresh()
                c.bubble.fail(error.localizedDescription)
                if (error as? Failure)?.msg == Self.blocked { NSWorkspace.shared.open(Self.page) }
            }
        }
    }
    private static let blocked = "macOS won't let me replace myself. Download the new version instead."

    private static func fetch(_ url: URL, version: String) async throws {
        let here = Bundle.main.bundleURL, fm = FileManager.default
        guard !here.path.contains("/AppTranslocation/"), !here.path.hasPrefix("/Volumes/") else { throw Failure("Move Alice to Applications first, then try again.") }
        guard let mine = requirement(of: nil) else { throw Failure("This copy can't check updates. Download the new version instead.") }
        let dir = fm.temporaryDirectory.appendingPathComponent("AliceUpdate-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }

        guard let (tmp, resp) = try? await URLSession.shared.download(from: url), (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The update didn't download. Check your internet.") }
        let dmg = dir.appendingPathComponent("Alice.dmg"), mount = dir.appendingPathComponent("mount"), new = dir.appendingPathComponent("Alice.app")
        try fm.moveItem(at: tmp, to: dmg)
        try await Task.detached {
            try run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
            defer { try? run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]) }
            try run("/usr/bin/ditto", [mount.appendingPathComponent("Alice.app").path, new.path])
        }.value
        // Checked after copying, on the exact files that get installed
        try verify(new, requirement: mine, version: version, over: current)
        do { _ = try fm.replaceItemAt(here, withItemAt: new, options: []) } catch { throw Failure(blocked) }
        try verify(here, requirement: mine, version: version, over: nil)
    }

    /// Who signed an app, as a rule another app can be held to. Nil for unsigned and ad hoc copies, which name no signer.
    nonisolated static func requirement(of app: URL?) -> SecRequirement? {
        var code: SecStaticCode?, req: SecRequirement?, text: CFString?
        if let app { guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess else { return nil } }
        else { var me: SecCode?; guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &code) == errSecSuccess else { return nil } }
        guard let code, SecCodeCopyDesignatedRequirement(code, [], &req) == errSecSuccess, let req, SecRequirementCopyString(req, [], &text) == errSecSuccess, let s = text as String?, s.contains("certificate"), s.contains("identifier") else { return nil }
        return req
    }
    nonisolated static func verify(_ app: URL, requirement: SecRequirement, version: String, over: String?) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code, SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { throw Failure("That update isn't signed by Alice's developer, so I didn't install it.") }
        // Read from the checked file itself, not from what the website says
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")), v = info?["CFBundleShortVersionString"] as? String ?? ""
        guard v == version, over.map({ newer(v, than: $0) }) ?? true else { throw Failure("That update isn't the version it says it is, so I didn't install it.") }
    }
    private nonisolated static func run(_ tool: String, _ args: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure("The update couldn't be opened.") }
    }
    /// Waits for this copy to quit, then opens the new one.
    private static func reopen() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? p.run()
    }
}
