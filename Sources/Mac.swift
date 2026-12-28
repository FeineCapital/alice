import AppKit
import AudioToolbox
import CoreAudio

/// Direct Mac commands.
enum Mac {
    @discardableResult
    static func osa(_ script: String, _ args: [String] = [], timeout: Double = 20) async throws -> String {
        #if TESTCLI
        let script = script.replacingOccurrences(of: "\n[ \t]*activate(?=\n)", with: "", options: .regularExpression)      // tests never bring anything to the front
        // Whatever a test asks for, the user's own Chrome is out of reach
        if script.contains("application \"Google Chrome\"") || script.contains(chromeID + "\"") { throw Failure("Tests never touch the real Chrome.") }
        #endif
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script] + args
        p.standardOutput = out; p.standardError = err
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { k in
                p.terminationHandler = { p in
                    let o = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    if p.terminationStatus == 0 { k.resume(returning: o.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    else if e.contains("-1743") { k.resume(throwing: Failure("I need Automation access. Turn it on for Alice in System Settings, Privacy & Security, Automation.")) }
                    else { k.resume(throwing: Failure(e.isEmpty ? "The script stopped." : String(e.prefix(200)))) }
                }
                do { try p.run() } catch { p.terminationHandler = nil; k.resume(throwing: error); return }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
    }

    private static var apps: [(name: String, url: URL, core: Bool)] = [], appsRead = Date.distantPast
    private static let appLock = NSLock()
    private static func appList() -> [(name: String, url: URL, core: Bool)] {
        appLock.lock(); defer { appLock.unlock() }
        if Date().timeIntervalSince(appsRead) > 60 {
            appsRead = Date()
            apps = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"].flatMap { d in
                ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { ($0.dropLast(4).lowercased(), URL(fileURLWithPath: d + "/" + $0), d == "/System/Library/CoreServices") }
            }
        }
        return apps
    }
    static func findApp(_ name: String, exact: Bool = false) -> URL? {
        let n = name.lowercased().replacingOccurrences(of: ".app", with: "")
        let alias = ["chrome": "google chrome", "settings": "system settings", "system preferences": "system settings", "imessage": "messages",
                     "vs code": "visual studio code", "code": "visual studio code", "apple music": "music", "browser": "google chrome"]
        let want = alias[n] ?? n, all = appList()
        if let a = all.first(where: { $0.name == want }) { return a.url }
        return exact || want.count < 4 ? nil : all.first { !$0.core && $0.name.hasPrefix(want) }?.url
    }

    /// Not one of Apple's, and not a website saved as an app by Chrome.
    static func isOwnApp(_ u: URL) -> Bool { !u.path.hasPrefix("/System/") && !u.path.contains("Chrome Apps") && !(Bundle(url: u)?.bundleIdentifier ?? "").hasPrefix("com.apple.") }

    static func open(_ url: URL) async throws {
        #if TESTCLI
        if ProcessInfo.processInfo.environment["REAL"] == nil { print("WOULD OPEN", url.lastPathComponent); return }
        #endif
        let c = NSWorkspace.OpenConfiguration(); c.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: c)
    }

