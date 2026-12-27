import Foundation
import IOKit.ps

/// Quick facts shown in the bubble, without opening anything.
enum Answers {
    /// Tools whose result is itself the answer.
    static let tools: Set<String> = ["weather", "mac_info", "my_city", "math"]

    // MARK: this Mac

    static func mac(_ what: String) throws -> String {
        let df = DateFormatter()
        switch what {
        case "time": df.dateFormat = "h:mm a"; return "It's \(df.string(from: Date()))."
        case "date": df.dateFormat = "EEEE, MMMM d"; return "It's \(df.string(from: Date()))."
        case "storage":
            let v = try URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
            let f = ByteCountFormatter(); f.countStyle = .file
            return "You have \(f.string(fromByteCount: v.volumeAvailableCapacityForImportantUsage ?? 0)) free out of \(f.string(fromByteCount: Int64(v.volumeTotalCapacity ?? 0)))."
        case "battery":
            guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { throw Failure("I couldn't read the battery.") }
            for s in list {
                guard let d = IOPSGetPowerSourceDescription(blob, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let now = d[kIOPSCurrentCapacityKey] as? Int, let top = d[kIOPSMaxCapacityKey] as? Int, top > 0 else { continue }
                let pct = Int((Double(now) / Double(top) * 100).rounded()), charging = d[kIOPSIsChargingKey] as? Bool ?? false
                if charging { return "\(pct)% and charging." }
                if d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue { return "\(pct)%, plugged in." }
                let m = d[kIOPSTimeToEmptyKey] as? Int ?? -1
                return "\(pct)%" + (m > 0 ? ", about \(m >= 60 ? "\(m / 60) hr " : "")\(m % 60) min left." : ".")
            }
            return "This Mac has no battery."
        default: throw Failure("I can check battery, storage, time or date.")
        }
    }

    // MARK: weather, from Open-Meteo (no account or key; it only gets the city)

    struct Place: Codable { let name, region: String; let lat, lon: Double; var label: String { region.isEmpty || region == name ? name : "\(name), \(region)" } }
    /// The user's own city, kept only in this Mac's preferences.
    static var home: Place? {
        get { UserDefaults.standard.data(forKey: "home").flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "home") }
    }
    private static let states: [String: String] = Dictionary(uniqueKeysWithValues: "al alabama,ak alaska,az arizona,ar arkansas,ca california,co colorado,ct connecticut,de delaware,fl florida,ga georgia,hi hawaii,id idaho,il illinois,in indiana,ia iowa,ks kansas,ky kentucky,la louisiana,me maine,md maryland,ma massachusetts,mi michigan,mn minnesota,ms mississippi,mo missouri,mt montana,ne nebraska,nv nevada,nh new hampshire,nj new jersey,nm new mexico,ny new york,nc north carolina,nd north dakota,oh ohio,ok oklahoma,or oregon,pa pennsylvania,ri rhode island,sc south carolina,sd south dakota,tn tennessee,tx texas,ut utah,vt vermont,va virginia,wa washington,wv west virginia,wi wisconsin,wy wyoming".components(separatedBy: ",").map { let p = $0.split(separator: " ", maxSplits: 1); return (String(p[0]), String(p[1])) })

