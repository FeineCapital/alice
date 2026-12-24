import AppKit

// make.sh                                     draws the whole kit
// make.sh post|square|story "Headline" "Line" [light]    draws one image with your words, into brand/made

let root = URL(fileURLWithPath: CommandLine.arguments[1])
func save(_ a: Art, _ path: String, scale: Double = 1, svg: Bool = true) {
    let u = root.appendingPathComponent(path); try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! a.png(scale).write(to: u.appendingPathExtension("png")); if svg { try! a.svg().write(to: u.appendingPathExtension("svg"), atomically: true, encoding: .utf8) }
}
struct Theme { let back, ink, soft, card, edge: Int; let dark: Bool
    static let night = Theme(back: Ink.dark, ink: Ink.paper, soft: Ink.softDark, card: Ink.card, edge: 0x454541, dark: true), day = Theme(back: Ink.paper, ink: Ink.black, soft: Ink.soft, card: Ink.white, edge: 0xE3E1D8, dark: false) }

extension Art {
    func ground(_ t: Theme) { rect(0, 0, w, h, 0, t.back) }
    func logo(_ x: Double, _ y: Double, _ s: Double, _ t: Theme) { t.dark ? mark(x, y, s) : badge(x, y, s) }
    /// Mark and name side by side. Returns the width.
    @discardableResult func lockup(_ x: Double, _ y: Double, _ s: Double, _ t: Theme) -> Double { let g = t.dark ? 1.17 : 1.08; logo(x, y, s, t); word(x + s * g, y + s * 0.17, s * 0.56, t.ink); return s * g + Art.wordWidth(s * 0.56) }
    /// A question and Alice's answer, as they look in the app.
    func chat(_ x: Double, _ y: Double, _ k: Double, _ t: Theme, ask: String, say: String) {
        let aw = Art.width(ask, 15 * k, .sans) + 36 * k
        rect(x + 360 * k - aw, y, aw, 40 * k, 20 * k, t.dark ? 0x3A3A37 : Ink.lavender); text(ask, x + 360 * k - aw + 18 * k, y + 25.5 * k, 15 * k, .sans, t.dark ? Ink.paper : Ink.black)
        let top = y + 54 * k, hgt = 78 * k
        rect(x, top, 360 * k, hgt, 16 * k, t.card); frame(x, top, 360 * k, hgt, 16 * k, t.edge, 1 * k)
        logo(x + 17 * k, top + 26 * k, 26 * k, t); text(say, x + 58 * k, top + 45 * k, 18 * k, .serif, t.ink)
    }
    /// Name and line on the left, a conversation on the orange shape on the right.
    func hero(_ t: Theme, x0: Double, x1: Double, y0: Double, y1: Double, line: String = "Talk to your Mac.\nIt gets done.") {
        let H = y1 - y0, W = x1 - x0, mid = (y0 + y1) / 2, wh = H * 0.27
        word(x0, mid - H * 0.3, wh, t.ink); block(line, x0 + H * 0.01, mid + H * 0.17, H * 0.088, .serif, t.soft, fit: W * 0.5, gap: 1.3)
        let s = H * 1.02, bx = x1 - s * 0.98, k = H / 330
        fill(Shape.curve(Shape.blob, bx, mid - s / 2, s, close: true), Ink.clay)
        chat(bx + s * 0.5 - 180 * k * 1.0, mid - 66 * k, k, t, ask: "What\u{2019}s the weather?", say: "It\u{2019}s 77\u{B0} and clear in Miami.")
    }
    func poster(_ t: Theme, _ headline: String, _ sub: String) {
        ground(t)
        let m = w * 0.075, tall = h > w * 1.4, size = tall ? w * 0.112 : min(w, h * 1.35) * 0.088
        let s = tall ? w * 0.95 : h * 0.72
        let bx = w - s * 0.74, by = h - s * 0.74
        fill(Shape.curve(Shape.blob, bx, by, s, close: true), Ink.clay)
        stroke(Shape.curve(Shape.A, bx + s * 0.2, by + s * 0.19, s * 0.45), Ink.white, s * 0.043)
        lockup(m, m * 0.9, w * (tall ? 0.115 : 0.075), t)
        let y = block(headline, m, tall ? h * 0.3 : h * 0.41, size, .serifBold, t.ink, fit: tall ? w - m * 2 : w * 0.62, gap: 1.14)
        block(sub, m, y + size * 0.12, size * 0.42, .sans, t.soft, fit: tall ? w - m * 2 : w * 0.5, gap: 1.42)
    }
}
let sizes: [String: (Double, Double)] = ["post": (1200, 675), "square": (1080, 1080), "story": (1080, 1920)]

