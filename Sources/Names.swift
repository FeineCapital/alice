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
    /// "lite house" becomes the server that sounds like it.
    static func server(_ said: String, in list: [String]? = nil) -> String {
        (list ?? servers).map { ($0, alike($0, said)) }.max { $0.1 < $1.1 }.flatMap { $0.1 >= 0.6 ? $0.0 : nil } ?? said
    }
}
