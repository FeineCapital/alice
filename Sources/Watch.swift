import AppKit
import ScreenCaptureKit

/// A live view of the main screen, only while a job needs it. The Mac does the watching, so it costs nothing: it says when
/// something changed and when it stopped, and Claude only ever gets the pictures she sends. The newest frame is kept in memory, never saved.
final class Watch: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let screen = Watch()
    struct Frame { let px: Data, w: Int, h: Int, row: Int }
    private let lock = NSLock(), q = DispatchQueue(label: "alice.watch", qos: .userInitiated)
    private var stream: SCStream?, bounds = CGRect.zero, running = false, starting = false, used = 0.0
    private var now: Frame?, sent: Frame?, changes: [Double] = [], stirred = 0.0, acted = 0.0, busy = false, warned = false, last: CGPoint?
    private(set) var frames = 0
    private static var clock: Double { ProcessInfo.processInfo.systemUptime }
    private func safe<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    /// How long nothing may change before it counts as finished, how long to wait for a first change, and the most any wait may take.
    static let still = 0.12, least = 0.2, patience = 0.45, most = 1.0

    // MARK: on and off

    /// True while the newest frame is what the screen shows.
    var on: Bool {
        #if TESTCLI
        if Pretend.screen != nil { return safe { running && now != nil } }
        #endif
        return safe { running && now != nil && bounds == CGDisplayBounds(CGMainDisplayID()) }
    }
    /// Starts watching and waits for the first frame, half a second at most. Nothing breaks without it: pictures are then taken one by one.
    func start(_ f: SCContentFilter, _ size: CGSize, _ area: CGRect) async {
        guard safe({ let go = !running && !starting; if go { starting = true }; return go }) else { return }
        let c = SCStreamConfiguration()
        c.width = Int(size.width); c.height = Int(size.height); c.showsCursor = false; c.pixelFormat = kCVPixelFormatType_32BGRA; c.colorSpaceName = CGColorSpace.sRGB
        c.minimumFrameInterval = CMTime(value: 1, timescale: 30); c.queueDepth = 3
        let s = SCStream(filter: f, configuration: c, delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
            safe { stream = s; now = nil; sent = nil; bounds = area; used = Self.clock; frames = 0 }
        } catch { safe { stream = nil; starting = false }; return }
        // On its own, so a system that never answers can't hold up the job
        Task.detached { [self] in
            do { try await s.startCapture() } catch { safe { if stream === s { stream = nil }; starting = false }; return }
            // The job may have ended while this was starting
            if !safe({ starting = false; if stream === s { running = true }; return stream === s }) { try? await s.stopCapture() }
        }
        let end = Self.clock + 0.5
        while !on, safe({ stream === s }), Self.clock < end, !Task.isCancelled { try? await Task.sleep(nanoseconds: 10_000_000) }
        // Never left on by accident
        Task.detached { [weak self] in
            while let w = self, w.safe({ w.stream === s }) { if Self.clock - w.safe({ w.used }) > 20 { w.stop() }; try? await Task.sleep(nanoseconds: 3_000_000_000) }
        }
    }
    func stop() {
        let s = safe { () -> SCStream? in let s = stream; stream = nil; running = false; now = nil; sent = nil; return s }
        if let s { Task.detached { try? await s.stopCapture() } }
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { safe { if stream === s { stream = nil; running = false; now = nil; sent = nil } } }
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        // Frames without news come without a picture
        guard type == .screen, safe({ stream === s }), let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              (a[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:)) == .complete, let p = CMSampleBufferGetImageBuffer(b) else { return }
        CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        guard let m = CVPixelBufferGetBaseAddress(p) else { return }
        take(Frame(px: Data(bytes: m, count: CVPixelBufferGetBytesPerRow(p) * CVPixelBufferGetHeight(p)), w: CVPixelBufferGetWidth(p), h: CVPixelBufferGetHeight(p), row: CVPixelBufferGetBytesPerRow(p)))
    }
    func take(_ f: Frame) {
        let old = safe { now }, big = old.map { Self.much($0, f) } ?? true
        safe { now = f; frames += 1; stirred = Self.clock; if big { changes = changes.suffix(11) + [Self.clock] } }
    }

    #if TESTCLI
    var pretending: Bool { safe { running } }
    func pretend() { safe { running = true; now = nil; sent = nil; used = Self.clock; frames = 0 } }
    #endif

    // MARK: what a job asks

    /// The newest picture, on its way to Claude.
    func picture() -> CGImage? {
        guard on, let f = safe({ () -> Frame? in sent = now; warned = false; last = nil; used = Self.clock; return now }), let d = CGDataProvider(data: f.px as CFData) else { return nil }
        return CGImage(width: f.w, height: f.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: f.row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: d, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    /// Claude no longer has the last picture.
    func forget() { safe { sent = nil } }
    /// Called right before a click or a key press, so what happens next counts as its doing.
    func mark() { safe { acted = Self.clock; used = acted; busy = changes.filter { $0 > acted - 0.5 }.count > 5 } }
    /// Waits until the screen has stopped changing after a step, or until it's clear nothing will. False without a live view.
    /// `between`: another step from the same look follows, so any sign of a reaction is enough and a fifth of a second is the limit without one.
    func settle(between: Bool = false) async -> Bool {
        guard on else { return false }
        let from = Self.clock, (start, playing) = safe { used = from; return (acted > 0 && from - acted < 30 ? acted : from, busy) }
        var emptied = 0.0
        while !Task.isCancelled, on {
            let t = Self.clock - from, (c, s) = safe { (changes.last ?? 0, stirred) }
            if between, c <= start, t >= 0.2 || s > start && t >= 0.05 && Self.clock - s >= 0.06 { break }
            if t > Self.most || playing && t >= Self.patience { break }     // a video never holds still, so don't wait for it
            if t >= Self.least, c > start ? Self.clock - c >= Self.still : t >= Self.patience, c != emptied {
                // Most of it gone means the rest is still loading
                guard emptied == 0, c > start, let (a, b) = safe({ sent.flatMap { s in now.map { (s, $0) } } }), Self.busyness(b) * 3 < Self.busyness(a) else { break }
                emptied = c
            }
            try? await Task.sleep(nanoseconds: 12_000_000)
        }
        return on
    }
    /// Waits for something to look different from the picture Claude has. False when nothing did in time.
    func news(within secs: Double) async throws -> Bool {
        let from = Self.clock
        if let (a, b) = safe({ sent.flatMap { s in now.map { (s, $0) } } }), Self.much(a, b) { return true }
        while on, Self.clock - from < secs {
            if safe({ used = Self.clock; return (changes.last ?? 0) > from }) { return true }
            try await Task.sleep(nanoseconds: 30_000_000)
        }
        return false
    }
    /// The screen is still exactly the picture Claude has, apart from something as small as a blinking cursor.
    var same: Bool {
        guard on, let (a, b) = safe({ sent.flatMap { s in now.map { (s, $0) } } }) else { return false }
        return Self.count(a, b, CGRect(x: 0, y: 0, width: a.w, height: a.h), upTo: 40) <= 40
    }
    /// What Claude saw at this spot has been replaced by something else since, on its own or by the step before.
    /// Said once per picture, so things that always move can still be clicked, and never about the spot that was just clicked.
    func moved(_ x: Int, _ y: Int) -> Bool {
        guard on, let (a, b) = safe({ warned ? nil : sent.flatMap { s in now.map { (s, $0) } } }) else { return false }
        defer { safe { last = CGPoint(x: x, y: y) } }
        if let l = safe({ last }), hypot(l.x - CGFloat(x), l.y - CGFloat(y)) < 40 { return false }
        let r = CGRect(x: x - 36, y: y - 14, width: 72, height: 28).intersection(CGRect(x: 0, y: 0, width: a.w, height: a.h)), all = Int(r.width * r.height)
        guard all > 0, Self.count(a, b, r, upTo: all) * 100 >= all * 35 else { return false }
        safe { warned = true }; return true
    }

    // MARK: comparing

    /// More than a thousandth of the screen is different. A spinner or a blinking cursor isn't.
    static func much(_ a: Frame, _ b: Frame) -> Bool {
        guard a.w == b.w, a.h == b.h, a.row == b.row else { return true }
        let most = (a.w / 4) * (a.h / 4) / 1000; var n = 0
        return a.px.withUnsafeBytes { p in b.px.withUnsafeBytes { q in
            for y in stride(from: 0, to: a.h, by: 4) {
                let o = y * a.row; if memcmp(p.baseAddress! + o, q.baseAddress! + o, a.w * 4) == 0 { continue }
                for x in stride(from: o, to: o + a.w * 4, by: 16) where off(p, q, x) { n += 1; if n > most { return true } }
            }
            return false
        } }
    }
    /// How much there is to see: spots that differ from the one beside them.
    static func busyness(_ a: Frame) -> Int {
        var n = 0
        a.px.withUnsafeBytes { p in for y in stride(from: 0, to: a.h, by: 6) { for x in stride(from: y * a.row, to: y * a.row + a.w * 4 - 8, by: 24) where abs(Int(p[x + 1]) - Int(p[x + 5])) > 16 { n += 1 } } }
        return n
    }
    /// How many pixels are clearly different inside one area.
    static func count(_ a: Frame, _ b: Frame, _ r: CGRect, upTo most: Int) -> Int {
        guard a.w == b.w, a.h == b.h, a.row == b.row else { return .max }
        var n = 0
        a.px.withUnsafeBytes { p in b.px.withUnsafeBytes { q in
            for y in Int(r.minY)..<Int(r.maxY) {
                let o = y * a.row + Int(r.minX) * 4, w = Int(r.width) * 4; if memcmp(p.baseAddress! + o, q.baseAddress! + o, w) == 0 { continue }
                for x in stride(from: o, to: o + w, by: 4) where off(p, q, x) { n += 1; if n > most { return } }
            }
        } }
        return n
    }
    @inline(__always) private static func off(_ p: UnsafeRawBufferPointer, _ q: UnsafeRawBufferPointer, _ i: Int) -> Bool {
        abs(Int(p[i]) - Int(q[i])) + abs(Int(p[i + 1]) - Int(q[i + 1])) + abs(Int(p[i + 2]) - Int(q[i + 2])) > 40
    }
}