if CommandLine.arguments.count > 3, let z = sizes[CommandLine.arguments[2]] {
    let a = CommandLine.arguments, art = Art(z.0, z.1)
    art.poster(a.last == "light" ? .day : .night, a[3], a.count > 4 && a[4] != "light" ? a[4] : "")
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"; let n = "made/\(a[2])-\(f.string(from: Date()))"
    save(art, n, svg: false); print("brand/\(n).png"); exit(0)
}

// Logos, on nothing
func logo(_ n: String, _ w: Double, _ h: Double, _ d: (Art) -> Void) { let a = Art(w, h); d(a); save(a, "logo/" + n, scale: 2) }
logo("mark", 512, 512) { $0.badge(0, 0, 512) }
logo("mark-on-dark", 560, 512) { $0.mark(24, 0, 512) }
logo("mark-one-color-black", 560, 512) { $0.stroke(Shape.curve(Shape.A, 10, 6, 540), Ink.black, 38) }
logo("mark-one-color-white", 560, 512) { $0.stroke(Shape.curve(Shape.A, 10, 6, 540), Ink.white, 38) }
logo("name-black", 940, 340) { $0.word(24, 40, 250, Ink.black) }
logo("name-white", 940, 340) { $0.word(24, 40, 250, Ink.white) }
logo("logo-for-light", 800, 256) { $0.lockup(0, 0, 256, .day) }
logo("logo-for-dark", 840, 256) { $0.lockup(14, 0, 256, .night) }

// App icons: the Mac grid is an 824 square inside 1024
func icon(_ n: String, _ back: Int, _ d: (Art) -> Void) {
    let a = Art(1024, 1024); a.rect(100, 100, 824, 824, 186, back); d(a); save(a, "icon/" + n)
    let f = Art(1024, 1024); f.rect(0, 0, 1024, 1024, 0, back); d(f); save(f, "icon/" + n + "-square", svg: false)
}
icon("alice-dark", Ink.dark) { $0.mark(262, 252, 500) }
icon("alice-orange", Ink.clay) { $0.stroke(Shape.curve(Shape.A, 232, 240, 560), Ink.white, 42) }
icon("alice-lavender", Ink.lavender) { $0.badge(240, 240, 544) }
icon("alice-paper", Ink.paper) { $0.badge(240, 240, 544) }
let fav = Art(64, 64); fav.badge(0, 0, 64); save(fav, "icon/favicon", scale: 1); save(fav, "icon/favicon-32", scale: 0.5, svg: false)
let av = Art(1024, 1024); av.ground(.night); av.mark(250, 240, 524); save(av, "icon/profile-picture", svg: false)

// Banners
func banner(_ n: String, _ w: Double, _ h: Double, _ t: Theme, _ box: (Double, Double, Double, Double)) { let a = Art(w, h); a.ground(t); a.hero(t, x0: box.0, x1: box.1, y0: box.2, y1: box.3); save(a, "banners/" + n) }
banner("readme-dark", 1600, 520, .night, (120, 1480, 60, 460)); banner("readme-light", 1600, 520, .day, (120, 1480, 60, 460))
banner("github-social", 1280, 640, .night, (96, 1184, 115, 525))
banner("x-header", 1500, 500, .night, (330, 1400, 80, 400))
banner("linkedin-header", 1584, 396, .night, (470, 1500, 48, 348))
banner("discord", 960, 540, .night, (64, 896, 118, 422))
banner("youtube", 2560, 1440, .night, (530, 2030, 512, 928))
banner("product-hunt", 1270, 760, .day, (90, 1180, 180, 580))

// Templates
for (n, z) in sizes { for (m, t) in [("dark", Theme.night), ("light", .day)] { let a = Art(z.0, z.1); a.poster(t, "Your headline goes here", "One short line about what\u{2019}s new."); save(a, "templates/\(n)-\(m)") } }
let ex = Art(1200, 675); ex.poster(.night, "Moves while you\u{2019}re still talking", "Say \u{201C}open YouTube and play a song.\u{201D} It\u{2019}s open before you finish."); save(ex, "templates/example", svg: false)
print("kit drawn")
