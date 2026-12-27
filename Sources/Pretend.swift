#if TESTCLI
import AppKit

/// The stand-in screen from tests/screen.py, so eyes and hands can be tested without touching the real one.
final class Pretend {
    static let screen = ProcessInfo.processInfo.environment["SCREEN"].map { Pretend(URL(string: $0)!) }
    let size = CGSize(width: 1728, height: 1117), url: URL
    private init(_ u: URL) { url = u }
    private func get(_ p: String, _ body: [String: Any]? = nil) -> Data {
        var r = URLRequest(url: URL(string: p, relativeTo: url)!); if let body { r.httpMethod = "POST"; r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        let w = DispatchSemaphore(value: 0); var d = Data()
        URLSession.shared.dataTask(with: r) { x, _, _ in d = x ?? d; w.signal() }.resume(); w.wait(); return d
    }
    func act(_ a: [String: Any]) { _ = get("/do", a) }
    func label(_ p: CGPoint) -> String { (try? JSONSerialization.jsonObject(with: get("/label?\(p.x),\(p.y)"), options: .fragmentsAllowed)) as? String ?? "" }
    var typing: Bool { String(data: get("/typing"), encoding: .utf8) == "true" }
    /// Feeds the live view, the way the real screen does.
    func watched(_ size: CGSize) async {
        Watch.screen.pretend()
        Task.detached { [self] in
            while Watch.screen.pretending {
                if let i = try? picture(nil, size) {
                    let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                    c.draw(i, in: CGRect(origin: .zero, size: size)); if Watch.screen.pretending { Watch.screen.take(.init(px: Data(bytes: c.data!, count: i.width * 4 * i.height), w: i.width, h: i.height, row: i.width * 4)) }
                }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        for _ in 0..<200 where !Watch.screen.on { try? await Task.sleep(nanoseconds: 10_000_000) }
    }
    /// Scaled the way the real capture does it. `part` counts in points.
    func picture(_ part: CGRect?, _ whole: CGSize) throws -> CGImage {
        guard let i = NSBitmapImageRep(data: get("/shot"))?.cgImage else { throw Failure("No pretend screen.") }
        let from = part.map { $0.applying(.init(scaleX: 2, y: 2)) }, out = part.map { AX.detail($0.size, 2) } ?? whole
        let c = CGContext(data: nil, width: Int(out.width), height: Int(out.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.interpolationQuality = .high; c.draw(from.map { i.cropping(to: $0)! } ?? i, in: CGRect(origin: .zero, size: out)); return c.makeImage()!
    }
}
#endif
