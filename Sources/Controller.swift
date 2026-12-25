import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor
final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    enum State { case idle, listening, typing, working, paused, waiting }
    enum Decision { case approved, cancelled, edit(String) }

    let pill = Pill(), bubble = Bubble(), hot = Hotkeys(), ear = Listener(), brain = Brain()
    lazy var tools = Tools(self)
    private let fixer = Fixer()
    private var notch: Notch?
    private lazy var welcome = Welcome(self)
    private(set) lazy var report = Report(self)
    private(set) lazy var updater = Updater(self)
    let memory = MemoryWindow()
    private(set) lazy var dash = Dashboard(self)
    var talking: Bool { session }
    private(set) var state = State.idle
    private var task: Task<Void, Never>?
    private var paused = false, session = false, replaces = false
    private var jobs: [Job] = [], current: Job?
    private var live = Live(site: nil), utterance = -1, shown = Date()
    private var site: String? { get { Date().timeIntervalSince(siteSet) < 180 ? siteName : nil } set { siteName = newValue; siteSet = Date() } }
    private var siteName: String?, siteSet = Date.distantPast
    private var escMonitor: Any?
    private var reply: CheckedContinuation<String?, Never>?
    private var isConfirm = false
    private var lastEsc = Date.distantPast
    private var watchStart = Date(), watchMouse = NSPoint.zero
    private var item: NSStatusItem?
    private var apps: NSKeyValueObservation?, closing: Set<pid_t> = []
    private var wakeOK = false
    private var pauseDrop: DispatchWorkItem?
    private let defaults = UserDefaults.standard

    var wakeOn: Bool { get { defaults.object(forKey: "wake") as? Bool ?? true } set { defaults.set(newValue, forKey: "wake") } }

    /// Fully off: no wake word, no microphone, also after a restart. Only the hotkey or the menu brings it back.
    private(set) var micOff: Bool {
        get { defaults.bool(forKey: "micOff") }
        set { defaults.set(newValue, forKey: "micOff"); showIcon() }
    }
    private func showIcon() { item?.button?.image = Style.menuIcon(off: micOff) }
    /// The only way the microphone is ever switched on.
    private func mic(_ m: Listener.Mode) { ear.set(micOff ? .off : m) }

    /// Hands-free: what the user tells her to do happens without a second question. Off until they turn it on in settings; Alice has no way to change it.
    var autoSend: Bool { get { defaults.bool(forKey: "handsFree") } set { defaults.set(newValue, forKey: "handsFree"); Log.action("hands-free: \(newValue ? "on" : "off")") } }
    /// Set while something that can't be taken back is on show. A plain "no" is enough then.
    private var warning = false
    func headsUp(_ s: String, detail: String, secs: Double) async throws {
        warning = true; defer { warning = false }
        bubble.show("\(s)\n\(detail)", autoHide: secs + 1.5)
        try await Task.sleep(nanoseconds: UInt64(secs * 1e9)); try Task.checkCancellation()
    }
    /// The user's own last few sentences.
    private(set) var said: [String] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        // Opened by hand: show the settings. Started at login: stay quiet.
        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == AEEventID(kAEOpenApplication) && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        setup()
        if firstRun || CommandLine.arguments.contains("--tour") { welcome.show() } else if !atLogin { dash.show() }
    }
    /// Two copies would both hear every word and answer at once. The newer one stays; when they match, the one opened last.
    private func onlyOne() {
        apps = NSWorkspace.shared.observe(\.runningApplications, options: [.initial, .new]) { [weak self] _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.closeOthers() } } }
    }
    /// A copy being tried out has a file named .alice-beside next to it, and is left alone.
    private static func beside(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.deletingLastPathComponent().appendingPathComponent(".alice-beside").path) }
    private func closeOthers() {
        let me = NSRunningApplication.current, mine = Updater.current
        for a in NSWorkspace.shared.runningApplications where a.processIdentifier != me.processIdentifier && !a.isTerminated && !closing.contains(a.processIdentifier) {
            guard let u = a.bundleURL, a.executableURL?.lastPathComponent == "Alice", FileManager.default.fileExists(atPath: u.appendingPathComponent("Contents/Resources/page/pagesites.js").path), !Self.beside(u) else { continue }
            let its = Bundle(url: u)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            let later = (a.launchDate ?? .distantPast) > (me.launchDate ?? .distantPast)
            if Updater.newer(its, than: mine) || its == mine && later { Log.action("another Alice opened, so this one quit"); NSApp.terminate(nil); return }
            closing.insert(a.processIdentifier); Log.action("closed another Alice, version \(its)"); a.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if !a.isTerminated { a.forceTerminate() } }
            if u != Bundle.main.bundleURL { bubble.fail("Two Alices were open.\nI closed the other one.") }
        }
    }
    /// Clicking the app again, in Finder, Launchpad or Spotlight.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { if firstRun { welcome.show() } else { dash.show() }; return false }
    /// Until the welcome steps are finished.
    private var firstRun: Bool { defaults.object(forKey: "welcomed") as? Bool == false }
    func tour() { welcome.show() }
    func welcomed() {
        let first = firstRun
        defaults.set(true, forKey: "welcomed")
        guard first else { return }     // only looking at the tour again
        wakeOK = true; idleEar()
        pill.say("Say \u{201C}Alice\u{201D}")
    }
    @objc private func openDash() { dash.show() }
    func summonMic(on: Bool) {
        if !on { turnOff(); return }
        guard micOff else { return }
        Log.action("microphone on"); micOff = false
        Task { wakeOK = await Listener.authorize() == nil; rest() }
    }

    func setup() {
        #if TESTCLI
        micOff = false
        #endif
        buildMenu()
        setHotkey()
        pill.onSubmit = { [weak self] in self?.heard($0) }
        pill.onClick = { [weak self] in self?.dash.show() }
        // Claude's words show while they are being written, unless something is waiting for a yes
        brain.onWords = { [weak self] t, note in guard let s = self, s.task != nil, s.reply == nil else { return }; s.bubble.type(t, more: !note, soft: note) }
        brain.onSearch = { [weak self] in self?.pill.now("Searching") }
        brain.onStep = { [weak self] in guard let s = self, s.reply == nil else { return }; s.bubble.soften() }
        pill.onEsc = { [weak self] in self?.esc() }
        ear.onLive = { [weak self] in self?.spoken($0, $1, stable: $2 > 0, settled: $2 > 1) }
        ear.onText = { [weak self] in self?.spokenEnd($0, $1) }
        ear.onLevel = { [weak self] in self?.pill.hear(CGFloat($0)) }
        ear.onWake = { [weak self] in self?.woke() }
        ear.onTimeout = { [weak self] in self?.timedOut() }
        ear.onError = { [weak self] in self?.session = false; self?.bubble.fail($0); self?.rest() }
        #if !TESTCLI
        notch = Notch { [weak self] in self?.dash.show() }
        if defaults.object(forKey: "welcomed") == nil { defaults.set(defaults.object(forKey: "loginSet") != nil, forKey: "welcomed") }
        if !firstRun { _ = AX.trusted(prompt: true) }   // asks once, not in the middle of a command
        if Bugs.newCrash() { bubble.show("I crashed earlier and saved a report." + (Fixer.canFix ? " Say \"Alice, fix the bug\" and I'll try to fix it." : ""), autoHide: 12) }
        if defaults.string(forKey: "appName") != "Alice" {   // renamed: point the login item at the new app
            defaults.set("Alice", forKey: "appName")
            if defaults.object(forKey: "loginSet") != nil, SMAppService.mainApp.status != .notRegistered { try? SMAppService.mainApp.unregister(); try? SMAppService.mainApp.register() }
        }
        defaults.set(true, forKey: "loginSet")
        updater.start()
        // The old switch only covered chats. The new one does more, so nobody gets it without choosing it.
        if defaults.bool(forKey: "autoSend"), defaults.object(forKey: "handsFree") == nil { defaults.removeObject(forKey: "autoSend"); bubble.show("I'm asking before I send again.\nHands-free in settings now does more.", autoHide: 12) }
        #if !TESTCLI
        if !Self.beside(Bundle.main.bundleURL) { onlyOne() }
        #endif
        if !firstRun { Task {
            if wakeOn { wakeOK = await Listener.authorize() == nil; idleEar() }
            let k = Keychain.read()
            Log.debug("key ready: \(k != nil)")
            if k == nil, Keychain.ask() != nil { brain.forgetKey() }
        } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.notch?.place(); if self.state == .idle { self.pill.hide() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if self.session { self.endSession() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if self.state == .idle { self.idleEar() } }
        }
        #endif
    }

    // MARK: state

    private func go(_ s: State) {
        state = s
        switch s {
        case .idle: pill.hide(); hot.clear(.type); watchEsc(false); idleEar(); return
        case .listening: pill.show(.listening); mic(.talk)
        case .typing: ear.set(.off); pill.show(.typing)
        case .working: pill.show(.working); sessionEar()
        case .paused: pill.show(.paused); sessionEar()
        case .waiting: pill.show(.listening)
        }
        if s == .typing { hot.clear(.type) } else { hot.set(.type, key: kVK_ANSI_D, mods: cmdKey) { [weak self] in self?.typeMode() } }
        watchEsc(true)
    }

    /// Escape keeps working in other apps while a conversation is open. Without Accessibility it is only taken over during a task.
    private func watchEsc(_ on: Bool) {
        let trusted = AX.trusted(prompt: false)
        if on, trusted {
            hot.clear(.esc)
            if escMonitor == nil { escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == UInt16(kVK_Escape), !e.isARepeat { MainActor.assumeIsolated { self?.esc() } } } }
        } else {
            if let m = escMonitor { NSEvent.removeMonitor(m); escMonitor = nil }
            if on, task != nil || state == .waiting { hot.set(.esc, key: kVK_Escape, mods: 0) { [weak self] in self?.esc() } } else { hot.clear(.esc) }
        }
    }

    private func idleEar() { mic(wakeOn && wakeOK ? .wake : .off) }
    private func sessionEar() { if session { mic(.talk) } else { idleEar() } }

    /// Whatever should be showing now that nothing else is happening.
    private func rest() { go(task != nil ? (paused ? .paused : .working) : session ? .listening : .idle) }

    @objc func summon() {
        if !micOff, session || state == .typing || state == .working || state == .waiting { turnOff() } else { listen() }
    }

    /// Microphone completely off. A task from the same sentence may still finish.
    func turnOff(keepTask: Bool = false) {
        Log.action("microphone off")
        micOff = true; session = false; site = nil
        if !keepTask { cancelTask() }
        rest()
        pill.say("Mic off", off: true)
    }

    @objc private func listen() {
        bubble.hide()
        if micOff { Log.action("microphone on"); micOff = false }
        session = true
        pill.show(.listening)
        brain.warmUp()
        Task {
            if let e = await Listener.authorize() { session = false; bubble.fail(e); rest(); return }
            wakeOK = true
            if session { rest() }
        }
    }

    func woke() {
        guard state != .waiting, !micOff else { return }
        session = true
        bubble.hide()
        brain.warmUp()
        rest()      // the recognizer is already running, so the same sentence keeps flowing
    }

    @objc func typeMode() {
        go(.typing)
        brain.warmUp()
    }

    private func esc() {
        if Date().timeIntervalSince(lastEsc) < 1 || (state == .typing && task == nil && !session) { lastEsc = .distantPast; stop() } else { lastEsc = Date() }
    }

    /// Stops the task and the conversation.
    func stop() {
        Log.action("stopped by user")
        session = false; site = nil
        cancelTask()
        go(.idle)
        pill.say("Stopped")
    }

    /// Ends the conversation but lets a running task finish.
    func endSession() {
        session = false; site = nil
        Log.action("conversation ended")
        if state == .listening { go(.idle) } else if state != .waiting { sessionEar() }
    }

    private func cancelTask() {
        task?.cancel(); task = nil; jobs = []; current = nil; paused = false
        bubble.hide()
        if let r = reply { reply = nil; r.resume(returning: nil) }
    }

    private func timedOut() { if reply != nil { answer(nil) } else { rest() } }

    // MARK: input

    /// Typed text, or a spoken answer to a question.
    func heard(_ text: String) {
        if reply != nil { answer(text); return }
        live = Live(site: site); utterance = -1
        finished(text)
    }

    func spoken(_ id: Int, _ text: String, stable: Bool, settled: Bool = false) {
        guard reply == nil, session else { return }
        if id != utterance { utterance = id; live = Live(site: site); replaces = task != nil }
        let calls = live.feed(text, stable: stable, settled: settled)
        if stable, !settled, calls.isEmpty, let g = live.guess(text) { tools.headStart(g) }
        if calls.isEmpty { return }
        Log.debug("live \"\(text)\"")
        run(calls, sentence: text)
    }

    func spokenEnd(_ id: Int, _ text: String) {
        Log.debug("heard \"\(Memory.clean(text))\"")
        if reply != nil, Live.offs.contains(Live.key(text).replacingOccurrences(of: "^(?:hey )?alice ", with: "", options: .regularExpression)) { turnOff(); return }
        if reply != nil {
            // Words from before the bubble was readable don't count as approval.
            if isConfirm, Date().timeIntervalSince(shown) < 1.6 { mic(.reply); return }
            answer(text); return
        }
        guard session else { return }
        if id != utterance { utterance = id; live = Live(site: site); replaces = task != nil }
        finished(text)
    }

    /// The sentence is over: deal with whatever part of it hasn't run yet.
    private func finished(_ text: String) {
        said = (said + [text]).suffix(6)
        let whole = Live.key(text), nothingYet = live.done.isEmpty
        if nothingYet, Live.stops.contains(whole) || warning && ["no", "nope", "don't", "dont", "wait", "cancel", "keep it", "never mind", "nevermind", "no don't", "no stop", "no wait"].contains(whole) { if task != nil { Log.action("task stopped by user"); cancelTask(); rest(); pill.say("Stopped") } else { stop() }; return }
        if nothingYet, handing, Live.goOn.contains(whole) || Live.didIt.contains(whole) { handed = true; return }
        if nothingYet, task != nil, paused, Live.goOn.contains(whole) { paused = false; watch(); go(.working); return }
        if nothingYet, Live.updates.contains(whole) { updater.install(); if task == nil { rest() }; return }
        if nothingYet, Live.settings.contains(whole) { dash.show(); if task == nil { rest() }; return }
        if nothingYet, Live.offs.contains(whole) { turnOff(); return }
        if nothingYet, Live.goodbyes.contains(whole) { endSession(); return }
        if nothingYet, Live.isFix(whole, recent: Date().timeIntervalSince(Bugs.lastAt) < 900) { fixBugs(); return }
        if nothingYet, Live.isReport(whole) {
            Bugs.save("Reported by the user", sentence: text)
            if whole.hasPrefix("report") {     // "report a bug, it opened two tabs" fills in the rest
                let rest = text.replacingOccurrences(of: "^.*?\\bbug\\b[\\s,.:]*", with: "", options: [.regularExpression, .caseInsensitive])
                report.show(rest.prefix(1).uppercased() + rest.dropFirst()); if task == nil { self.rest() }; return
            }
            pill.say("Bug saved")
            if task == nil { rest() }
            return
        }
        if utterance == -1 { replaces = task != nil }
        run(live.feed(text, final: true), sentence: text)
        let left = live.rest, key = Live.key(left)
        if left.isEmpty || Live.chatter.contains(key) { if task == nil { rest() }; return }
        if Live.settings.contains(key) { dash.show(); if task == nil { rest() }; return }
        if Live.offs.contains(key) { turnOff(keepTask: !live.done.isEmpty); return }
        if Live.goodbyes.contains(key) { endSession(); return }
        var note = ""
        if !live.done.isEmpty { note += "\n(The whole sentence was: \"\(text)\". Already done: \(live.done.joined(separator: "; ")). Do only the rest.)" }
        submit(Job(text: left, fast: nil, note: note), sentence: text)
    }

    private func run(_ calls: [Fast.Call], sentence: String) {
        said = (said + [sentence]).suffix(6)
        site = live.site
        for c in calls {
            // Volume, timers and playback don't disturb a task that is already running.
            if task != nil, current?.fast == nil, ["volume", "timer", "note", "mac_info"].contains(c.tool) || c.input["site"] as? String == "media" {
                Task { do { let r = try await tools.run(c.tool, c.input); if Answers.tools.contains(c.tool), let t = r as? String { bubble.fail(t) } } catch { bubble.fail(error.localizedDescription) } }
            } else { submit(Job(text: sentence, fast: c, note: ""), sentence: sentence) }
        }
    }

    private struct Job { var text: String; let fast: Fast.Call?; var note: String }

    /// Parts of one sentence run in order. A new sentence replaces the running task, unless it starts with "and" or "also".
    private func submit(_ job: Job, sentence: String) {
        var job = job, old: Task<Void, Never>?
        let first = Live.key(sentence).components(separatedBy: " ").first ?? ""
        if replaces, let t = task, !["and", "also", "then"].contains(first) {
            let busy = current?.fast == nil     // instant commands always finish, only Claude's work is replaced
            let open = ((busy ? [current].compactMap { $0 } : []) + jobs).filter { $0.fast == nil }.map(\.text)
            if !open.isEmpty { job.note += "\n(This came in while you were still working on: \"\(open.joined(separator: "; "))\". If it corrects or replaces that, drop the old one. If it adds to it, do both. If it is just background sound, carry on with the old one.)" }
            jobs.removeAll { $0.fast == nil }
            if busy { t.cancel(); old = t; task = nil }
        }
        replaces = false
        paused = false
        bubble.hide()
        jobs.append(job)
        if task == nil { launch(after: old) }
        watch()
        if state != .typing || !session { go(.working) }
    }

    private func launch(after old: Task<Void, Never>?) {
        var me: Task<Void, Never>!
        me = Task {
            await old?.value
            let watcher = Task { await self.watchInput() }
            defer { watcher.cancel() }
            while !Task.isCancelled, !jobs.isEmpty {
                let j = jobs.removeFirst()
                current = j
                pill.now(j.fast.map { Status.word($0.tool, $0.input) } ?? Status.guess(j.text), start: true)
                let problem = await perform(j)
                if Task.isCancelled { return }
                if let problem { bubble.fail(problem) } else { bubble.settle() }
            }
            guard task == me else { return }     // already replaced or stopped
            task = nil; current = nil; paused = false
            if state == .working || state == .paused || state == .waiting { rest() }
            #if TESTCLI
            TestCLI.done?()
            #endif
        }
        task = me
    }

    /// Returns something to show the user, or nil when all went well.
    private func perform(_ j: Job) async -> String? {
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
        var prompt = j.text + j.note
        do {
            if let f = j.fast {
                try await checkpoint()
                do {
                    let r = try await tools.run(f.tool, f.input)
                    guard Answers.tools.contains(f.tool), let t = r as? String, !t.contains("Stop here") else { return nil }
                    Log.debug("answer: \(t)")
                    return t
                }
                catch is CancellationError { throw CancellationError() }
                catch {
                    try Task.checkCancellation()
                    // What memory refused, such as a password, goes no further than this Mac.
                    // It isn't a bug either, and a bug report would keep the words.
                    if ["remember", "forget", "memory"].contains(f.tool) { return error.localizedDescription }
                    // Missing permissions and setup need the user, so there is no point asking Claude.
                    if error.localizedDescription.contains("access") || error.localizedDescription == Pages.off.msg { throw error }
                    prompt = "Do only this step: \(f.tool) \(f.input). It just failed: \(error.localizedDescription)\n(It came from the sentence: \"\(j.text)\". The other parts are handled separately.)"
                }
            }
            var sees: [[String: Any]] = []
            if j.fast == nil, Eyes.wanted(j.text) != nil {
                guard AX.canSee else { Log.action("can't see: screen recording is off"); AX.askToSee(); return Eyes.off }
                sees = try await tools.glance(for: j.text) ?? []
            }
            let df = DateFormatter(); df.dateFormat = "EEE MMM d yyyy h:mm a"
            let t = try await brain.run(prompt, context: "\(df.string(from: Date())), front app: \(front)\(Answers.home.map { ", user's city: \($0.label)" } ?? "")\(site.map { ", current site: \($0)" } ?? ""), screen access: \(AX.canSee ? "on" : "off"), hands-free: \(autoSend ? "on" : "off")", sees: sees, tools: tools, checkpoint: checkpoint)
            if let t { Log.debug("answer: \(t)") }
            if j.fast == nil, brain.did.count == 1, let d = brain.did.first { Memory.learn(j.text, d.tool, d.input) }
            return t
        } catch is CancellationError { return nil } catch {
            Log.action("error: \(error.localizedDescription)")
            return caught(error.localizedDescription, j.text)
        }
    }

    // MARK: bugs

    /// Saves a report for every failure and offers a fix when code could be the cause.
    func caught(_ problem: String, _ sentence: String) -> String {
        Bugs.save(problem, sentence: sentence)
        return Bugs.isSetup(problem) || !Fixer.canFix ? problem : problem + " Say \u{201C}fix it\u{201D}."
    }
    var sentence: String { current?.text ?? "" }

    @objc func fixBugs() {
        if task == nil { rest() }
        guard Fixer.canFix else { pill.say("Bug saved"); return }
        if fixer.busy { pill.say("Still fixing"); return }
        Task {
            if fixer.ready == nil {
                pill.say("Fixing it")
                if let no = await fixer.work(brain) { bubble.fail(no); return }
            }
            // Don't talk over a running task or another question
            while task != nil || reply != nil || state == .typing { try? await Task.sleep(nanoseconds: 500_000_000) }
            guard let f = fixer.ready else { return }
            guard case .approved = await confirm("Fix ready and tested:\n\(f.summary)\n\nInstall it? I'll restart.", ok: "Install") else {
                pill.say("Not installed"); return
            }
            do { try fixer.install() } catch { bubble.fail(error.localizedDescription) }
        }
    }

    // MARK: pause when the user takes over

    /// Asks the user to do one step themselves, in a few words under the notch, and waits until it is done.
    /// Moving the mouse doesn't pause the task here, since that is the whole point.
    private var handing = false, handed = false
    func handOver(_ words: String, until done: @escaping () async -> Bool) async -> Bool {
        Log.action("waiting for the user: \(words)")
        handing = true; handed = false; pill.hold(words)
        defer { handing = false; pill.hold(nil); watch() }
        let end = Date().addingTimeInterval(180)
        while Date() < end, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if handed { return true }
            if await done() { return !Task.isCancelled }
        }
        return false
    }

    /// Alice is moving the mouse herself, so that shouldn't count as the user taking over.
    func moving(_ secs: Double) { watchStart = Date().addingTimeInterval(secs); watchMouse = NSEvent.mouseLocation }
    private func watch() { watchStart = Date().addingTimeInterval(0.6); watchMouse = NSEvent.mouseLocation }

    private func checkpoint() async throws {
        try Task.checkCancellation()
        while paused { try await Task.sleep(nanoseconds: 100_000_000) }
    }

    /// Only runs during a task. Hardware event timers don't see the events Alice itself sends.
    private func watchInput() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard state == .working, !paused, !handing, !Task.isCancelled else { continue }
            let since = Date().timeIntervalSince(watchStart)
            let m = NSEvent.mouseLocation
            if since < 0 { watchMouse = m; continue }
            let typed = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < since
            let moved = hypot(m.x - watchMouse.x, m.y - watchMouse.y) > 25 && CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 1
            if typed || moved {
                paused = true
                Log.action("paused, user took over")
                go(.paused)
                pauseDrop?.cancel()
                let w = DispatchWorkItem { [weak self] in if self?.state == .paused { self?.cancelTask(); self?.rest() } }
                pauseDrop = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: w)
            }
        }
    }

    // MARK: questions

    private func wait() async -> String? {
        if Task.isCancelled { return nil }
        go(.waiting)
        Task { if await Listener.authorize() == nil, reply != nil, state == .waiting { mic(.reply) } }
        return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in reply = c }
    }

    private func answer(_ s: String?) {
        guard let r = reply else { return }
        if isConfirm, let s, s.isEmpty { return }
        if !isConfirm, let s { said = (said + [s]).suffix(6) }
        reply = nil
        bubble.hide()
        if task != nil { go(.working); watch() } else { rest() }
        r.resume(returning: s)
    }

    func ask(_ q: String) async -> String? {
        isConfirm = false
        bubble.show(q)
        if micOff, !Task.isCancelled {   // no microphone, so the answer is typed
            go(.typing)
            return await withCheckedContinuation { (c: CheckedContinuation<String?, Never>) in reply = c }
        }
        return await wait()
    }

    /// A long job checks in now and then, with what it has cost.
    func keepGoing(spent: Double) async -> Bool {
        switch await confirm(String(format: "This job has used about $%.2f so far.\n\nKeep going?", spent), ok: "Keep going") {
        case .approved: return true
        case .cancelled: return false
        case .edit(let s): return s.lowercased().range(of: "^(yes|yeah|yep|sure|ok|okay|keep|go|continue|do it)\\b", options: .regularExpression) != nil
        }
    }

    func confirm(_ text: String, ok: String) async -> Decision {
        isConfirm = true; shown = Date()
        bubble.show(text, ok: ok, onOK: { [weak self] in self?.answer("send") }, onCancel: { [weak self] in self?.answer("cancel") })
        #if TESTCLI
        if let a = TestCLI.autoAnswer { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.answer(a) } }
        #endif
        guard let r = await wait() else { return .cancelled }
        let t = r.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .,!"))
        if ok == "Install" { return ["install", "install it", "yes", "yes install it", "go ahead", "send"].contains(t) ? .approved : .cancelled }
        // Whatever the button says can be said out loud, and so can a plain yes
        let v = ok.lowercased(), grave = v.range(of: Safety.grave, options: .regularExpression) != nil
        let word = NSRegularExpression.escapedPattern(for: v.components(separatedBy: " ")[0]), all = NSRegularExpression.escapedPattern(for: v)
        if t.range(of: "^((yes|yeah|yep|ok|okay|please|just|now)[ ,]+)*(\(all)|\(word))( it| that| this| them| now| please| all)*$", options: .regularExpression) != nil || ["yes", "yes please", "yes do it"].contains(t) { return .approved }
        if !grave, ["yeah", "yep", "yup", "sure", "ok", "okay", "do it", "go ahead", "go for it", "please do", "sounds good"].contains(t) { return .approved }
        if ["nope", "no thanks", "no don't", "don't", "dont", "don't do it", "keep it", "leave it", "wait"].contains(t) { return .cancelled }
        if ["cancel", "no", "stop", "don't send", "dont send", "do not send", "don't send it", "never mind", "nevermind"].contains(t) { return .cancelled }
        return .edit(r)
    }

    // MARK: menu

    var hotkeyName: String { defaults.object(forKey: "hotKey") == nil ? "Control+J" : defaults.string(forKey: "hotLabel") ?? "your hotkey" }

    private func setHotkey() {
        let k = defaults.object(forKey: "hotKey") as? Int ?? kVK_ANSI_J, m = defaults.object(forKey: "hotMods") as? Int ?? controlKey
        if !hot.set(.summon, key: k, mods: m, { [weak self] in self?.summon() }) { bubble.fail("Hotkey already taken") }
    }

    private func buildMenu() {
        // Edit menu so paste works in the key window
        let main = NSMenu(), e = NSMenuItem(); let em = NSMenu(title: "Edit")
        for (t, s, k) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] { em.addItem(withTitle: t, action: s, keyEquivalent: k) }
        em.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        e.submenu = em; main.addItem(e); NSApp.mainMenu = main
        #if !TESTCLI
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(); menu.delegate = self; i.menu = menu
        item = i; showIcon()
        #endif
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ s: Selector, on: Bool? = nil, rep: Any? = nil, to: NSMenu? = nil) { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; i.representedObject = rep; if let on { i.state = on ? .on : .off }; (to ?? m).addItem(i) }
        add(micOff ? "Turn on (\(hotkeyName))" : session ? "Turn off" : "Listen (\(hotkeyName))", #selector(summon)); add("Type", #selector(typeMode)); add("Settings...", #selector(openDash))
        m.addItem(.separator())
        add("Wake word \"Alice\"", #selector(toggleWake), on: wakeOn)
        add("Change hotkey...", #selector(changeHotkey))
        let mm = NSMenu(), mi = NSMenuItem(title: "Claude model", action: nil, keyEquivalent: "")
        for (t, id) in Brain.models { add(t, #selector(pickModel(_:)), on: Brain.model == id, rep: id, to: mm) }
        mi.submenu = mm; m.addItem(mi)
        add("Claude API key...", #selector(newKey))
        add(tools.pages.on ? "Chrome control: on" : "Turn on Chrome control...", #selector(chromeControl), on: tools.pages.on)
        let pm = NSMenu(), pi = NSMenuItem(title: "Permissions", action: nil, keyEquivalent: "")
        for (t, p) in [("Microphone", "Microphone"), ("Speech Recognition", "SpeechRecognition"), ("Accessibility", "Accessibility"), ("Screen Recording", "ScreenCapture"), ("Full Disk Access", "AllFiles"), ("Automation", "Automation"), ("Contacts", "Contacts")] { add(t, #selector(openPrivacy(_:)), rep: p, to: pm) }
        pi.submenu = pm; m.addItem(pi)
        add("Start at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        if Fixer.canFix, fixer.ready != nil || !Bugs.open().isEmpty { add(fixer.ready != nil ? "Install fix..." : "Fix saved bugs", #selector(fixBugs)) }
        add("Bug reports", #selector(openBugs))
        add("Action log", #selector(openLog))
        m.addItem(.separator())
        add("Quit Alice", #selector(quit))
    }

    @objc func toggleWake() {
        wakeOn.toggle()
        if wakeOn { micOff = false }
        Task { if wakeOn, let e = await Listener.authorize() { bubble.fail(e) } else { wakeOK = true }; if state == .idle { idleEar() } }
    }
    @objc private func pickModel(_ i: NSMenuItem) { Brain.model = i.representedObject as! String; brain.reset() }
    @objc func newKey() { if Keychain.ask() != nil { brain.forgetKey() } }
    @objc private func openPrivacy(_ i: NSMenuItem) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(i.representedObject as! String)")!) }
    @objc func openBugs() { NSWorkspace.shared.open(Bugs.folder) }
    @objc func openLog() { NSWorkspace.shared.open(Log.url) }
    @objc func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } } catch { bubble.fail("Couldn't change that") }
    }
    @objc func chromeControl() {
        Task {
            if await tools.pages.ready() { bubble.hide(); pill.say("Chrome is on"); return }
            Mac.chromeFront()
            bubble.show("In Chrome's menu bar: View, then Developer, then Allow JavaScript from Apple Events.", autoHide: 40)
            for _ in 0..<40 { try? await Task.sleep(nanoseconds: 1_000_000_000); if await tools.pages.ready() { bubble.hide(); pill.say("Chrome is on"); return } }
        }
    }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func changeHotkey() {
        let a = NSAlert(); a.messageText = "Press the new hotkey"; a.informativeText = "Use at least one of Control, Option or Command."; a.addButton(withTitle: "Cancel")
        hot.clear(.summon)
        let mon = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            let m = Hotkeys.carbonMods(ev.modifierFlags)
            guard m & (cmdKey | optionKey | controlKey) != 0 else { return ev }
            self?.defaults.set(Int(ev.keyCode), forKey: "hotKey"); self?.defaults.set(m, forKey: "hotMods")
            let mods = [(controlKey, "Control+"), (optionKey, "Option+"), (shiftKey, "Shift+"), (cmdKey, "Command+")].filter { m & $0.0 != 0 }.map(\.1).joined()
            let k = ev.keyCode == UInt16(kVK_Space) ? "Space" : (ev.charactersIgnoringModifiers ?? "").uppercased()
            self?.defaults.set(mods + (k.isEmpty || k.unicodeScalars.first!.value < 32 || k.unicodeScalars.first!.value >= 0xF700 ? "that key" : k), forKey: "hotLabel")
            NSApp.stopModal(); return nil
        }
        NSApp.activate(ignoringOtherApps: true)
        a.runModal(); a.window.orderOut(nil)
        if let mon { NSEvent.removeMonitor(mon) }
        setHotkey()
    }
}
