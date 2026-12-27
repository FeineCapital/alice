import Foundation

/// Names the user says often. They teach the recognizer and repair names it still gets wrong. Kept only in this Mac's preferences.
enum Names {
    static var servers: [String] {
        get { UserDefaults.standard.stringArray(forKey: "servers") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "servers") }
    }
    static func plain(_ s: String) -> [Character] { s.lowercased().filter { $0.isLetter || $0.isNumber }.map { $0 } }

    static func alike(_ a: String, _ b: String) -> Double {
        let x = plain(a), y = plain(b)
        if x.isEmpty || y.isEmpty { return 0 }
        var p = Array(0...y.count)
        for i in 1...x.count {
            var c = [i]
            for j in 1...y.count { c.append(min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))) }
            p = c
        }
        return 1 - Double(p[y.count]) / Double(max(x.count, y.count))
    }
    /// The recognizer writes these right once it knows them. It takes about a hundred.
    static let spoken = ["Airbnb", "Vrbo", "Booking.com", "Expedia", "Kayak", "Tripadvisor", "Zillow", "Redfin", "Yelp", "OpenTable", "DoorDash", "Uber Eats", "Grubhub", "Instacart", "Ticketmaster", "StubHub", "Amazon", "eBay", "Etsy", "Walmart", "Best Buy", "Costco", "IKEA",
                         "Wayfair", "Craigslist", "Facebook Marketplace", "LinkedIn", "Reddit", "TikTok", "Instagram", "Pinterest", "Twitch", "Netflix", "Hulu", "Spotify", "ESPN", "Google Calendar", "Google Drive", "Google Docs", "Google Maps", "Google Flights", "Notion", "Canva", "Figma",
                         "PayPal", "Venmo", "Coinbase", "Robinhood", "Polymarket", "DexScreener", "CoinGecko", "TradingView", "GitHub", "Perplexity"]
    private static var heard: [String: String] { get { UserDefaults.standard.dictionary(forKey: "heardSites") as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: "heardSites") } }
    private static var used: (name: String, at: Date)?
    /// "Door dash", "air b n b": the site that was meant, by what Claude once made of the same words, by its letters, or by a very close sound.
    static func site(_ said: String) -> String? {
        let k = said.lowercased(), p = plain(said); guard p.count > 3, k.split(separator: " ").count < 5 else { return nil }
        if ["tick tock", "tic tac", "tick tac", "tic toc", "ticktock"].contains(k) { return "tiktok" }
        if let s = heard[k], Mac.sites[s] != nil { used = (k, Date()); return s }
        if let s = Mac.sites.keys.first(where: { $0.count > 3 && plain($0) == p }) { return s }
        let near = p.count > 4 && !["canvas", "motion", "medium"].contains(k) ? Mac.sites.keys.filter { $0.count > 4 && $0.first == k.first && alike($0, said) >= 0.8 } : []
        return near.count == 1 ? near[0] : nil
    }
    private static let named = try! NSRegularExpression(pattern: "^(?:(?:hey|alice|ok|okay|so|now|please|can you|could you|i want you to|go ahead and|alright|yo) )*(?:open|open up|go to|go on|go onto|pull up|bring up|take me to|get on|hop on|launch)(?: up)?(?: to)? (?:the |my )?(.{4,30}?)(?: (?:and|then|to|for|so)\\b.*)?$")
    /// Claude had to work out which site was meant. The next time the same words are enough.
    static func learn(_ said: String, _ tool: String, _ input: [String: Any]) {
        let t = Live.key(said)
        guard tool == "chrome", input["action"] as? String == "open", let to = input["target"] as? String, !Memory.isSecret(said), let m = named.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t) else { return }
        let k = String(t[r]), w = k.split(separator: " ").map(String.init), host = Mac.webURL(to)?.host
        guard w.count < 5, Mac.sites[k] == nil, Set(w).isDisjoint(with: ["it", "that", "this", "there", "one", "ones", "site", "website", "page", "tab", "tabs", "link", "same", "other", "new", "first", "second", "last", "next", "something", "chrome", "browser", "google"]),
              let u = Mac.webURL(to), ["", "/"].contains(u.path), u.query == nil, let s = Mac.sites.keys.sorted().first(where: { URL(string: Mac.sites[$0]!)?.host == host && ["", "/"].contains(URL(string: Mac.sites[$0]!)!.path) }) else { return }
        var h = heard; if h.count > 100, let x = h.keys.randomElement() { h[x] = nil }
        h[k] = s; heard = h
    }
    /// "No, not that one" right after: those words mean something else.
    static func doubt() { if let u = used, Date().timeIntervalSince(u.at) < 25 { var h = heard; h[u.name] = nil; heard = h; used = nil } }
    /// "lite house" becomes the server that sounds like it.
    static func server(_ said: String, in list: [String]? = nil) -> String {
        (list ?? servers).map { ($0, alike($0, said)) }.max { $0.1 < $1.1 }.flatMap { $0.1 >= 0.6 ? $0.0 : nil } ?? said
    }
}