    private static func get(_ url: String, _ q: [String: String]) async throws -> [String: Any] {
        var c = URLComponents(string: url)!
        c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        do {
            let (d, _) = try await URLSession.shared.data(from: c.url!)
            guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], j["error"] == nil else { throw Failure("") }
            return j
        } catch let e as URLError where e.code == .cancelled { throw CancellationError() } catch { throw Failure("I couldn't reach the weather service. Check your internet.") }
    }

    /// "atlanta", "atlanta georgia" and "atlanta, ga" all work.
    static func place(_ said: String) async throws -> Place {
        let w = said.lowercased().replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ".", with: "").split(separator: " ").map(String.init)
        guard !w.isEmpty, w.count < 8 else { throw Failure("Which city?") }
        for k in stride(from: w.count, to: 0, by: -1) {
            let rest = w[k...].joined(separator: " "), want = states[rest] ?? rest
            let r = try await get("https://geocoding-api.open-meteo.com/v1/search", ["name": w[..<k].joined(separator: " "), "count": want.isEmpty ? "1" : "20"])["results"] as? [[String: Any]] ?? []
            let hit = want.isEmpty ? r.first : r.first { p in ["admin1", "country", "country_code"].contains { (p[$0] as? String)?.lowercased() == want } }
            if let p = hit, let n = p["name"] as? String, let a = p["latitude"] as? Double, let o = p["longitude"] as? Double { return Place(name: n, region: p["admin1"] as? String ?? p["country"] as? String ?? "", lat: a, lon: o) }
        }
        throw Failure("I couldn't find a place called \(said).")
    }

    private static func sky(_ c: Int) -> String {
        switch c {
        case 0: return "clear"
        case 1: return "mostly clear"
        case 2: return "partly cloudy"
        case 3: return "cloudy"
        case 45, 48: return "foggy"
        case 51...57: return "drizzling"
        case 61...67, 80...82: return "rainy"
        case 71...77, 85, 86: return "snowy"
        case 95...99: return "stormy"
        default: return "mixed"
        }
    }

    static func weather(_ p: Place, day: String) async throws -> String {
        let us = Locale.current.measurementSystem == .us
        let j = try await get("https://api.open-meteo.com/v1/forecast", [
            "latitude": "\(p.lat)", "longitude": "\(p.lon)", "timezone": "auto", "forecast_days": "7", "current": "temperature_2m,apparent_temperature,weather_code",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max", "temperature_unit": us ? "fahrenheit" : "celsius"])
        guard let c = j["current"] as? [String: Any], let d = j["daily"] as? [String: Any], let days = d["time"] as? [String], days.count > 1 else { throw Failure("The weather service sent something I couldn't read.") }
        func n(_ v: Any?) -> Int { Int(((v as? NSNumber)?.doubleValue ?? 0).rounded()) }
        func at(_ k: String, _ i: Int) -> Int { let a = d[k] as? [Any] ?? []; return i < a.count ? n(a[i]) : 0 }
        func line(_ i: Int) -> String { "high \(at("temperature_2m_max", i))°, low \(at("temperature_2m_min", i))°, \(at("precipitation_probability_max", i))% \(sky(at("weather_code", i)) == "snowy" ? "snow" : "rain")" }
        switch day {
        case "tomorrow": return "Tomorrow in \(p.name): \(sky(at("weather_code", 1))).\nH\(line(1).dropFirst())."
        case "week":
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            let o = DateFormatter(); o.dateFormat = "EEE"
            let all = days.indices.map { i in "\(i == 0 ? "Today" : f.date(from: days[i]).map(o.string) ?? days[i]): \(at("temperature_2m_max", i))° \(sky(at("weather_code", i)))" }
            return "\(p.name) this week: " + stride(from: 0, to: all.count, by: 2).map { all[$0..<min($0 + 2, all.count)].joined(separator: ", ") }.joined(separator: ", ")
        default:
            let t = n(c["temperature_2m"]), feels = n(c["apparent_temperature"])
            return "It's \(t)° and \(sky(n(c["weather_code"]))) in \(p.name)\(abs(t - feels) > 4 ? ", feels like \(feels)°" : "").\nH\(line(0).dropFirst())."
        }
    }

    // MARK: matching spoken questions

    static func match(_ s: String) -> Fast.Call? {
        func m(_ p: String, _ t: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: "^(?:\(p))$"), let r = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
            return (1..<max(1, r.numberOfRanges)).map { i in Range(r.range(at: i), in: t).map { String(t[$0]) } ?? "" }
        }
        let ask = "(?:what's|whats|what is|how's|how is|tell me|give me|check|show me|get|pull up|i want)?(?: me)? ?(?:the |my |today's |tomorrow's )?"
        if m("what time is it|\(ask)(?:current )?time", s) != nil { return ("mac_info", ["what": "time"]) }
        if m("what day is it|what day is today|\(ask)(?:date|day)(?: today)?|what's today", s) != nil { return ("mac_info", ["what": "date"]) }
        if m("how much (?:battery|charge)(?: life)?(?: do i have| is left| have i got)?(?: left)?|\(ask)battery(?: life| level| percentage| at| percent)*|how's my battery(?: doing)?", s) != nil { return ("mac_info", ["what": "battery"]) }
        if m("how much (?:storage|disk space|space)(?: do i have| is left)?(?: left| free)?(?: on my mac)?", s) != nil { return ("mac_info", ["what": "storage"]) }
        if let g = m("(?:i live in|i'm in|my city is|set my city to|change my city to) ([a-z .,'-]+)", s), !["a", "the", "my"].contains(g[0].components(separatedBy: " ")[0]) { return ("my_city", ["city": g[0]]) }

        // Pull the day out first, so "in Miami tomorrow" and "tomorrow in Miami" are the same question.
        var w = s, day = "now"
        if s.contains("tomorrow") { day = "tomorrow" } else if s.range(of: "\\bweek\\b", options: .regularExpression) != nil { day = "week" }
        w = w.replacingOccurrences(of: "tomorrow's", with: "the").replacingOccurrences(of: "(?: (?:for|this|the|right|like))* (?:today|tonight|tomorrow|now|currently|outside|week)\\b", with: "", options: .regularExpression)
        let place = "(?: (?:in|for|at) ([a-z .,'-]+))?"
        let hit = m("\(ask)(?:weather|forecast|temperature)(?: forecast| report)?(?: like| looking| look| going to be| gonna be)*\(place)", w)
            ?? m("what's it like\(place)", w) ?? m("(?:how (?:hot|cold|warm)|what temperature) is it(?: going to be| gonna be)?\(place)", w)
            ?? m("(?:is it|will it|is it going to|is it gonna)(?: be)? (?:rain|raining|snow|snowing|hot|cold|sunny|cloudy|stormy)\(place)|do i need (?:an umbrella|a jacket|a coat)", w)
        guard let g = hit, !(w.hasPrefix("what's it like") && s == w) else { return nil }
        var a: [String: Any] = ["day": day]
        if !g[0].isEmpty, !["my city", "my area", "here", "my town"].contains(g[0]) { a["city"] = g[0] }
        return ("weather", a)
    }
}
