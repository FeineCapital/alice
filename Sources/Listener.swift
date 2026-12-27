import AVFoundation
import Accelerate
import Speech

/// On device streaming speech. In wake mode a cheap loudness gate runs and the recognizer only starts when there is sound.
final class Listener {
    enum Mode { case off, wake, talk, reply, hold }
    var onWake: (() -> Void)?          // main thread
    var onLive: ((Int, String, Int) -> Void)?  // main thread, the sentence so far; 1 after a short breath, 2 when it has settled
    var onText: ((Int, String) -> Void)?        // main thread, the finished sentence
    var onLevel: ((Float) -> Void)?             // main thread, 0 to 1, only during a conversation
    private var sentLevel: Float = 0
    var onTimeout: (() -> Void)?       // main thread, nothing was said
    var onError: ((String) -> Void)?   // main thread
    var onMic: ((Bool) -> Void)?       // main thread, the microphone really went on or off

    private let q = DispatchQueue(label: "listener", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var req: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var gen = 0
    private var mode = Mode.off
    private var tapped = false, echoOn = false, stage = 0, uid = 0
    private var pre: [AVAudioPCMBuffer] = []
    private var floorLevel: Float = 0.003
    private var began = Date(), lastChange = Date(), lastLoud = Date()
    private var committed = "", partial = "", fromWake = false
    private var obs: NSObjectProtocol?
    static let wake = try! NSRegularExpression(pattern: "\\b(alice's|alice|alyce|allis|alis|ellis)\\b[\\s,.!?]*", options: .caseInsensitive)

    /// What comes after her name. Nil when it wasn't said, empty when nothing followed yet.
    static func called(_ s: String) -> String? {
        guard let m = wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
        return String(s[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
    }

    init() {
        obs = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.q.async { guard let s = self, s.mode != .off, !s.engine.isRunning else { return }; s.stopEngine(); s.startEngine() }
        }
    }

    static func authorize() async -> String? {
        #if TESTCLI
        return nil      // tests never open the microphone
        #endif
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { return "I need Microphone access. Turn on Alice in System Settings, Privacy & Security, Microphone." }
        }
        if SFSpeechRecognizer.authorizationStatus() != .authorized {
            let s = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
            guard s == .authorized else { return "I need Speech Recognition access. Turn on Alice in System Settings, Privacy & Security, Speech Recognition." }
        }
        return nil
    }

    func set(_ m: Mode) {
        #if TESTCLI
        print("  ear", m); DispatchQueue.main.async { self.onMic?(m != .off) }; return
        #endif
        q.async { [self] in
            // Already listening: leave the sentence being spoken alone.
            if m == mode, m == .talk || m == .wake, engine.isRunning { return }
            endRecognition()
            mode = m; fromWake = false
            if m == .off { stopEngine(); return }
            guard rec?.supportsOnDeviceRecognition == true else {
                mode = .off; stopEngine()
                report("On device speech isn't ready. Turn on Dictation (English US) in System Settings, Keyboard, then try again."); return
            }
            if m == .wake || m == .off { echo(false) }
            if !engine.isRunning { startEngine() }
            if m != .wake { pre = []; uid += 1; beginRecognition() }
        }
    }

    /// Echo cancelling keeps the Mac's own sound out of the microphone. Switched only between sentences, since it restarts the mic.
    private func echo(_ on: Bool) {
        guard on != echoOn, !on || UserDefaults.standard.bool(forKey: "echo") else { return }
        stopEngine()
        do {
            try engine.inputNode.setVoiceProcessingEnabled(on)
            if on { engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min) }
            echoOn = on
        } catch { Log.action("echo cancelling unavailable") ; UserDefaults.standard.set(false, forKey: "echo") }
        startEngine()
    }

