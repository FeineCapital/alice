import AppKit

/// Talks to Chrome with its own Apple Events, sent straight from here. The osascript program can do the same, but starting it
/// takes an eighth of a second every time, and a single step on a page asks several things.
@MainActor
enum Chrome {
    typealias Thing = NSAppleEventDescriptor
    /// The tab or window that was meant isn't there anymore, or has moved.
    struct Gone: Error {}
    /// No answer in time. The page may just have been swapped for another one.
    struct Slow: Error {}
    private static let line = DispatchQueue(label: "alice.chrome", qos: .userInitiated, attributes: .concurrent)
    nonisolated private static func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    // MARK: naming things the way Chrome does

    private static func spec(_ want: String, _ form: String, _ key: Thing, _ of: Thing?) -> Thing {
        let r = Thing.record()
        for (k, v) in [("want", Thing(typeCode: code(want))), ("form", Thing(enumCode: code(form))), ("seld", key), ("from", of ?? .null())] { r.setDescriptor(v, forKeyword: code(k)) }
        return r.coerce(toDescriptorType: code("obj ")) ?? .null()
    }
    /// The window in front, or the one with this id. Tests are locked to one of their own.
    static func window(_ id: String? = nil) -> Thing {
        #if TESTCLI
        let id = id ?? ProcessInfo.processInfo.environment["TESTWIN"]
        #endif
        return id.map { spec("cwin", "ID  ", Thing(string: $0), nil) } ?? spec("cwin", "indx", Thing(int32: 1), nil)
    }
    static func tab(_ t: Pages.Tab) -> Thing { spec("CrTb", "ID  ", Thing(string: t.id), window(t.win)) }
    private static func every(_ kind: String, of x: Thing?) -> Thing { var all = code("all "); return spec(kind, "indx", Thing(descriptorType: code("abso"), data: Data(bytes: &all, count: 4)) ?? .null(), x) }
    private static func part(_ p: String, _ x: Thing) -> Thing { spec("prop", "prop", Thing(typeCode: code(p)), x) }

    // MARK: asking

    private static func send(_ kind: String, _ id: String, _ x: Thing, _ more: [String: Thing] = [:], secs: Double) async throws -> Thing? {
        try Task.checkCancellation()
        let app = Pages.app
        return try await withCheckedThrowingContinuation { k in
            line.async {
                let e = Thing.appleEvent(withEventClass: code(kind), eventID: code(id), targetDescriptor: Thing(bundleIdentifier: app), returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
                e.setParam(x, forKeyword: keyDirectObject); for (n, v) in more { e.setParam(v, forKeyword: code(n)) }
                do {
                    let r = try e.sendEvent(options: [.waitForReply], timeout: secs), bad = Int(r.paramDescriptor(forKeyword: code("errn"))?.int32Value ?? 0), says = r.paramDescriptor(forKeyword: code("errs"))?.stringValue ?? ""
                    if says.localizedCaseInsensitiveContains("JavaScript through AppleScript is turned off") { throw Pages.off }
                    if bad != 0 { throw NSError(domain: NSOSStatusErrorDomain, code: bad) }
                    k.resume(returning: r.paramDescriptor(forKeyword: keyDirectObject))
                } catch let e as NSError where e.domain == NSOSStatusErrorDomain {
                    switch e.code {
                    case -1743: k.resume(throwing: Failure("I need Automation access. Turn it on for Alice in System Settings, Privacy & Security, Automation."))
                    case -600, -609: k.resume(throwing: Failure("Chrome isn't open."))
                    case -1728, -1719: k.resume(throwing: Gone())
                    case -1712: k.resume(throwing: Slow())
                    default: k.resume(throwing: Failure("Chrome didn't answer."))
                    }
                } catch { k.resume(throwing: error) }
            }
        }
    }
    private static func get(_ p: String, _ x: Thing) async throws -> Thing? { try await send("core", "getd", part(p, x), secs: 4) }
    private static func texts(_ d: Thing?) -> [String] { guard let d else { return [] }; return d.numberOfItems > 0 ? (1...d.numberOfItems).map { d.atIndex($0)?.stringValue ?? "" } : d.stringValue.map { [$0] } ?? [] }

    /// Runs a line in the page. Nil while there is no page to run it in.
    static func js(_ line: String, in t: Pages.Tab, secs: Double = 5) async throws -> String? {
        do { return try await send("CrSu", "ExJa", tab(t), ["JvSc": Thing(string: line)], secs: secs)?.stringValue } catch is Gone {
            // It may only have moved to another window
            guard let n = try await tabs().first(where: { $0.id == t.id }) else { throw Failure("That tab was closed.") }
            return try await send("CrSu", "ExJa", tab(n), ["JvSc": Thing(string: line)], secs: secs)?.stringValue
        }
    }
    /// The tab in front, with its title.
    static func front() async throws -> (tab: Pages.Tab, title: String)? {
        do {
            let w = window(), a = part("acTa", w)
            guard let win = try await get("ID  ", w)?.stringValue, let id = try await get("ID  ", a)?.stringValue else { return nil }
            return (Pages.Tab(win: win, id: id, url: try await get("URL ", a)?.stringValue ?? ""), try await get("pnam", a)?.stringValue ?? "")
        } catch is Gone { return nil }
    }
    /// All tabs, the front window first, and in each window the one that shows.
    static func tabs() async throws -> [Pages.Tab] {
        var out: [Pages.Tab] = []
        for w in (try? await texts(get("ID  ", every("cwin", of: nil)))) ?? [] {
            #if TESTCLI
            if let only = ProcessInfo.processInfo.environment["TESTWIN"], w != only { continue }
            #endif
            let x = window(w), ids = texts(try? await get("ID  ", every("CrTb", of: x))), urls = texts(try? await get("URL ", every("CrTb", of: x))), a = Int((try? await get("acTI", x))?.int32Value ?? 1) - 1
            guard ids.count == urls.count else { continue }
            let all = zip(ids, urls).map { Pages.Tab(win: w, id: $0, url: $1) }
            out += all.indices.contains(a) ? [all[a]] + all.enumerated().filter { $0.offset != a }.map(\.element) : all
        }
        return out
    }
}
