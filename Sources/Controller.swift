import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor
final class Controller: NSObject, NSApplicationDelegate {
    enum State { case idle, listening, typing, working, paused, waiting }
    enum Decision { case approved, cancelled, edit(String) }

    let pill = Pill(), bubble = Bubble(), hot = Hotkeys(), ear = Listener(), brain = Brain()
    lazy var tools = Tools(self)
    private let fixer = Fixer()
    private var notch: Notch?
    private lazy var welcome = Welcome(self)
    private(set) lazy var report = Report(self)
    private(set) lazy var updater = Updater(self)
    let memory = MemoryCards()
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
    /// The user went on talking right after a pause, before anything was done: it is still the same request.
    private var goesOn = false, speaking = false, spokeAt = Date.distantPast, endedAt = Date.distantPast, voiceAt = Date.distantPast
    /// What she already started on after a short breath, before the sentence was over.
    private var early: (id: Int, text: String, tries: Int) = (-2, "", 0), latest = ""
    /// More words came in than she has started on.
    private var stillTalking: Bool { speaking && (goesOn || early.id == utterance && early.text != latest) && Date().timeIntervalSince(spokeAt) < 4 }
    /// Typing along with what is being said.
    private var typist: Typist?, typedAt = Date.distantPast
    private func begins(_ id: Int) {
        var ctx = NSWorkspace.shared.frontmostApplication?.localizedName?.lowercased(); let going = typist != nil
        #if TESTCLI
        ctx = ProcessInfo.processInfo.environment["APP"]
        #endif
        reacted(); around(); lookAhead()
        utterance = id; live = Live(site: site, app: site == "discord" ? nil : ctx); replaces = task != nil && !going; early = (-2, "", 0)
        goesOn = !going && task != nil && current?.fast == nil && !did && Date().timeIntervalSince(endedAt) < 3
        if let t = typist { t.again() }
    }
    /// What they are in the middle of, so that a short "keep playing" or "next" is understood the way a person would.
    private func around() {
        Fast.working = task != nil && current?.fast == nil; Fast.busy = Fast.working || Date().timeIntervalSince(workedAt) < 600
        #if !TESTCLI
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        Fast.away = front != nil && front != Pages.app && front != Bundle.main.bundleIdentifier; Fast.sounding = Mac.sounds
        Fast.player = Fast.away ? Fast.plays(app: front) : Fast.plays(host: Fast.here)
        #endif
    }
    /// When she last did something for them that wasn't playing music or a video.
    private var workedAt = Date.distantPast
    private func remember(_ steps: [(tool: String, input: [String: Any])], quick: Bool = false) {
        if steps.contains(where: { $0.tool == "site" && ["youtube", "soundcloud", "media"].contains(($0.input["site"] as? String ?? "").lowercased()) }) { workedAt = .distantPast }
        else if !quick, steps.contains(where: { Status.acts($0.tool, $0.input) }) { workedAt = Date() }
    }
    /// The page in front is another one than the site from before, so what they say isn't about that site. Music goes on in the background, unless they are busy with something else.
    private func moved() {
        guard let s = site, let h = place?.host, !h.isEmpty, live.done.isEmpty, Date().timeIntervalSince(tools.opened) > 4 else { return }
        func base(_ h: String) -> String { h.components(separatedBy: ".").suffix(2).joined(separator: ".") }
        guard let own = Mac.sites[s].flatMap({ URL(string: $0)?.host }), base(own) != base(h), Fast.busy || !["youtube", "soundcloud"].contains(s) else { return }
        site = nil; live.left()
    }
    /// She opens things and looks things up while the user is still talking. Anything that can't be undone waits until it is clear that they are done.
    func sure(_ tool: String, _ a: [String: Any]) async throws {
        let opens = tool == "open_app" || tool == "chrome" && ["open", "switch", "new"].contains(a["action"] as? String ?? "open")
        // On a web page she just goes on. What can't be undone there waits in Tools.ext, before it is pressed.
        guard current?.fast == nil, !did, !opens, tool != "page_act", Status.acts(tool, a) || ["timer", "volume", "remember", "forget", "ask_user"].contains(tool) else { return }
        while stillTalking || speaking && early.id == utterance && Date().timeIntervalSince(spokeAt) < 4 { try await Task.sleep(nanoseconds: 40_000_000) }
        try Task.checkCancellation(); did = true
    }
    private var pauseDrop: DispatchWorkItem?
    private let defaults = UserDefaults.standard

    #if TESTCLI
    var wakeOn = ProcessInfo.processInfo.environment["NAME"] != nil
    #else
    var wakeOn: Bool { get { defaults.object(forKey: "wake") as? Bool ?? true } set { defaults.set(newValue, forKey: "wake") } }
    #endif

    /// Fully off: no wake word, no microphone, also after a restart. Only the hotkey or the menu brings it back.
    private(set) var micOff: Bool {
        get { defaults.bool(forKey: "micOff") }
        set { defaults.set(newValue, forKey: "micOff"); showIcon() }
    }
    private func showIcon() { item?.button?.image = Style.menuIcon(off: micOff) }
    /// The only way the microphone is ever switched on.
    private func mic(_ m: Listener.Mode) { ear.set(micOff ? .off : m) }

    /// "Bypass permissions": what the user tells her to do happens without a second question. Off until they turn it on in the dashboard; Alice has no way to change it.
    #if TESTCLI
    var autoSend = ProcessInfo.processInfo.environment["HANDS"] != nil      // each test has its own, also when they run side by side
    #else
    var autoSend: Bool { get { defaults.bool(forKey: "handsFree") } set { defaults.set(newValue, forKey: "handsFree"); Log.action("bypass permissions: \(newValue ? "on" : "off")") } }
    #endif
    /// Set in the moment before something that can't be taken back. A plain "no" is enough then.
    private var warning = false
    /// What is happening goes in the pill, and nothing hangs under it.
    func doing(_ word: String?) { bubble.hide(); if let word { put(word) } }