    private func mono(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard b.format.channelCount > 1, let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: b.format.sampleRate, channels: 1, interleaved: false),
              let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: b.frameLength), let from = b.floatChannelData, let to = o.floatChannelData else { return b }
        o.frameLength = b.frameLength
        memcpy(to[0], from[0], Int(b.frameLength) * MemoryLayout<Float>.size)
        return o
    }

    private func report(_ s: String) { DispatchQueue.main.async { self.onError?(s) } }

    private func startEngine() {
        let input = engine.inputNode
        let f = input.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { report("No microphone found."); return }
        if tapped { input.removeTap(onBus: 0) }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(f.sampleRate / 10), format: f) { [weak self] b, _ in
            self?.q.async { self?.handle(b) }
        }
        tapped = true
        engine.prepare()
        do { try engine.start(); DispatchQueue.main.async { self.onMic?(true) } } catch { report("The microphone wouldn't start.") }
    }

    private func stopEngine() {
        if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }
        engine.stop(); engine.reset(); pre = []
        DispatchQueue.main.async { self.onMic?(false) }
    }

    private func handle(_ raw: AVAudioPCMBuffer) {
        guard mode != .off, mode != .hold else { return }
        let b = mono(raw)
        guard let ch = b.floatChannelData?[0] else { return }
        var rms: Float = 0
        vDSP_rmsqv(ch, 1, &rms, vDSP_Length(b.frameLength))
        // The floor follows steady background sound such as music, so only something louder opens the gate.
        floorLevel += (rms - floorLevel) * (rms < floorLevel ? 0.2 : req == nil ? 0.02 : 0.005)
        let loud = rms > max(floorLevel * 2.2, 0.004)
        let now = Date()
        if loud { lastLoud = now }
        if mode == .talk || mode == .reply {
            let l = loud ? min(1, max(0.15, (rms - floorLevel) / 0.05)) : 0
            if l > 0 || sentLevel > 0 { sentLevel = l; DispatchQueue.main.async { self.onLevel?(l) } }
        }
        if req != nil { req?.append(b) } else {
            pre.append(b); if pre.count > 7 { pre.removeFirst() }
            if loud { uid += 1; beginRecognition() }
            return
        }
        let quiet = now.timeIntervalSince(lastLoud), still = now.timeIntervalSince(lastChange), age = now.timeIntervalSince(began)
        switch mode {
        case .wake:
            if (quiet > 1.2 && still > 1.2) || age > 50 { endRecognition() }
        case .talk:
            let t = utterance()
            if t.isEmpty {
                if (quiet > 2.5 && age > 2.5) || age > 20 { rested() }
            } else {
                let id = uid
                if still > 0.2, stage < 1 { stage = 1; DispatchQueue.main.async { self.onLive?(id, t, 1) } }
                if still > 0.55, quiet > 0.35, stage < 2 { stage = 2; DispatchQueue.main.async { self.onLive?(id, t, 2) } }
                let limit = Live.patience(t)
                if still > limit, quiet > 0.6 || still > limit + 0.8 {
                    rested()
                    DispatchQueue.main.async { self.onText?(id, t) }
                } else if age > 55 { rested(); DispatchQueue.main.async { self.onText?(id, t) } }
            }
        case .reply:
            let t = utterance(), id = uid
            if !t.isEmpty, case let p = Live.patience(t), case let limit = p == 1.6 ? 1.2 : p, still > limit, quiet > 0.6 || still > limit + 0.8 {
                mode = .hold; endRecognition()
                DispatchQueue.main.async { self.onText?(id, t) }
            } else if t.isEmpty, age > 60 {
                mode = .hold; endRecognition()
                DispatchQueue.main.async { self.onTimeout?() }
            }
        case .off, .hold: break
        }
    }

    /// Between sentences: the recognizer sleeps until there is sound again.
    private func rested() { endRecognition(); fromWake = false; echo(true) }

    private func utterance() -> String {
        var s = (committed + " " + partial).trimmingCharacters(in: .whitespaces)
        if fromWake, let m = Self.wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) { s = String(s[r.upperBound...]) }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
    }

    private func beginRecognition() {
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.requiresOnDeviceRecognition = true
        r.addsPunctuation = false
        r.contextualStrings = ["Alice", "Claude", "ChatGPT", "SoundCloud", "YouTube", "Gmail", "Discord", "iMessage", "Chrome", "tab", "send", "cancel", "my likes"] + Names.spoken + Names.servers.prefix(30)
        req = r; committed = ""; partial = ""; stage = 0
        began = Date(); lastChange = began; lastLoud = began
        gen += 1
        let g = gen
        for b in pre { r.append(b) }
        pre = []
        #if TESTCLI
        return
        #endif
        task = rec?.recognitionTask(with: r) { [weak self] res, err in
            guard let s = self else { return }
            let text = res?.bestTranscription.formattedString
            let segmentDone = res?.speechRecognitionMetadata != nil || res?.isFinal == true
            s.q.async { s.result(g, text, segmentDone, err) }
        }
    }

    private func result(_ g: Int, _ text: String?, _ done: Bool, _ err: Error?) {
        guard g == gen, req != nil else { return }
        let changed = text != nil && text != partial
        if let text, changed { partial = text; lastChange = Date(); stage = 0 }
        if done { committed = (committed + " " + partial).trimmingCharacters(in: .whitespaces); partial = "" }
        if mode == .wake {
            let s = committed + " " + partial
            if Self.wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil {
                mode = .talk; fromWake = true; began = Date()
                DispatchQueue.main.async { self.onWake?() }
            }
        }
        if mode == .talk, changed { let t = utterance(), id = uid; if !t.isEmpty { DispatchQueue.main.async { self.onLive?(id, t, 0) } } }
        if err != nil || (done && text == nil) {   // "no speech" and similar: keep listening with a fresh request
            let keep = committed, start = began, m = mode
            endRecognition()
            if m == .reply || (m == .talk && !keep.isEmpty) { beginRecognition(); committed = keep; began = start }
        }
    }

    #if TESTCLI
    /// Plays a sentence at real speed without a microphone. A number is a silence in seconds, "~2" is a voice without words for two seconds.
    func rehearse(_ script: String, reply: Bool) async {
        let f = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        func sound(_ secs: Double, _ level: Float, then: String? = nil) async {
            for n in 0..<max(1, Int((secs * 10).rounded())) {
                let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1600)!; b.frameLength = 1600
                for i in 0..<1600 { b.floatChannelData![0][i] = i % 2 == 0 ? level : -level }
                q.sync { handle(b) }
                if n == 1, let then { q.sync { result(gen, then, false, nil) } }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        q.sync { mode = reply ? .reply : .talk; uid += 1; beginRecognition() }
        var t: [String] = []
        for w in script.components(separatedBy: " ") {
            if let s = Double(w) { await sound(s, 0.0005) } else if w.hasPrefix("~"), let s = Double(w.dropFirst()) { await sound(s, 0.05) }
            else { t.append(w); await sound(0.3, 0.05, then: t.joined(separator: " ")) }
        }
        await sound(4, 0.0005)
    }
    #endif

    private func endRecognition() {
        gen += 1
        req?.endAudio(); task?.cancel()
        req = nil; task = nil; partial = ""; committed = ""
    }
}