    @MainActor static func quit(_ name: String) throws {
        guard let u = findApp(name), let a = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == u.path }) else { throw Failure("\(name) isn't running.") }
        a.terminate()   // polite quit: apps still ask about unsaved work
    }

    static let chromeID = "com.google.Chrome"
    /// Same-site moves stay in the tab. "here" uses the tab in front, "any" also looks for another tab of that site, "switch" only brings that tab forward.
    enum Reuse: String { case none, here, any, `switch` }
    static func staysInTab(_ u: URL) -> Bool { ["www.youtube.com", "soundcloud.com", "www.google.com"].contains(u.host ?? "") || u.path.hasPrefix("/search") || searchSite(u.absoluteString) != nil }

    /// True when a page was really loaded, false when it was already open and only came forward.
    @discardableResult @MainActor static func chromeOpen(_ url: URL, reuse: Reuse = .none) async throws -> Bool {
        #if TESTCLI
        guard ProcessInfo.processInfo.environment["CHROME_ID"] != nil else { print("WOULD OPEN", url, reuse); return true }      // tests never touch the user's own Chrome
        #endif
        if let host = url.host {
            // All in one go, because every extra script costs a tenth of a second. An empty tab is used up before a new one is made.
            let r = try? await osa("""
            on run argv
              set u to item 1 of argv
              set site to "https://" & (item 2 of argv) & "/"
              set howTo to item 3 of argv
              if application id "\(Pages.app)" is not running then return "none"
              tell application id "\(Pages.app)"
                if (count of windows) is 0 then return "none"
                set t to active tab of front window
                set now to URL of t
                if howTo is "here" and (now is u or now is (u & "/") or (now & "/") is u) then
                  activate
                  return "had"
                end if
                if howTo is not "none" and (now starts with site or (now & "/") is site) then
                  if howTo is not "switch" then
                    try
                      execute t javascript (item 4 of argv)
                    end try
                    set URL of t to u
                  end if
                  activate
                  if howTo is "switch" then return "had"
                  return "ok"
                end if
                if howTo is "any" or howTo is "switch" then
                  repeat with w in windows
                    set i to 0
                    repeat with x in (get URL of tabs of w)
                      set i to i + 1
                      if (x as text) starts with site then
                        if howTo is not "switch" then set URL of tab i of w to u
                        set active tab index of w to i
                        set index of w to 1
                        activate
                        if howTo is "switch" then return "had"
                        return "ok"
                      end if
                    end repeat
                  end repeat
                end if
                if now is "chrome://newtab/" or now is "about:blank" or now is "chrome://new-tab-page/" then
                  set URL of t to u
                else
                  tell front window to make new tab with properties {URL:u}
                end if
                activate
              end tell
              return "ok"
            end run
            """, [url.absoluteString, host, reuse.rawValue, url.fragment == nil ? "window.__aliceOld=1" : "0"], timeout: 5)      // the old page is marked, so it is never read as the new one
            try Task.checkCancellation()
            if r == "ok" || r == "had" { return r == "ok" }
        }
        guard let c = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Pages.app) else { throw Failure("Chrome isn't installed.") }
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        _ = try await NSWorkspace.shared.open([url], withApplicationAt: c, configuration: cfg)
        return true
    }
    @MainActor static func chromeFront() {
        #if TESTCLI
        return
        #endif
        NSRunningApplication.runningApplications(withBundleIdentifier: chromeID).first?.activate(options: [])
    }

    static let sites = ["soundcloud": "https://soundcloud.com", "youtube": "https://www.youtube.com", "x": "https://x.com/home", "twitter": "https://x.com/home",
                        "gmail": "https://mail.google.com/mail/u/0/", "my email": "https://mail.google.com/mail/u/0/", "discord web": "https://discord.com/channels/@me",
                        "google": "https://www.google.com", "github": "https://github.com", "reddit": "https://www.reddit.com", "instagram": "https://www.instagram.com",
                        "facebook": "https://www.facebook.com", "claude": "https://claude.ai", "chatgpt": "https://chatgpt.com", "netflix": "https://www.netflix.com",
                        "amazon": "https://www.amazon.com", "ebay": "https://www.ebay.com", "walmart": "https://www.walmart.com", "etsy": "https://www.etsy.com", "best buy": "https://www.bestbuy.com", "wikipedia": "https://en.wikipedia.org", "google maps": "https://maps.google.com", "google calendar": "https://calendar.google.com", "google drive": "https://drive.google.com",
                        "airbnb": "https://www.airbnb.com", "vrbo": "https://www.vrbo.com", "booking": "https://www.booking.com", "expedia": "https://www.expedia.com", "kayak": "https://www.kayak.com", "tripadvisor": "https://www.tripadvisor.com", "google flights": "https://www.google.com/travel/flights", "skyscanner": "https://www.skyscanner.com", "delta": "https://www.delta.com", "united": "https://www.united.com", "american airlines": "https://www.aa.com", "southwest": "https://www.southwest.com", "jetblue": "https://www.jetblue.com", "marriott": "https://www.marriott.com", "hilton": "https://www.hilton.com", "uber": "https://m.uber.com", "lyft": "https://www.lyft.com", "turo": "https://turo.com", "zillow": "https://www.zillow.com", "redfin": "https://www.redfin.com", "apartments.com": "https://www.apartments.com", "realtor.com": "https://www.realtor.com", "yelp": "https://www.yelp.com", "opentable": "https://www.opentable.com", "resy": "https://resy.com", "doordash": "https://www.doordash.com", "uber eats": "https://www.ubereats.com", "grubhub": "https://www.grubhub.com", "instacart": "https://www.instacart.com", "ticketmaster": "https://www.ticketmaster.com", "stubhub": "https://www.stubhub.com", "seatgeek": "https://seatgeek.com", "eventbrite": "https://www.eventbrite.com", "target": "https://www.target.com", "costco": "https://www.costco.com", "home depot": "https://www.homedepot.com", "lowe's": "https://www.lowes.com", "ikea": "https://www.ikea.com/us/en/", "wayfair": "https://www.wayfair.com", "nike": "https://www.nike.com", "adidas": "https://www.adidas.com/us", "sephora": "https://www.sephora.com", "macy's": "https://www.macys.com", "aliexpress": "https://www.aliexpress.com", "temu": "https://www.temu.com", "shein": "https://us.shein.com", "facebook marketplace": "https://www.facebook.com/marketplace/", "craigslist": "https://www.craigslist.org", "linkedin": "https://www.linkedin.com", "indeed": "https://www.indeed.com", "tiktok": "https://www.tiktok.com", "pinterest": "https://www.pinterest.com", "twitch": "https://www.twitch.tv", "threads": "https://www.threads.com", "bluesky": "https://bsky.app", "hulu": "https://www.hulu.com", "disney plus": "https://www.disneyplus.com", "prime video": "https://www.amazon.com/gp/video/storefront", "hbo max": "https://www.hbomax.com", "peacock": "https://www.peacocktv.com", "paramount plus": "https://www.paramountplus.com", "youtube tv": "https://tv.youtube.com", "youtube music": "https://music.youtube.com", "spotify": "https://open.spotify.com", "apple music": "https://music.apple.com", "imdb": "https://www.imdb.com", "rotten tomatoes": "https://www.rottentomatoes.com", "espn": "https://www.espn.com", "nba": "https://www.nba.com", "nfl": "https://www.nfl.com", "cnn": "https://www.cnn.com", "new york times": "https://www.nytimes.com", "the verge": "https://www.theverge.com", "hacker news": "https://news.ycombinator.com", "product hunt": "https://www.producthunt.com", "medium": "https://medium.com", "substack": "https://substack.com", "quora": "https://www.quora.com", "stack overflow": "https://stackoverflow.com", "google docs": "https://docs.google.com/document/u/0/", "google sheets": "https://docs.google.com/spreadsheets/u/0/", "google slides": "https://docs.google.com/presentation/u/0/", "google meet": "https://meet.google.com", "google photos": "https://photos.google.com", "google translate": "https://translate.google.com", "google news": "https://news.google.com", "google trends": "https://trends.google.com", "outlook": "https://outlook.live.com/mail/", "yahoo": "https://www.yahoo.com", "notion": "https://www.notion.so", "canva": "https://www.canva.com", "figma": "https://www.figma.com", "trello": "https://trello.com", "dropbox": "https://www.dropbox.com/home", "paypal": "https://www.paypal.com", "venmo": "https://venmo.com", "robinhood": "https://robinhood.com", "coinbase": "https://www.coinbase.com", "polymarket": "https://polymarket.com", "tradingview": "https://www.tradingview.com", "coingecko": "https://www.coingecko.com", "coinmarketcap": "https://coinmarketcap.com", "dexscreener": "https://dexscreener.com", "gemini": "https://gemini.google.com", "perplexity": "https://www.perplexity.ai", "grok": "https://grok.com", "midjourney": "https://www.midjourney.com", "vercel": "https://vercel.com/dashboard", "railway": "https://railway.com/dashboard", "cloudflare": "https://dash.cloudflare.com", "shopify": "https://www.shopify.com", "etsy shop": "https://www.etsy.com/your/shops/me/dashboard"]

    /// Where a site's own search lives, so "search ..." opens the results directly.
    static let searches = ["amazon": "https://www.amazon.com/s?k=", "ebay": "https://www.ebay.com/sch/i.html?_nkw=", "walmart": "https://www.walmart.com/search?q=", "etsy": "https://www.etsy.com/search?q=", "best buy": "https://www.bestbuy.com/site/searchpage.jsp?st=",
                           "reddit": "https://www.reddit.com/search/?q=", "wikipedia": "https://en.wikipedia.org/w/index.php?search=", "google maps": "https://www.google.com/maps/search/", "google": "https://www.google.com/search?q=", "booking": "https://www.booking.com/searchresults.html?ss=", "target": "https://www.target.com/s?searchTerm=", "ikea": "https://www.ikea.com/us/en/search/?q="]
    static func searchSite(_ url: String) -> String? { searches.first { url.hasPrefix($0.value) }?.key }
    static func search(_ site: String, _ q: String) -> String? { searches[site].map { $0 + (q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") } }

    static func webURL(_ t: String) -> URL? {
        let s = t.trimmingCharacters(in: .whitespaces)
        if let u = sites[s.lowercased()] { return URL(string: u) }
        if s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") { return URL(string: s) }
        if s.range(of: "^[A-Za-z0-9.-]+\\.[A-Za-z]{2,}(/\\S*)?$", options: .regularExpression) != nil { return URL(string: "https://" + s) }
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: s)]
        return c.url
    }

    /// Chrome tabs through AppleScript.
    static func chromeTab(_ action: String, _ target: String) async throws -> String {
        return try await osa("""
        on run argv
          if application id "\(Pages.app)" is not running then error "Chrome isn't open."
          set act to item 1 of argv
          set q to item 2 of argv
          tell application id "\(Pages.app)"
            if act is "list" then
              set out to ""
              repeat with w in windows
                repeat with t in tabs of w
                  set out to out & (title of t) & " | " & (URL of t) & linefeed
                end repeat
              end repeat
              return out
            end if
            if q is "" then
              set t to active tab of front window
              if act is "close" then close t
              if act is "back" then go back t
              if act is "forward" then go forward t
              if act is "reload" then reload t
              if act is "new" then
                tell front window to make new tab
                activate
              end if
              return "ok"
            end if
            repeat with w in windows
              set i to 0
              repeat with t in tabs of w
                set i to i + 1
                if (title of t contains q) or (URL of t contains q) then
                  if act is "close" then
                    close t
                  else
                    set active tab index of w to i
                    set index of w to 1
                    activate
                  end if
                  return "ok"
                end if
              end repeat
            end repeat
          end tell
          error "No tab matches " & q
        end run
        """, [action, target])
    }

    // MARK: playback through the media keys

    /// True while Chrome is sending sound to a speaker.
    static func chromeIsPlaying(_ prefix: String = chromeID, but not: String? = nil) -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return false }
        for id in ids {
            var on = UInt32(0), n = UInt32(4)
            a.mSelector = kAudioProcessPropertyIsRunningOutput
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &on) == noErr, on != 0 else { continue }
            var name: Unmanaged<CFString>?
            n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            a.mSelector = kAudioProcessPropertyBundleID
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &name) == noErr, let b = name?.takeRetainedValue() as String? else { continue }
            if b.hasPrefix(prefix), b != not { return true }
        }
        return false
    }

    /// Any sound at all, apart from her own.
    static func sounds() -> Bool { chromeIsPlaying("", but: Bundle.main.bundleIdentifier) }

    private static var lastMedia = (action: "", at: Date.distantPast)
    /// Same as the media keys on the keyboard. Play and pause share one key, so check first which way it would go.
    /// An app that plays things is open, so the play key has someone to go to.
    static var playerOpen: Bool { NSWorkspace.shared.runningApplications.contains { Fast.plays(app: $0.bundleIdentifier) } }
    @MainActor static func mediaKey(_ action: String) throws -> String {
        guard let code = ["pause": 16, "resume": 16, "next": 17, "previous": 18][action] else { throw Failure("Unknown playback action.") }
        if code == 16 {
            // Chrome holds the speaker for a few seconds after pausing, so trust our own last press for a moment
            let recent = Date().timeIntervalSince(lastMedia.at) < 8
            let playing = recent && lastMedia.action == "pause" ? false : recent && lastMedia.action == "resume" ? true : chromeIsPlaying() || chromeIsPlaying("com.spotify") || chromeIsPlaying("com.apple.Music")
            if playing == (action == "resume") { return action == "pause" ? "Nothing is playing." : "Already playing." }
        }
        guard AX.trusted(prompt: true) else { throw AX.needAccess }
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0, windowNumber: 0, context: nil,
                               subtype: 8, data1: code << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
        if code == 16 { lastMedia = (action, Date()) }
        return "Done."
    }

    // MARK: volume through CoreAudio, instant
    private static func addr(_ sel: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }
    private static func output() -> AudioObjectID {
        var id = AudioObjectID(0), sz = UInt32(4)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &id)
        return id
    }
    static func volume() -> Int? {
        var v = Float32(0), sz = UInt32(4), a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        return AudioObjectGetPropertyData(output(), &a, 0, nil, &sz, &v) == noErr ? Int((v * 100).rounded()) : nil
    }
    static func setVolume(_ n: Int) throws {
        var v = Float32(max(0, min(100, n))) / 100, a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        guard AudioObjectSetPropertyData(output(), &a, 0, nil, 4, &v) == noErr else { throw Failure("This speaker's volume can't be changed from the Mac.") }
        if n > 0 { try? mute(false) }
    }
    static func mute(_ on: Bool) throws {
        var m = UInt32(on ? 1 : 0), a = addr(kAudioDevicePropertyMute)
        guard AudioObjectSetPropertyData(output(), &a, 0, nil, 4, &m) == noErr else { throw Failure("This speaker can't be muted from the Mac.") }
    }

    static func note(_ t: String) async throws {
        #if TESTCLI
        print("WOULD NOTE", t); return
        #endif
        let html = t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\n", with: "<br>")
        try await osa("on run argv\ntell application \"Notes\" to make new note with properties {body:item 1 of argv}\nend run", [html])
    }
}