    /// The word that shows, once she does something on the Mac.
    private var act: String?
    /// She did something on the Mac in this job.
    private var worked = false
    /// And it was more than opening something.
    private var did = false
    private func put(_ w: String) { worked = true; act = w; pill.next(w); pill.show(.working) }
    /// One word for a whole job of Claude's, from what they asked. A question that turns out to need some doing becomes Working.
    private var word: String {
        guard let c = current, c.fast == nil else { return Status.plain }
        let w = Status.job(c.text); return worked && w == Status.thinking ? Status.plain : w
    }
    func acting(_ tool: String, _ a: [String: Any]) {
        guard Status.acts(tool, a) else { return }
        dash.leave(); worked = true; let first = act == nil
        if current?.fast == nil { if act != word { put(word) } } else if first { put(Status.word(tool, a)) }
        if first { watch() }
    }
    /// The page in front, looked up as soon as they start to talk.
    private var place: (title: String, at: String, host: String, others: [String])?, placed = Date.distantPast
    private func lookAround() async {
        #if TESTCLI
        // Tests never look into the user's own Chrome
        let e = ProcessInfo.processInfo.environment
        if e["CHROME_ID"] == nil { place = e["PLACE"].map { let p = $0.components(separatedBy: "|"); return (p[0], p[1], p[1].components(separatedBy: "/")[0], []) }; Fast.here = place?.host; Fast.player = Fast.plays(host: Fast.here); placed = Date(); moved(); return }
        #else
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Pages.app else { place = nil; Fast.here = nil; placed = Date(); return }
        #endif
        let p = await tools.pages.whereabouts(); place = p; Fast.here = p?.host; Fast.player = Fast.plays(host: p?.host); placed = Date(); moved()
    }
    /// A look at the screen while they are still talking, so it is ready when they are done. It stays on the Mac unless a task needs it.
    private var ahead: (look: Task<Tools.Scene, Never>, at: Date)?
    private func lookAhead() {
        guard task == nil else { return }      // she is in the middle of something and looks for herself
        ahead = (Task { await lookAround(); return await tools.scene(web: place != nil, settle: false) }, Date())
    }
    private func sceneNow() async -> Tools.Scene {
        if let a = ahead, Date().timeIntervalSince(a.at) < 6, tools.acted < a.at { ahead = nil; return await a.look.value }
        ahead = nil; await lookAround()
        return await tools.scene(web: place != nil, settle: Date().timeIntervalSince(tools.opened) < 4)
    }
    private var answeredAt = Date.distantPast, question: String?
    /// Listening while they talk, then the word of the job until it is over.
    private func feel() {
        let now = Date(), quiet = now.timeIntervalSince(spokeAt), talking = session && (speaking && quiet < 4 || task != nil && current?.fast == nil && quiet < 1.8)
        pill.hears(talking)
        var w: String?
        if talking || reply != nil || state == .typing || state == .waiting { w = nil }
        else if task != nil, let c = current, c.fast == nil, typist == nil {
            w = act ?? word
            // A quick answer never gets to Thinking, and once the answer is there she isn't thinking anymore
            if w == Status.thinking, bubble.writing || now.timeIntervalSince(max(spokeAt, c.at)) <= (Reply.asks(c.text) || c.text.split(separator: " ").count > 14 ? 1 : 1.6) { w = nil }
        }
        pill.feel(w, now: talking)
    }
    func headsUp(_ secs: Double) async throws {
        warning = true; defer { warning = false }
        try await Task.sleep(nanoseconds: UInt64(secs * 1e9)); try Task.checkCancellation()
    }
    /// What the user said, one entry for each sentence.
    private var log: [(text: String, id: Int, at: Date)] = []
    /// The user's own last few sentences.
    var said: [String] { log.suffix(6).map(\.text) }
    var lately: [String] { log.map(\.text) }
    /// Everything they said since asking for the job that is running, however long it takes, or in the last ten minutes.
    var orders: [String] { let from = min(Date().addingTimeInterval(-600), (current?.at ?? Date()).addingTimeInterval(-2)); return log.filter { $0.at >= from }.map(\.text) }
    /// A sentence comes in several times while it is being spoken. Only its latest form is kept.
    private func keep(_ t: String, _ id: Int) {
        if let l = log.last, id >= 0 ? l.id == id : l.text == t { log.removeLast() }
        log = (log + [(t, id, Date())]).suffix(20)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Opened by hand: show the dashboard. Started at login: stay quiet.
        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == AEEventID(kAEOpenApplication) && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        setup()
        if firstRun || CommandLine.arguments.contains("--tour") { welcome.show() } else if !atLogin, !CommandLine.arguments.contains("--quiet") { dash.show() }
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
        wakeOK = true; rest()
        pill.say("Say \u{201C}Alice\u{201D}")
    }
    #if TESTCLI
    func welcomed2() { wakeOK = true; rest() }
    func pressOff() { micOff = true }
    #endif
    @objc private func openDash() { dash.toggle() }
    /// Where her icon is in the menu bar.
    var icon: NSRect? { item?.button?.window?.frame }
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
        // An answer shows while it is being written. Once she does something, the pill says it all, so her words wait until it is clear that they are more than "done".
        brain.talking = { [weak self] in guard let s = self else { return false }; return s.speaking && Date().timeIntervalSince(s.spokeAt) < 4 }
        brain.onWords = { [weak self] t in guard let s = self, s.task != nil, s.reply == nil, !s.worked, !s.stillTalking, !(s.speaking && Date().timeIntervalSince(s.spokeAt) < 3) else { return }; s.bubble.type(t) }
        brain.onStep = { [weak self] _ in guard let s = self, s.reply == nil else { return }; s.bubble.settle() }
        bubble.onWrite = { [weak self] in self?.feel() }
        Notes.onChange = { [weak self] in self?.memory.reload() }
        pill.onEsc = { [weak self] in self?.esc() }
        ear.onLive = { [weak self] in self?.spoken($0, $1, stable: $2 > 0, settled: $2 > 1) }
        ear.onText = { [weak self] in self?.spokenEnd($0, $1) }
        ear.onLevel = { [weak self] in if $0 > 0 { self?.voiceAt = Date() }; self?.pill.hear(CGFloat($0)); self?.dash.hear(CGFloat($0)) }
        ear.onWake = { [weak self] in self?.woke() }
        ear.onTimeout = { [weak self] in self?.timedOut() }
        ear.onError = { [weak self] in self?.trouble($0) }
        ear.onMic = { [weak self] on in guard let s = self else { return }; s.hearing = on; if on { s.tries = 0; s.pill.hold(nil) } }
        // The pill goes with the microphone. Should it ever be missing, it comes back.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.inSight() } }
        t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common)
        #if !TESTCLI
        notch = Notch { [weak self] in self?.dash.show() }
        if defaults.object(forKey: "welcomed") == nil { defaults.set(defaults.object(forKey: "loginSet") != nil, forKey: "welcomed") }
        if !firstRun { _ = AX.trusted(prompt: true) }   // asks once, not in the middle of a command
        defaults.removeObject(forKey: "habits"); defaults.removeObject(forKey: "habitsFrom")      // the first ones she learned were too literal
        if Bugs.newCrash() { bubble.show("I crashed earlier and saved a report." + (Fixer.canFix ? " Say \"Alice, fix the bug\" and I'll try to fix it." : ""), autoHide: 12) }
        if defaults.string(forKey: "appName") != "Alice" {   // renamed: point the login item at the new app
            defaults.set("Alice", forKey: "appName")
            if defaults.object(forKey: "loginSet") != nil, SMAppService.mainApp.status != .notRegistered { try? SMAppService.mainApp.unregister(); try? SMAppService.mainApp.register() }
        }
        defaults.set(true, forKey: "loginSet")
        updater.start()
        // The old switch only covered chats. The new one does more, so nobody gets it without choosing it.
        if defaults.bool(forKey: "autoSend"), defaults.object(forKey: "handsFree") == nil { defaults.removeObject(forKey: "autoSend"); bubble.show("I'm asking before I send again.\nBypass permissions in my dashboard skips that.", autoHide: 12) }
        #if !TESTCLI
        if !Self.beside(Bundle.main.bundleURL) { onlyOne() }
        #endif
        if !firstRun { Task {
            if wakeOn { wakeOK = await Listener.authorize() == nil; if state == .idle { rest() } }
            let k = Keychain.read()
            Log.debug("key ready: \(k != nil)")
            if k == nil, Keychain.ask() != nil { brain.forgetKey() }
        } }
        #endif
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.notch?.place(); self.pill.stay() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if self.session { self.endSession() } }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if self.state == .idle { self.rest() } }
        }
    }

    // MARK: state

    /// `quiet`: leaves the pill alone, for things that are over at once and then say so themselves.
    private func go(_ s: State, quiet: Bool = false) {
        state = s
        switch s {
        case .idle: if wakeOn, wakeOK, !micOff { pill.show(.name) } else { pill.hide() }; hot.clear(.type); watchEsc(false); idleEar(); return
        case .listening: pill.show(.listening); mic(.talk)
        case .typing: ear.set(.off); pill.show(.typing)
        case .working: if act == nil, session { pill.show(.listening) } else if !quiet { pill.show(.working) }; sessionEar()
        case .paused: pill.show(.paused); sessionEar()
        case .waiting: pill.show(.listening, now: true)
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

    /// The microphone can hiccup, such as right after the Mac wakes up. That is no reason to end a conversation: it is tried again,
    /// and only when that keeps failing it is off, which the pill says.
    private var hearing = false, tries = 0, missing = 0
    private func trouble(_ what: String) {
        tries += 1; Log.action("microphone trouble \(tries): \(what)")
        guard !micOff else { return }
        guard tries < 7 else {
            tries = 0; pill.hold(nil); micOff = true; session = false; site = nil
            if reply != nil { answer(nil) } else { rest() }
            pill.say("Mic off", off: true); bubble.fail(what); return
        }
        if tries == 2 { pill.hold("Starting the mic") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(tries)) { [weak self] in
            guard let s = self, !s.micOff, !s.hearing, s.state != .typing else { return }
            if s.reply != nil { s.mic(.reply) } else { s.sessionEar() }
        }
    }
    private func inSight() {
        guard hearing, !micOff, state != .typing, !pill.shown else { missing = 0; return }
        missing += 1; guard missing > 1 else { return }     // it may just be fading in
        missing = 0; Log.action("the pill was missing in state \(state), conversation \(session)"); rest(); pill.again()
    }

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
        bubble.hide(); dash.leave()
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
        bubble.hide(); dash.leave()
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
        task?.cancel(); task = nil; jobs = []; current = nil; paused = false; typist = nil
        bubble.hide(); tools.pages.halt()
        if let r = reply { reply = nil; r.resume(returning: nil) }
    }

    private func timedOut() { if reply != nil { answer(nil) } else { rest() } }

    // MARK: input

    /// Typed text, or a spoken answer to a question.
    func heard(_ text: String) {
        if reply != nil { answer(text); return }
        reacted(); around(); live = Live(site: site); utterance = -1; goesOn = false; early = (-2, "", 0)
        finished(text)
    }

    /// A sentence that stopped before the part that matters, kept for a moment.
    private var half: (text: String, id: Int)?
    private func whole(_ id: Int, _ t: String) -> String {
        guard let h = half else { return t }
        // Too late, or a new command instead of the rest
        if h.id != id, Date().timeIntervalSince(endedAt) > 9 || Live.verbs.contains(Live.key(t).components(separatedBy: " ")[0]) || Listener.called(t) != nil { half = nil; return t }
        half = (h.text, id); return h.text + " " + t
    }

    func spoken(_ id: Int, _ said: String, stable: Bool, settled: Bool = false) {
        guard reply == nil, session else { return }
        let text = whole(id, said)
        if id != utterance { begins(id) }
        if !stable { speaking = true; spokeAt = Date(); latest = text; feel() }
        if typist != nil { going(id, text, stable: stable, settled: settled); return }
        let calls = live.feed(text, stable: stable, settled: settled)
        if live.dictation != nil { if !calls.isEmpty { run(calls, sentence: text) }; along(id, text, settled: stable, final: false); return }
        if stable, !settled, calls.isEmpty, let g = live.guess(text) { tools.headStart(g) }
        if calls.isEmpty { if enough(text, stable, settled) { startEarly(id, text) }; return }
        Log.debug("live \"\(text)\"")
        run(calls, sentence: text)
    }

    /// Is this enough to go on with, while they are still talking? She begins as soon as it is clear that there is something to do,
    /// and from then on every few new words go straight to her. The same for anything they could ask.
    private func enough(_ text: String, _ stable: Bool, _ settled: Bool) -> Bool {
        func count(_ s: String) -> Int { s.split(separator: " ").count }
        if settled { return true }
        if early.id == utterance { let new = count(text) - count(early.text); return stable ? new > 0 : new >= 4 }
        let rest = live.rest; guard live.guess(text) == nil, count(rest) >= (stable ? 4 : 7) else { return false }      // a quick command may still come of it
        return !live.done.isEmpty || Brain.isTask(rest) || Reply.asks(rest) || rest.range(of: "\\bi(?:'m| am|'d| would)? (?:need|want|like|looking|trying|have to|gotta|got to)\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// If more words follow, they join what she is doing.
    private func startEarly(_ id: Int, _ text: String) {
        guard early.id != id || early.text != text && early.tries < 60, !Live.dangling(text) else { return }
        var l = live
        guard l.feed(text, final: true).isEmpty, l.dictation == nil, !l.rest.isEmpty, !special(Live.key(l.done.isEmpty ? text : l.rest)) else { return }
        let tries = early.id == id ? early.tries + 1 : 1
        keep(text, id); hand(l, text, again: tries > 1); early = (id, text, tries)
    }
    /// Words with a meaning of their own, which wait for the end of the sentence.
    private func special(_ k: String) -> Bool {
        [Live.stops, Live.goOn, Live.didIt, Live.updates, Live.settings, Live.offs, Live.goodbyes, Live.chatter].contains { $0.contains(k) } || Fast.working && !Fast.player && Live.holds.contains(k) || Live.isFix(k, recent: true) || Live.isReport(k)
    }
    /// Gives Claude what is left of a sentence. `again`: it had only the beginning so far.
    private func hand(_ l: Live, _ text: String, again: Bool) {
        if joins(text) { return }
        var note = ""
        // "Find me a home in Virginia on Airbnb": the site opens now, and Claude goes on from there
        if !again, l.done.isEmpty, let site = Self.named(text) { run([("chrome", ["action": "open", "target": site])], sentence: text); note += "\n(\(site) was just opened for this.)" }
        if !l.done.isEmpty { note += "\n(The whole sentence was: \"\(text)\". Already done: \(l.done.joined(separator: "; ")). Do only the rest.)" }
        if again {
            note += Self.joined
            if let t = task, current?.fast == nil { t.cancel(); task = nil }
            jobs.removeAll { $0.fast == nil }; replaces = false
        }
        submit(Job(text: l.rest, fast: nil, note: note), sentence: text)
    }

    private static let on = try! NSRegularExpression(pattern: "\\b(?:on|onto|to|at|in|through|using|from) (?:the )?(\(Mac.sites.keys.filter { $0.count > 2 && !["google", "home", "claude", "discord", "chatgpt", "gemini", "grok", "medium"].contains($0) }.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator: "|")))\\b", options: .caseInsensitive)
    /// The one site a task is about, when it isn't the page in front already.
    static func named(_ text: String) -> String? {
        let t = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\\bair ?(?:bnb|b ?(?:n|and|&) ?b)\\b", with: "airbnb", options: [.regularExpression, .caseInsensitive])
        guard Brain.isTask(t) || t.range(of: "\\b(?:i need|i want|i'd like|i'm looking for|we need|looking for|get me|find me|book me) (?:a|an|some|the|to|two|three|\\d)", options: [.regularExpression, .caseInsensitive]) != nil, !t.hasSuffix("?") else { return nil }
        let hits = Set(on.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range(at: 1), in: t).map { t[$0].lowercased() } })
        guard hits.count == 1, let s = hits.first, let h = Mac.sites[s].flatMap({ URL(string: $0)?.host }), h != Fast.here else { return nil }
        return s
    }
    /// "No, not that one", "wait": that stops her at once, so it doesn't join.
    private static let turnsBack = "^(?:oh |um |uh )?(?:no|nope|don['\u{2019}]?t|do not|wait|hold on|actually|cancel|never ?mind|stop|scratch that|not|instead|i mean|i meant)\\b"
    /// The sentences that make up the job she is on.
    private var pieces: [(id: Int, text: String)] = []
    /// Claude has the request.
    private var asked = false
    /// New words for a job that is already moving. They join it, and nothing starts over.
    private func joins(_ text: String) -> Bool {
        let part = utterance >= 0 && pieces.contains { $0.id == utterance }
        guard task != nil, current != nil, current?.fast == nil, typist == nil, part || text.range(of: Self.turnsBack, options: [.regularExpression, .caseInsensitive]) == nil, brain.add(utterance, text) || !asked else { return false }
        if part, let i = pieces.firstIndex(where: { $0.id == utterance }) { pieces[i].text = text } else { pieces.append((utterance, text)) }
        current?.text = pieces.map(\.text).joined(separator: " ")
        replaces = false; goesOn = false; bubble.hide(); if !part { Log.action("more was said, and it joined the job") }
        if paused { paused = false; watch(); go(.working) }
        return true
    }

    // MARK: typing along

    private func along(_ id: Int, _ text: String, settled: Bool, final: Bool) {
        guard let d = live.dictation else { return }
        keep(text, id)
        if typist == nil { typist = Typist(send: d.send, app: d.app ?? live.app); submit(Job(text: text, fast: ("dictate", [:]), note: ""), sentence: text) }
        typist?.hear(live.dictated, id: id, all: text, settled: settled, final: final)
    }
    /// More words after a pause: the rest of the text, unless it is something to do.
    private func going(_ id: Int, _ text: String, stable: Bool, settled: Bool, final: Bool = false) {
        guard let t = typist else { return }
        if live.dictation == nil {
            let k = Live.key(text), first = k.components(separatedBy: " ")[0], other = first == "alice" || special(k)
            if other || Live.verbs.contains(first) {
                guard stable || final else { return }     // "open Gmail" or "open it up a little more"? A breath tells
                if other || Fast.match(text, site: site, exact: true) != nil {
                    t.finish(); typist = nil; replaces = false
                    run(live.feed(text, stable: stable, settled: settled, final: final), sentence: text); return
                }
                guard settled || final else { return }
            }
            live.carryOn(Live.Dictation(from: 0, send: t.send, app: t.app))
        }
        _ = live.feed(text)
        along(id, text, settled: stable, final: final)
    }

    func spokenEnd(_ id: Int, _ said: String) {
        let text = reply == nil ? whole(id, said) : said
        speaking = false; endedAt = Date(); feel()
        if half?.id == id { half = nil }
        if reply == nil, session, Live.waits(text) { half = (text, -1); return }      // she has opened the place, and what to look for is still coming
        Log.debug("heard \"\(Memory.clean(text))\"")
        if reply != nil, Live.offs.contains(Live.key(text).replacingOccurrences(of: "^(?:hey )?alice ", with: "", options: .regularExpression)) { turnOff(); return }
        if reply != nil {
            // Words from before the bubble was readable don't count as approval.
            if isConfirm, Date().timeIntervalSince(shown) < 1.6 { mic(.reply); return }
            answer(text); return
        }
        guard session else { return }
        if id != utterance { begins(id) }
        finished(text)
    }

    private static let blame = try! NSRegularExpression(pattern: "^(?:no,? |nope,? |alice,? )*(?:that(?:'s|\u{2019}s| was| is) (?:wrong|not right|not (?:what|the one) i (?:meant|said|asked(?: for)?|wanted))|not what i (?:meant|said|asked for|wanted)|you got (?:it|that) wrong|wrong (?:one|page|app|thing|song|person)|you did (?:it|that) wrong)\\b", options: .caseInsensitive)
    /// The sentence is over: deal with whatever part of it hasn't run yet.
    private func finished(_ text: String) {
        // "That's wrong": what she heard and did is saved on this Mac, so the cause can be found. She still gets to fix it.
        if Self.blame.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil, let b = log.last(where: { $0.id != utterance || utterance < 0 }), Date().timeIntervalSince(b.at) < 90 { Bugs.save("The user said this was wrong", sentence: b.text); Log.action("a mistake was noted") }
        keep(text, utterance); Habits.doubt(text)
        let whole = Live.key(text), nothingYet = live.done.isEmpty
        if nothingYet, Live.stops.contains(whole) || warning && ["no", "nope", "don't", "dont", "wait", "cancel", "keep it", "never mind", "nevermind", "no don't", "no stop", "no wait"].contains(whole) { if task != nil { Log.action("task stopped by user"); cancelTask(); rest(); pill.say("Stopped") } else { bubble.hide(); tools.pages.halt(); rest() }; return }
        if nothingYet, handing, Live.goOn.contains(whole) || Live.didIt.contains(whole) { handed = true; return }
        if nothingYet, task != nil, paused, Live.goOn.contains(whole) { paused = false; watch(); go(.working); return }
        if nothingYet, task != nil, !paused, current?.fast == nil, !Fast.player, Live.holds.contains(whole) { hold("paused, the user said so"); return }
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
        if typist != nil { going(utterance, text, stable: true, settled: true, final: true); if typist != nil { return } }
        if early.id == utterance, early.text == text { return }     // already on it
        if utterance == -1 { replaces = task != nil }
        run(live.feed(text, final: true), sentence: text)
        if live.dictation != nil { along(utterance, text, settled: true, final: true); return }
        // "Yeah" or "thanks" right after she said something is part of the talk. Otherwise there is nothing to do.
        let left = live.rest, key = Live.key(left), chatting = Date().timeIntervalSince(answeredAt) < 45
        if left.isEmpty || Live.chatter.contains(key) && !chatting { if task == nil { rest() }; return }
        if Live.settings.contains(key) { dash.show(); if task == nil { rest() }; return }
        if Live.offs.contains(key) { turnOff(keepTask: !live.done.isEmpty); return }
        if Live.goodbyes.contains(key) { endSession(); return }
        hand(live, text, again: early.id == utterance)
    }

    private func run(_ calls: [Fast.Call], sentence: String) {
        keep(sentence, utterance)
        site = live.site
        for c in calls {
            // Volume, timers and playback don't disturb a task that is already running.
            if task != nil, current?.fast == nil, early.id != utterance, ["volume", "timer", "note", "mac_info"].contains(c.tool) || c.input["site"] as? String == "media" {
                Task { do { let r = try await tools.run(c.tool, c.input); if Answers.tools.contains(c.tool) || c.input["site"] as? String == "media", let t = r as? String, t != "Done." { bubble.fail(t) } } catch { bubble.fail(error.localizedDescription) } }
            } else if joins(sentence) { continue     // it goes with what she is doing
            } else { submit(Job(text: sentence, fast: c, note: ""), sentence: sentence) }
        }
    }

    private struct Job { var text: String; let fast: Fast.Call?; var note: String; var at = Date(), id = -1 }

    private static let joined = "\n(They stopped for a moment in the middle. This is the whole request, so do it once, and drop the shorter one before it.)"
    /// Parts of one sentence run in order. A new sentence replaces the running task, unless it starts with "and" or "also".
    private func submit(_ job: Job, sentence: String) {
        var job = job, old: Task<Void, Never>?; job.id = utterance
        let first = Live.key(sentence).components(separatedBy: " ").first ?? ""
        // "no, don't", "wait", "actually": that changes the request, it doesn't finish it
        if goesOn, sentence.range(of: Self.turnsBack, options: [.regularExpression, .caseInsensitive]) != nil { goesOn = false }
        if goesOn, let t = task {
            // The rest of a sentence joins its beginning. A quick command in between just runs too.
            if job.fast == nil, let c = current, c.fast == nil, !did {
                job.text = c.text + " " + (live.done.isEmpty ? sentence : job.text); job.at = c.at
                if log.count > 1 { let b = log.removeLast(); log[log.count - 1] = (log[log.count - 1].text + " " + b.text, b.id, log[log.count - 1].at) }     // one order, not two
                job.note = c.note.replacingOccurrences(of: Self.joined, with: "") + job.note + Self.joined
                t.cancel(); old = t; task = nil
            }
        } else if replaces, let t = task, !["and", "also", "then"].contains(first) {
            let busy = current?.fast == nil     // instant commands always finish, only Claude's work is replaced
            let open = ((busy ? [current].compactMap { $0 } : []) + jobs).filter { $0.fast == nil }.map(\.text)
            if !open.isEmpty { job.note += "\n(This came in while you were still working on: \"\(open.joined(separator: "; "))\". If it corrects or replaces that, drop the old one. If it adds to it, do both. If it is just background sound, carry on with the old one.)" }
            if busy, let c = current { job.at = min(job.at, c.at) }     // still the same piece of work
            jobs.removeAll { $0.fast == nil }
            if busy { t.cancel(); old = t; task = nil }
        }
        replaces = false
        paused = false
        bubble.hide(); helping?.cancel()
        jobs.append(job)
        if task == nil { act = nil; if !session { pill.next(job.fast == nil ? Status.job(job.text) : Status.plain) }; launch(after: old) }
        watch()
        if state != .typing || !session { go(.working, quiet: ["volume", "timer"].contains(job.fast?.tool ?? "")) }
    }

    private func launch(after old: Task<Void, Never>?) {
        var me: Task<Void, Never>!
        me = Task {
            await old?.value
            let watcher = Task { await self.watchInput() }
            defer { watcher.cancel() }
            while !Task.isCancelled, !jobs.isEmpty {
                let j = jobs.removeFirst()
                current = j; pieces = [(j.id, j.text)]; asked = j.fast != nil; act = nil; worked = false; did = false
                let problem = await perform(j)
                if Task.isCancelled { return }
                if let problem { bubble.fail(problem) } else { bubble.settle() }
                act = nil; if !jobs.isEmpty, state == .working { go(.working) }
            }
            guard task == me else { return }     // already replaced or stopped
            task = nil; current = nil; act = nil; paused = false; feel()
            if state == .working || state == .paused || state == .waiting { rest() }
            #if TESTCLI
            TestCLI.done?()
            #endif
        }
        task = me
    }

    /// What goes along with every request: the time, what is in front of them, and what she may do.
    private func around(_ front: String) async -> String {
        let native = place == nil ? await tools.windowName() : nil
        let where_ = place.map { ", page in front: \"\($0.title.prefix(120))\" (\($0.at.prefix(160)))" + ($0.others.isEmpty ? "" : ", other open sites: \($0.others.joined(separator: " "))") } ?? native.map { ", window: \"\($0.prefix(120))\"" } ?? ""
        let df = DateFormatter(); df.dateFormat = "EEE MMM d yyyy h:mm a"
        return "\(df.string(from: Date())), front app: \(front)\(where_)\(shy ? ", they'd rather not be asked anything right now" : "")\(Answers.home.map { ", user's city: \($0.label)" } ?? "")\(site.map { ", current site: \($0)" } ?? ""), screen access: \(AX.canSee ? "on" : "off"), bypass permissions: \(autoSend ? "on" : "off")"
    }
    /// How often in a row they went past something she asked. Twice, and she holds back for a while: she is there to help, not to nag.
    private var ignored = 0, askedAt: Date?, lastAsked = Date.distantPast
    private var shy: Bool { ignored >= 2 && Date().timeIntervalSince(lastAsked) < 900 }
    private func reacted() { helping?.cancel(); helping = nil; if let a = askedAt { ignored = Date().timeIntervalSince(a) < 30 ? 0 : ignored + 1; lastAsked = a; askedAt = nil } }
    /// Something quick is done that Claude had no part in. She looks at what is there now, and says so when she can help them further. Whatever they say or do next comes first.
    private var helping: Task<Void, Never>?
    private func helpOut(_ said: String, _ tool: String, _ a: [String: Any]) {
        #if TESTCLI
        guard ProcessInfo.processInfo.environment["HELP"] != nil else { return }
        #endif
        guard session, !shy, ["Opening", "Searching", "Checking", "Reading"].contains(Status.word(tool, a)), a["action"] as? String != "new" else { return }
        helping?.cancel()
        helping = Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)      // until it has come up
            guard !Task.isCancelled, task == nil, !speaking else { return }
            let s = await sceneNow(); guard !Task.isCancelled, s.text != nil || s.picture != nil else { return }
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
            guard let t = await brain.offer(said, sees: tools.shown(s), context: await around(front)), !Task.isCancelled, task == nil, !speaking, session, reply == nil else { return }
            Log.debug("offer: \(t)"); answeredAt = Date(); question = t.hasSuffix("?") ? t : nil; if question != nil { askedAt = Date() }
            bubble.fail(t)
        }
    }

    /// Returns something to show the user, or nil when all went well.
    private func perform(_ j: Job) async -> String? {
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
        var prompt = j.text + j.note; let started = Date()
        #if TESTCLI
        print("JOB", j.fast?.tool ?? "claude", prompt.replacingOccurrences(of: "\n", with: " "))
        #endif
        do {
            if j.fast?.tool == "dictate" {
                guard let t = typist else { return nil }
                do { try await tools.dictate(t); if typist === t { typist = nil }; typedAt = Date(); return nil }
                catch is CancellationError { throw CancellationError() }
                catch {
                    // No text box, or it lost the cursor. Claude finds the way, once they are done talking.
                    Log.action("typing along stopped: \(error.localizedDescription)")
                    while !t.over, Date().timeIntervalSince(t.spokeAt) < 6 { try await Task.sleep(nanoseconds: 50_000_000) }
                    if typist === t { typist = nil }
                    prompt = t.sentence + "\n(They said this as text to type\(t.send ? " and send" : ""): \"\(t.text)\". Typing it live didn't work: \(error.localizedDescription)\(t.have.isEmpty ? "" : " Part of it is already in the box, so replace that with the whole text."))"
                }
            } else if let f = j.fast {
                try await checkpoint()
                do {
                    let r = try await tools.run(f.tool, f.input)
                    // "Already playing": then it wasn't about the music, and doing nothing without a word looks like she didn't hear it
                    if f.input["site"] as? String == "media", let t = r as? String, t != "Done." { throw Failure(t) }
                    remember([(f.tool, f.input)], quick: true)
                    guard Answers.tools.contains(f.tool), let t = r as? String, !t.contains("Stop here") else { brain.quick(j.text, nil); helpOut(j.text, f.tool, f.input); return nil }
                    Log.debug("answer: \(t)"); brain.quick(j.text, t)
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
                    if f.tool == "page_act" { prompt = "\(j.text)\n(It isn't clear which one on the page that is. Have a look.)" }
                    else if f.input["site"] as? String == "media" { prompt = "\(j.text)\n(This was taken to be about music: \(error.localizedDescription) Maybe they mean something else, such as what the two of you were just doing.)" }
                    else if f.tool == "press" { prompt = "\(j.text)\n(Nothing on screen is called exactly that, or several things are.)" }
                    else { prompt = "Do only this step: \(f.tool) \(f.input). It just failed: \(error.localizedDescription)\n(It came from the sentence: \"\(j.text)\". The other parts are handled separately.)" }
                }
            }
            var sees: [[String: Any]] = []
            if j.fast == nil, Eyes.wanted(j.text) != nil {
                guard AX.canSee else { Log.action("can't see: screen recording is off"); AX.askToSee(); return Eyes.off }
                // Their screen comes with what the page in front says and the numbers of its controls, so she can start on it right away
                if Eyes.wanted(j.text) == .screen { let s = await sceneNow(); if s.web, s.text != nil, s.picture != nil { Log.action("look at screen"); sees = tools.shown(s) } }
                if sees.isEmpty { sees = try await tools.glance(for: j.text) ?? [] }
            }
            // What she had just asked, unless something from a page or a message could be in it
            let answers = Date().timeIntervalSince(answeredAt) < 180 && !tools.outsideLately ? question : nil
            if Date().timeIntervalSince(placed) > 2.5 { await lookAround() }
            // "Next", "again", "keep playing": in the middle of something, that is about what is on the screen
            if sees.isEmpty, Brain.aboutPage(current?.text ?? j.text) || Fast.busy && j.fast == nil && j.text.split(separator: " ").count < 4 { sees = tools.shown(await sceneNow()) }
            // What they said meanwhile is simply part of it
            if let c = current?.text, c != j.text, j.fast == nil { prompt = c + j.note }
            asked = true
            // What goes along here is listed on the privacy page (docs/privacy.html), the front page and in the README. Anything new has to be added there too.
            let t = try await brain.run(j.id, prompt, said: early.id == j.id ? early.text : j.text, context: await around(front), sees: sees, tools: tools, checkpoint: checkpoint, heardOut: heardOut)
            remember(brain.did)
            let all = current?.text ?? j.text      // with what was added on the way
            if let t { Log.debug("answer: \(t)"); answeredAt = Date(); question = t.hasSuffix("?") ? t : nil; if question != nil { askedAt = Date() } }
            if j.fast == nil {
                brain.heard(all, t); if let d = brain.did.first { Names.learn(all, d.tool, d.input) }
                // Silence without doing anything means it wasn't meant for her, so there is nothing to note either
                if !brain.did.contains(where: { $0.tool == "forget" }), t != nil || !brain.did.isEmpty { Notes.heard(all, after: answers, did: brain.did); noteSoon() }
            }
            try await checkpoint()     // they went on talking: the answer has to fit all of it
            if worked, t.map({ Reply.onlyDone($0, asked: all) }) ?? true {
                if all == j.text { learn(j, t) }
                if Date().timeIntervalSince(started) > 20, brain.did.last?.tool != "fail" { pill.say("All done") }     // a long job, and they may have looked away
                return nil
            }
            if all == j.text { learn(j, t) }
            return t
        } catch is CancellationError { if j.fast == nil { remember(brain.did); Notes.heard(j.text, after: nil); noteSoon() }; return nil } catch {
            Log.action("error: \(error.localizedDescription)")
            return caught(error.localizedDescription, j.text)
        }
    }

    /// Her notes are written once it is quiet, so they never get in the way of an answer.
    private var noting: DispatchWorkItem?
    private func noteSoon(_ secs: Double = 2.5) {
        noting?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let s = self else { return }
            if s.task != nil || s.speaking && Date().timeIntervalSince(s.spokeAt) < 2 { s.noteSoon(); return }
            Task { await Notes.take(s.brain) }
        }
        noting = w; DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: w)
    }

    /// One step was all it took, and there was nothing to say about it: next time the same words don't need Claude.
    private func learn(_ j: Job, _ said: String?) {
        guard j.fast == nil, j.note.isEmpty, brain.did.count == 1, let d = brain.did.first else { return }
        Memory.learn(j.text, d.tool, d.input)
        if said.map({ Reply.onlyDone($0, asked: j.text) }) ?? true, !Memory.needed(for: j.text) { Habits.learn(j.text, d.tool, d.input) }
    }

    // MARK: bugs

    /// Saves a report for every failure and offers a fix when code could be the cause.
    func caught(_ problem: String, _ sentence: String) -> String {
        Bugs.save(problem, sentence: sentence)
        // The report has what Claude said. Nobody else needs to read that
        let problem = problem.hasPrefix("Claude error") ? "That didn't go through. Say it again?" : problem
        return problem
    }
    var sentence: String { current?.text ?? "" }

    @objc func fixBugs() {
        if task == nil { rest() }
        guard Fixer.canFix else { pill.say("Bug saved"); return }
        if fixer.busy { pill.say("Still fixing"); return }
        Task {
            if fixer.ready == nil {
                guard case .approved = await confirm("To fix it, I send my code to Claude.\nThat costs about 50 cents.", ok: "Fix") else { return }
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
        // Still talking, and nothing is done yet: the rest comes first. Later on she just keeps going, and new words join in.
        while stillTalking, !brain.underway { try await Task.sleep(nanoseconds: 50_000_000) }
        try Task.checkCancellation()
    }

    var saidMore: Bool { brain.toldMore }
    /// Before a job ends: they may be in the middle of saying more.
    func heardOut() async throws {
        while speaking, Date().timeIntervalSince(spokeAt) < 4 { try await Task.sleep(nanoseconds: 40_000_000) }
        try Task.checkCancellation()
    }

    /// Only runs during a task. Hardware event timers don't see the events Alice itself sends.
    private func watchInput() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 120_000_000)
            feel()
            if typist != nil {     // the mouse may move while they dictate, but their own keys end it
                if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < Date().timeIntervalSince(watchStart), Date() > watchStart { Log.action("user typed, so typing along ends"); typist?.finish(); typist = nil }
                continue
            }
            guard state == .working, act != nil, !paused, !handing, !Task.isCancelled else { continue }     // answering a question is nothing to interrupt
            let since = Date().timeIntervalSince(watchStart)
            let m = NSEvent.mouseLocation
            if since < 0 { watchMouse = m; continue }
            let typed = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < since
            let moved = hypot(m.x - watchMouse.x, m.y - watchMouse.y) > 25 && CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 1
            if typed || moved {
                hold("paused, user took over")
            }
        }
    }
    private func hold(_ why: String) {
        paused = true; Log.action(why); go(.paused)
        pauseDrop?.cancel()
        let w = DispatchWorkItem { [weak self] in if self?.state == .paused { self?.cancelTask(); self?.rest() } }
        pauseDrop = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: w)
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
        if !isConfirm, let s { keep(s, -1) }
        reply = nil
        bubble.hide()
        // After a yes or no, `confirm` knows what comes next
        if task != nil { if !isConfirm { go(.working) }; watch() } else { rest() }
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
        // With Bypass permissions on it only mentions it, and asks once every fifth time
        if autoSend, Int((spent / Brain.askEvery).rounded()) % 5 != 0 { bubble.type(String(format: "About $%.2f so far.", spent), more: false, soft: true); return true }
        switch await confirm(String(format: "This job has used about $%.2f so far.\n\nKeep going?", spent), ok: "Keep going") {
        case .approved: return true
        case .cancelled: return false
        case .edit(let s): return s.lowercased().range(of: "^(yes|yeah|yep|sure|ok|okay|keep|go|continue|do it)\\b", options: .regularExpression) != nil
        }
    }

    /// With Bypass permissions on, questions have nothing to click, as long as she can hear the answer.
    private var byVoice: Bool {
        #if TESTCLI
        if ProcessInfo.processInfo.environment["VOICE"] != nil { return autoSend }
        #endif
        return autoSend && !micOff && wakeOK
    }
    func confirm(_ text: String, ok: String) async -> Decision {
        isConfirm = true; shown = Date()
        // Nothing to click with Bypass permissions on: the answer is spoken, unless she can't hear
        bubble.show(text, ok: ok, voice: byVoice, onOK: { [weak self] in self?.answer("send") }, onCancel: { [weak self] in self?.answer("cancel") })
        #if TESTCLI
        print("ASK", byVoice ? "by voice" : "with buttons")
        if let a = TestCLI.autoAnswer { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.answer(a) } }
        #endif
        let d = decide(await wait(), ok)
        guard task != nil, state == .waiting else { return d }
        if case .approved = d { put(Status.pressing(ok) ?? word); go(.working) }
        else { act = nil; DispatchQueue.main.async { if self.state == .waiting, self.reply == nil, self.task != nil { self.go(.working) } } }     // "Cancelled" goes first
        return d
    }
    private func decide(_ r: String?, _ ok: String) -> Decision {
        guard let r else { return .cancelled }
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
        // One click opens the dashboard, with either button. There is no menu in between.
        i.button?.target = self; i.button?.action = #selector(openDash); i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item = i; showIcon()
        #endif
    }

    var fixReady: Bool { fixer.ready != nil }
    @objc func toggleWake() {
        wakeOn.toggle()
        if wakeOn { micOff = false }
        Task { if wakeOn, let e = await Listener.authorize() { bubble.fail(e) } else { wakeOK = true }; if state == .idle { rest() } }
    }
    @objc func newKey() { if Keychain.ask() != nil { brain.forgetKey() } }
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
