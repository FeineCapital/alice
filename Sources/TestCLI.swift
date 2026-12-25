#if TESTCLI
import AppKit

/// Command line harness. Only compiled into build/alice-test, never into the app.
@MainActor enum TestCLI {
    static let began = Date()
    static var done: (() -> Void)?
    static var autoAnswer: String?
    static func snap(_ v: NSView, _ p: String) {
        let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p)); print(p, v.window!.frame)
    }
    static func selftest() -> Int32 {
        var bad = 0
        func ok(_ t: Bool, _ n: String) { if !t { bad += 1; print("FAIL", n) } }
        func f(_ s: String, _ want: String, site: String? = nil) { let g = Fast.match(s, site: site).map { x in x.tool + " " + x.input.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: " ") } ?? "claude"; ok(g == want, "'\(s)' gave '\(g)', expected '\(want)'") }
        f("open youtube", "chrome open youtube"); f("pause the music", "site pause media"); f("play the music", "site resume media"); f("next song", "site next media"); f("skip the ad", "site skip youtube")
        f("play my likes", "site likes soundcloud"); f("play drake on soundcloud", "site play drake soundcloud"); f("search lofi", "site search lofi youtube", site: "youtube"); f("play the first one", "site first youtube", site: "youtube")
        f("volume 40", "volume 40"); f("mute", "volume true"); f("ten minute timer", "timer 10.0"); f("close this tab", "chrome close"); f("text mom I'm late", "claude"); f("delete this email", "claude"); f("open gmail and read the latest", "claude")
        func live(_ s: String, _ want: Int, _ rest: String) {
            var l = Live(site: nil), t: [String] = [], n = 0
            for w in s.components(separatedBy: " ") { t.append(w); n += l.feed(t.joined(separator: " ")).count }
            n += l.feed(s, final: true).count
            ok(n == want && l.rest == rest, "live '\(s)' ran \(n), left '\(l.rest)'")
        }
        live("open youtube and search hotline bling", 2, ""); live("text mom I'll open YouTube and play music later", 0, "text mom I'll open YouTube and play music later")
        live("open up YouTube and search Hey Jude it's right there it's the first song", 3, ""); live("open youtube and search drake it's the second one", 3, "")
        f("it's the first song", "site first youtube", site: "youtube"); f("click the third one", "site first 3 youtube", site: "youtube"); f("search it's the hard knock life", "site search it's the hard knock life youtube", site: "youtube"); f("play first class", "claude", site: "youtube")
        f("open up the lite house discord server", "site open lite house discord"); f("click on the lite house discord server please", "site open lite house discord"); f("open discord", "open_app discord"); f("go to my gaming server", "site open gaming discord")
        ok(Names.server("lite house", in: ["Agents", "Lighthouse", "Lighthouse Staff", "Garden"]) == "Lighthouse" && Names.server("banana", in: ["Agents", "Lighthouse"]) == "banana", "server names by sound")
        ok(Live.dangling("I want to message in the chat and say"), "waits after say")
        live("open the lighthouse server and say hey everyone and tell Sam to open youtube", 2, ""); f("say Yo what's up", "site send discord Yo what's up", site: "discord"); f("say hello", "claude"); f("message the chat saying I'm on my way", "site send discord I'm on my way", site: "discord"); f("say something", "claude", site: "discord")
        live("don't open YouTube", 0, "don't open YouTube"); live("open gmail and tell me what my latest email says", 1, "tell me what my latest email says"); live("make a note to call Bob and text Amy", 1, "")
        f("what's the weather", "weather now"); f("what's the weather right now", "weather now"); f("what's the weather in miami tomorrow", "weather miami tomorrow"); f("what's the weather like tomorrow in new york", "weather new york tomorrow"); f("how hot is it outside", "weather now"); f("weather this week", "weather week"); f("is it going to rain today", "weather now"); f("what's the forecast for the week", "weather week")
        f("how much battery do I have", "mac_info battery"); f("what time is it", "mac_info time"); f("what day is it", "mac_info date"); f("what's the time in tokyo", "claude"); f("who won the game last night", "claude"); f("i live in atlanta georgia", "my_city atlanta georgia"); f("what's the weather in my area", "weather now")
        live("what's the weather and open youtube", 2, "")
        ok(Brain.answer([["type": "text", "text": "Let me look."], ["type": "server_tool_use", "id": "a"], ["type": "web_search_tool_result", "tool_use_id": "a"], ["type": "text", "text": "They won "], ["type": "text", "text": "24 to 10.", "citations": [["url": "https://www.espn.com/x"]]]]) == "They won 24 to 10.\nespn.com", "search answer")
        ok(Brain.answer([["type": "text", "text": "Ok."]]) == nil && Brain.answer([["type": "text", "text": "Okay so it's Friday."]]) != nil && Brain.unfinishedSearch([["type": "server_tool_use", "id": "a"]]), "answer text")
        f("turn off the music", "site pause media"); ok(Live.offs.contains("turn off") && !Live.goodbyes.contains("turn off") && !Live.offs.contains("turn off the music"), "turn off phrases")
        ok(abs(Spend.cost("claude-opus-5-6", ["input_tokens": 1000, "output_tokens": 500, "cache_read_input_tokens": 10000, "server_tool_use": ["web_search_requests": 1]]) - 0.026) < 1e-9, "cost")
        ok(Live.settings.contains(Live.key("Open your settings.")), "settings phrase"); f("open settings", "open_app settings")
        func woken(_ s: String) -> String? { Listener.wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).flatMap { Range($0.range, in: s) }.map { String(s[$0.upperBound...]) } }
        ok(woken("Hey Alice, open YouTube") == "open YouTube" && woken("make a list") == nil && woken("hey travis open") == nil, "wake word"); live("hey alice turn off", 0, "turn off"); ok(Live.settings.contains("open alice settings") && Live.offs.contains("turn off alice"), "alice phrases")
        f("search amazon for wireless earbuds", "chrome open https://www.amazon.com/s?k=wireless%20earbuds"); f("find running shoes on ebay", "chrome open https://www.ebay.com/sch/i.html?_nkw=running%20shoes"); f("search for some socks", "chrome open https://www.amazon.com/s?k=socks", site: "amazon"); f("find the cheapest one", "claude", site: "amazon"); f("find my order on amazon", "claude")
        live("go to amazon and search for wireless earbuds", 2, ""); live("go to amazon and search wireless earbuds and click the first one", 2, "click the first one")
        ok(Safety.isPersonCheck("I'm not a robot") && Safety.isPersonCheck("I am a human") && !Safety.isPersonCheck("Add to Cart"), "person check"); ok(Live.didIt.contains("done"), "done phrase")
        func go(_ said: String, _ label: String, _ place: String = "", _ text: String = "", chat: Bool = false, on: Bool = true) -> Safety.Go { Safety.go(on: on, label: label, place: place, text: text, chat: chat, said: [said]) }
        ok(go("delete the hourly report service on Railway", "Delete service", "hourly-report (railway.com)") == .after(3) && go("delete it", "Delete", on: false) == .ask, "hands-free: delete")
        ok(go("tell the chat I'm late", "Send", "#general on Discord", "I'm late", chat: true) == .now && go("reply to Sam that Friday works", "Send", "sam@x.com", "Friday works") == .after(2) && go("tweet hello", "Post", "public post on X", "hello") == .after(2), "hands-free: send")
        ok(go("read my latest email", "Delete", "Inbox (mail.google.com)") == .ask && go("what does this email say", "Send", "x@y.com", "my keys") == .ask && go("summarize my inbox", "Forward") == .ask, "hands-free: a page can't ask")
        for t in ["read this post", "open the message from Sam", "what did he say", "read my texts", "check my mail", "is the sky clear", "don't delete it", "do not send that yet", "never post that"] { for l in ["Send", "Post", "Delete", "Clear"] { ok(go(t, l) == .ask, "hands-free: \(t) is not a yes to \(l)") } }
        for (t, l) in [("reply to Sam", "Send"), ("hey Alice, email Bob the file", "Send"), ("open the chat and say hi", "Send"), ("text my sister happy birthday", "Send"), ("get rid of that old post", "Delete"), ("clear my notifications", "Clear"), ("take it down", "Delete"), ("can you post this", "Post"), ("let the team know I'm late", "Send"), ("trash those emails", "Delete")] { ok(go(t, l) != .ask, "hands-free: \(t) is a yes to \(l)") }
        ok(Safety.act("Delete service") == "Delete" && Safety.act("253 reposts. Repost") == "Repost" && Safety.act("Send") == "Send" && Safety.act("Permanently erase disk") == "Erase", "button words")
        for l in ["Place order", "Pay now", "Buy", "Subscribe", "Transfer", "Authorize", "Approve", "Delete account", "Deactivate"] { ok(go("buy it, order it, delete my account, do everything", l) == .ask, "hands-free still asks: \(l)") }
        ok(go("submit it", "Submit", "Checkout (shop.com)") == .ask && go("send it", "Send", "", "4111 1111 1111 1111") == .ask, "hands-free: money by place and card")
        ok(go("delete the old one", "Continue") == .now && go("delete the old one", "") == .now && go("index my pages", "Submit") == .now && go("sign in to Railway", "Sign in") == .now, "hands-free: ordinary buttons")
        f("switch to my hex profile", "chrome profile hex"); f("open chrome with the pulse profile", "chrome profile pulse"); f("open chrome", "open_app chrome"); f("show my profile", "claude")
        let ps = ["Ann (Work)", "Work", "WorkNetwork", "Hex", "Bob (Ann)"]; ok(AX.pick("ann", ps) == 0 && AX.pick("work", ps) == 1 && AX.pick("work network", ps) == 2 && AX.pick("hecks", ps) == nil && AX.pick("bob", ps) == 4, "profile names")
        let st = Report.steps(["2026-12-24 10:00:00 heard \"play some drake\"", "2026-12-24 10:00:01 site site=youtube action=play query=drake", "2026-12-24 10:00:02 messages action=send person=Sam", "2026-12-24 10:00:03 failed: No contact named Sam", "2026-12-24 10:00:04 approved: Send to Sam"], said: false)
        ok(st == ["10:00:01 site site=youtube action=play", "10:00:02 messages action=send", "10:00:03 a step failed"], "report leaves out what was said: \(st)")
        for p in ["go on twitter", "hop on twitter", "get on twitter", "take me to twitter", "head over to twitter", "open up twitter"] { f(p, "chrome open twitter") }
        f("look up lofi on youtube", "site search lofi youtube"); f("search up lofi on youtube", "site search lofi youtube"); f("go on", "claude"); f("start talking", "claude")
        live("go on twitter and check my notifications", 2, ""); live("go on youtube and play hey jude", 2, ""); live("don't go on twitter", 0, "don't go on twitter")
        let fi = "com.apple.finder", ch = "com.google.Chrome"
        ok(!Safety.dragAsks(what: "photo.png", onto: ["Pictures"], from: fi, to: fi) && Safety.dragAsks(what: "photo.png", onto: ["Trash"], from: fi, to: fi) && Safety.dragAsks(what: "photo.png", onto: ["Message #general"], from: fi, to: ch), "drag: files")
        ok(!Safety.dragAsks(what: "", onto: [""], from: ch, to: ch) && Safety.dragAsks(what: "Slide to pay", onto: [""], from: ch, to: ch) && Safety.dragAsks(what: "x", onto: ["y"], from: nil, to: ch), "drag: in apps")
        ok(Safety.isPersonCheck("Slide to verify") && Safety.isPersonCheck("Drag the puzzle piece") && !Safety.isPersonCheck("Volume slider"), "slide puzzles go to the user")
        let dr = (try? Draw.strokes([["ellipse": ["x": 100, "y": 100, "rx": 50]], ["ellipse": ["x": 100, "y": 100, "rx": 30, "from": 20, "to": 160]], ["points": [[0, 0], [50, 40], [100, 0]]], ["points": [[0, 0], [100, 0], [100, 100]], "straight": true]], scale: 2) { CGPoint(x: $0 * 2, y: $1 * 2) }) ?? []
        ok(dr.count == 4 && dr[0].allSatisfy { abs(hypot($0.x - 200, $0.y - 200) - 100) < 0.5 } && dr[1].allSatisfy { $0.y > 200 } && dr[2].contains { hypot($0.x - 100, $0.y - 80) < 1 } && dr[3].contains { $0 == CGPoint(x: 200, y: 0) }, "draw shapes")
        ok(dr.allSatisfy { s in zip(s, s.dropFirst()).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 9 } } && (try? Draw.strokes([["points": []]], scale: 1) { CGPoint(x: $0, y: $1) }) == nil, "draw steps")
        ok(Updater.newer("2.10", than: "2.9") && Updater.newer("3.0", than: "2.9.1") && !Updater.newer("2.1", than: "2.1") && !Updater.newer("2.0", than: "2.1"), "version order")
        func rel(_ t: String, _ u: String) -> String? { Updater.parse(Data("{\"tag_name\":\"\(t)\",\"assets\":[{\"name\":\"Alice.dmg\",\"browser_download_url\":\"\(u)\"}]}".utf8))?.version }
        let gh = "https://github.com/FeineCapital/alice/releases/download/v2.2/Alice.dmg"; ok(rel("v2.2", gh) == "2.2" && rel("v2.2", "https://evil.example/Alice.dmg") == nil && rel("latest", gh) == nil, "release info")
        let keep = Memory.facts; Memory.facts = []
        f("remember that my sister's name is Anna", "remember my sister's name is Anna"); f("remember I like lofi and jazz", "remember I like lofi and jazz"); f("remember to call mom", "claude"); f("forget it", "claude"); f("what do you remember about me", "memory "); f("forget about my sister", "forget my sister"); f("do you remember when we met", "claude")
        live("remember that I like lofi and play it on YouTube", 1, "")
        try? Memory.add("my sister's name is Anna"); try? Memory.add("My sister's name is Anna."); try? Memory.add("I like lofi"); try? Memory.add("My dog is Rex"); try? Memory.add("My dog likes walks"); ok(Memory.facts.count == 4 && Memory.facts[0] == "My sister's name is Anna", "memory add: \(Memory.facts)")
        ok((try? Memory.add("my password is hunter2")) == nil && (try? Memory.add("my card is 4111 1111 1111 1111")) == nil && Memory.facts.count == 4, "memory keeps no secrets")
        try? Memory.drop("my sister"); ok(!Memory.facts.contains { $0.contains("Anna") } && (try? Memory.drop("my dog")) == nil && Memory.facts.count == 3, "memory forget")
        Memory.facts = ["\u{201C}The chat\u{201D} means #general in Lighthouse", "I like lofi when I work"]
        f("message the chat I'm running late", "claude", site: "discord"); f("play something I'd like", "claude", site: "youtube"); f("play my usual", "claude", site: "youtube"); f("forget about the chat", "forget the chat")
        f("play something just like this", "site play something just like this youtube", site: "youtube"); f("open YouTube", "chrome open youtube"); f("play the chatty song", "site play the chatty song youtube", site: "youtube")
        live("open YouTube and play something I'd like", 1, "play something I'd like")
        let w = MemoryWindow(); w.build(); w.reload(); try? Memory.add("My dog is Rex"); w.reload(); w.textDidChange(Notification(name: NSText.didChangeNotification)); ok(Memory.facts.count == 3 && Memory.facts.last == "My dog is Rex", "said while the window is open: \(Memory.facts)")
        Memory.facts = []; f("message them I'm running late", "site send discord I'm running late", site: "discord")
        ok(!Memory.clean("remember my password is hunter2").contains("hunter2") && Memory.clean("play hey jude") == "play hey jude", "secrets left out of reports")
        ok(!Memory.wasAsked(["never mind"]), "never mind"); ok(Memory.wasAsked(["remember that I hate ads"]) && !Memory.wasAsked(["read my latest email"]), "memory only when asked"); Memory.facts = keep
        func feed(_ l: [String]) -> (Reply, [Reply.Heard]) { var r = Reply(), h: [Reply.Heard] = []; for x in l { if let v = r.take(try! JSONSerialization.jsonObject(with: Data(x.utf8)) as! [String: Any]) { h.append(v) } }; return (r, h) }
        let (rp, hd) = feed(["{\"type\":\"message_start\",\"message\":{\"model\":\"m\",\"usage\":{\"input_tokens\":25,\"output_tokens\":1}}}",
            "{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"thinking\",\"thinking\":\"\",\"signature\":\"\"}}", "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"\"}}",
            "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"3 of 12 are in.\"}}", "{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"signature_delta\",\"signature\":\"abc\"}}", "{\"type\":\"content_block_stop\",\"index\":0}",
            "{\"type\":\"ping\"}", "{\"type\":\"content_block_start\",\"index\":1,\"content_block\":{\"type\":\"tool_use\",\"id\":\"t\",\"name\":\"page_act\",\"input\":{}}}",
            "{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\\\"ref\\\":\"}}", "{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\" 4}\"}}", "{\"type\":\"content_block_stop\",\"index\":1}",
            "{\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"tool_use\"},\"usage\":{\"output_tokens\":40}}", "{\"type\":\"message_stop\"}"])
        let rb = rp.whole["content"] as! [[String: Any]], ru = rp.whole["usage"] as! [String: Any]
        ok(rp.done && rb.count == 2 && rb[0]["thinking"] as? String == "3 of 12 are in." && rb[0]["signature"] as? String == "abc" && (rb[1]["input"] as? [String: Any])?["ref"] as? Int == 4 && rp.whole["stop_reason"] as? String == "tool_use" && ru["input_tokens"] as? Int == 25 && ru["output_tokens"] as? Int == 40, "reply put back together")
        ok(hd == [.note("3 of 12 are in."), .step], "reply words: \(hd)")
        let fb: [[String: Any]] = [["type": "thinking"], ["type": "text"], ["type": "tool_use", "id": "a"], ["type": "server_tool_use", "id": "b"], ["type": "server_tool_use", "id": "c"], ["type": "web_search_tool_result", "tool_use_id": "c"], ["type": "fallback"], ["type": "thinking"], ["type": "tool_use", "id": "d"]]
        ok(Reply.kept(fb).map { ($0["type"] as! String) + ($0["id"] as? String ?? "") } == ["text", "server_tool_usec", "web_search_tool_result", "fallback", "thinking", "tool_used"], "after a backup model steps in")
        ok(Reply.maybeOK("O") && Reply.maybeOK("ok") && !Reply.maybeOK("Okra") && !Reply.maybeOK("All done"), "bare ok stays hidden")
        let wd: (String, Int) -> CGFloat = { t, _ in CGFloat(t.count) }
        func lay(_ s: String, open: Bool = false) -> [String] { Lines.rows(s, open: open, most: 44, width: wd).map(\.text) }
        for full in ["All done. 12 pages sent to Google and one of them still needs a look.", "Tell me how you like things done and say \"remember.\"\nAnd flag it when I get something wrong so I can do it your way.", "It's 77 and clear.\nHigh 81, low 67.", "Supercalifragilisticexpialidocious words can be long and that is fine by me, really it is."] {
            var stable = true; for n in 1...full.count { let part = lay(String(full.prefix(n)), open: n < full.count).joined(separator: "\n"); if !lay(full).joined(separator: "\n").hasPrefix(part) { stable = false; print("jumps:", part) } }
            ok(stable, "typed words never jump: \(full)")
            let l = lay(full); ok(l.allSatisfy { $0.count <= 44 }, "fits"); if l.count > 1, let a = l.last, full.count > 60 { ok(a.count > 12, "no lone word: \(l)") }
        }
        ok(lay("One\n\n**Two**") == ["One", "Two"] && Lines.tidy("say \"remember.\" it's") == "say \u{201C}remember.\u{201D} it\u{2019}s", "tidy words")
        let bb = Bubble(); bb.type("All done.", more: true); bb.finish(); bb.type("All done. 12 pages sent to Google, and every one of them went through.", more: false); let st1 = bb.state; bb.finish(); let st2 = bb.state
        ok(st1.shown.hasPrefix("All done.") && st2.lines == 2 && st2.height > Pill.height, "typing carries on: \(st1) \(st2)"); bb.hide()
        // Whatever is saved comes before the quick meaning, in any situation
        for k in ["learned", "learnedFrom"] { UserDefaults.standard.removeObject(forKey: k) }
        for t in ["hey, if I tell you to open up my calendar, that means open up my Google Calendar, not my Apple Calendar", "when I say music I mean SoundCloud", "whenever I ask you to message the team, use Discord", "from now on open links in Chrome"] {
            ok(Fast.match(t)?.tool == "remember", "a rule for later: \(t) gave \(Fast.match(t)?.tool ?? "claude")"); live(t, 1, ""); ok(Memory.wasAsked([t]), "may be saved: \(t)")
        }
        f("if it rains tomorrow remind me", "claude"); f("when is my next meeting", "claude")
        f("remember when I tell you to check my calendar, only check my Google calendar", "remember when I tell you to check my calendar, only check my Google calendar"); f("remember if I say work, open Slack", "remember if I say work, open Slack"); f("remember when we met", "claude"); f("remember if it rains", "claude")
        func rule(_ facts: [String], _ asks: [String], _ fine: [String]) {
            Memory.facts = facts
            for t in asks { ok(Fast.match(t) == nil, "memory first: \(t) | \(facts[0])") }
            for t in fine { ok(Fast.match(t) != nil, "still instant: \(t) | \(facts[0])") }
        }
        rule(["When I tell you to check my calendar, only check my Google calendar"], ["open my calendar", "open up my calendar", "pull up the calendar", "open calendar", "go to my calendar"], ["open YouTube", "open Notes", "turn it up", "set a timer for ten minutes", "what's the weather"])
        rule(["If I say open notes, that means Notion, not Apple Notes"], ["open my notes", "open notes"], ["open my calendar", "open Discord", "mute"])
        rule(["My music is on SoundCloud, never YouTube"], ["open my music", "play some drake on youtube"], ["open my calendar", "volume 40"])
        rule(["Always open sites in my work profile"], ["open YouTube", "go on twitter and open gmail"], ["turn it down", "pause", "set a timer for five minutes"])
        rule(["The weather I care about is Boston"], ["what's the weather", "what's the weather tomorrow"], ["open my calendar", "how's my battery"])
        rule(["When I say work, open Slack and Notion"], ["open work"], ["open YouTube", "skip"])
        rule(["My dog is Rex"], [], ["open YouTube", "open my calendar", "next song", "what time is it"])
        Memory.facts = ["When I tell you to check my calendar, only check my Google calendar"]
        Memory.learn("Open my calendar.", "chrome", ["action": "open", "target": "https://calendar.google.com"])
        f("open my calendar", "chrome open https://calendar.google.com"); f("open calendar", "claude"); live("open my calendar and play some lofi", 1, "play some lofi")
        Memory.learn("message the calendar group hi", "site", ["site": "discord", "action": "send", "text": "hi"]); f("message the calendar group hi", "claude")
        try? Memory.add("My calendar is in Outlook now"); f("open my calendar", "claude")
        Memory.facts = []; f("open my calendar", "open_app calendar"); try? Memory.add("Remember: when I say home, I mean Google Home"); ok(Memory.facts == ["When I say home, I mean Google Home"], "saved cleanly: \(Memory.facts)"); Memory.facts = keep
        // The pill says what is going on
        for (t, w) in ["can you see my screen": "Looking", "go to YouTube and search lofi beats": "Searching", "open Notes and write a grocery list": "Writing", "open YouTube": "Opening", "open Discord and Spotify": "Opening", "search YouTube for lofi": "Searching", "look up flights to Miami": "Searching", "find me a good laptop": "Searching", "compare these two laptops": "Comparing", "index my pages on Google": "Indexing", "submit all of them": "Submitting", "translate this page": "Translating", "summarize this article": "Summarizing", "organize my desktop": "Organizing", "book a table for two": "Booking", "email Sam about Friday": "Writing", "who won the game last night": "Checking", "how do I change my wallpaper": "Checking", "run the report": "Running", "plan my week": "Planning", "download the invoice": "Downloading", "schedule a meeting for noon": "Scheduling", "fill out this form": "Filling it in", "add this to my cart": "Shopping", "hey Alice can you please rename this file": "Renaming", "copy this into my notes": "Copying", "draw a smiley face": "Drawing", "sort these by price": "Sorting", "my hair": "Working", "blorp the thing": "Working", "delete that file": "Removing", "tell Sam I'm late": "Writing", "watch this for me": "Looking"] { ok(Status.guess(t) == w, "status: \(t) gave \(Status.guess(t)), wanted \(w)") }
        ok(Status.word("chrome", ["action": "open", "target": "https://www.youtube.com/results?search_query=lofi"]) == "Searching" && Status.word("chrome", ["action": "open", "target": "youtube"]) == "Opening" && Status.word("page_read", ["wait_for": "x"]) == "Waiting" && Status.word("screenshot", [:]) == "Looking", "status of steps")
        let named = (try! JSONSerialization.jsonObject(with: Data(toolSchema.utf8)) as! [[String: Any]]).compactMap { $0["name"] as? String }.filter { !["fail", "hand_over"].contains($0) }
        for t in named { ok(["click", "open", "read", "search", "send", ""].contains { Status.word(t, ["action": $0]) != Status.plain }, "\(t) needs a status word") }
        for t in ["repost this tweet", "repost this on my Twitter", "retweet that", "Repost it", "can you repost the main tweet", "repost this post on X"] { f(t, "site repost x") }
        f("undo the repost", "site unrepost x"); f("like this tweet", "site like x"); f("like this", "site like x", site: "x"); f("like this song", "site like soundcloud"); f("repost what Sam said yesterday", "claude"); f("bookmark that post", "site bookmark x")
        ok(Safety.askedFor("253 reposts. Repost", said: ["repost this tweet"]) && !Safety.askedFor("Repost", said: ["read my mentions"]) && !Safety.askedFor("Delete", said: ["delete this"]) && !Safety.askedFor("Post", said: ["repost this"]) && !Safety.askedFor("Buy now", said: ["like this, buy it"]), "saying it is the yes")
        f("add to your memory that I like lofi", "remember I like lofi"); f("save this to your memory: the chat means general", "remember the chat means general"); f("put my sister's name is Anna in your memory", "remember my sister's name is Anna"); f("save this to memory", "claude")
        for t in ["add this to your memory", "from now on keep it short", "keep your messages short next time", "I want you to know that I hate ads", "don\u{2019}t forget I take the train"] { ok(Memory.wasAsked([t]), "asked to save: \(t)") }
        for t in ["Can you see me?", "how many fingers am I holding up", "look through Photo Booth and count my fingers", "how does my hair look", "what am I holding"] { ok(Eyes.wanted(t) == .me, "look at me: \(t)") }
        for t in ["what's on my screen", "can you read the screen", "what am I looking at"] { ok(Eyes.wanted(t) == .screen, "look at screen: \(t)") }
        for t in ["open Photo Booth", "how do I open Photo Booth", "look up standing desks", "see if Sam replied", "how does the weather look", "remind me to look at the camera deals", "play see me by the fray"] { ok(Eyes.wanted(t) == nil, "nothing to look at: \(t)") }
        for r in ["Send", "tweetButton", "Place order", "Reply", "Move to Trash", "Delete"] { ok(Safety.isRisky(r), "\(r) must need approval") }
        ok(Safety.looksLikeCard("4111 1111 1111 1111") && !Safety.looksLikeCard("call 4045551234"), "card check")
        ok(Fixer.refusal("Safety.swift", "a", "b") != nil && Fixer.refusal("Tools.swift", "try await confirm(", "") != nil && Fixer.refusal("Fast.swift", "a", "b") == nil && Fixer.refusal("../x.swift", "a", "b") != nil, "fix limits")
        ok(Live.isReport("that's a bug") && Live.isReport("report a bug it opened two tabs") && !Live.isReport("report the news") && Live.isFix("fix the bug", recent: false) && !Live.isFix("fix it", recent: false) && Live.isFix("fix it", recent: true), "bug phrases")
        print(bad == 0 ? "selftest ok" : "\(bad) failed")
        return bad == 0 ? 0 : 1
    }
    static func run(_ c: Controller) {
        let a = Array(CommandLine.arguments.dropFirst()), env = ProcessInfo.processInfo.environment
        autoAnswer = env["ANSWER"]
        if let n = env["ASK"].flatMap(Double.init) { Brain.askEvery = n }
        UserDefaults.standard.set(env["HANDS"] != nil, forKey: "handsFree")
        if let u = env["API"] { Brain.baseURL = URL(string: u)!; Brain.testKey = "test" }
        if let d = env["CHATDB"] { Messages.dbPath = d }
        switch a.first {
        case "fast":
            for l in a.dropFirst() { print(l, "=>", Fast.match(l).map { "\($0.tool) \($0.input.sorted { $0.key < $1.key })" } ?? "claude") }
            exit(0)
        case "decode":
            for t in ["hi", "Emoji 👋 test", String(repeating: "long ", count: 80)] { let d = NSArchiver.archivedData(withRootObject: NSAttributedString(string: t)); print(Messages.decode(d) == t) }
            exit(0)
        case "live":    // each argument is one sentence, fed word by word; "|" is a short breath
            var site: String?
            for l in a.dropFirst() {
                var live = Live(site: site), t: [String] = []
                print("\"\(l)\"")
                func out(_ c: [Fast.Call], _ when: String) { for x in c { print("   \(when): \(x.tool) \(x.input.sorted { $0.key < $1.key }.map { "\($0.value)" }.joined(separator: " "))") } }
                for w in l.components(separatedBy: " ") {
                    if w == "|" { out(live.feed(t.joined(separator: " "), stable: true), "breath after '\(t.last ?? "")'"); continue }
                    if w == "||" { out(live.feed(t.joined(separator: " "), stable: true, settled: true), "short pause after '\(t.last ?? "")'"); continue }
                    t.append(w); out(live.feed(t.joined(separator: " ")), "at '\(w)'")
                }
                let full = t.joined(separator: " ")
                if Live.dangling(full) { print("   waits longer") }
                out(live.feed(full, final: true), "end")
                if !live.rest.isEmpty { print("   claude: \(live.rest)") }
                site = live.site
            }
            exit(0)
        case "playing": print("chrome playing:", Mac.chromeIsPlaying(), "anything playing:", Mac.chromeIsPlaying(""), "accessibility:", AX.trusted(prompt: false)); exit(0)
        case "fix":
            c.setup(); Bugs.save("opened two tabs", sentence: "play drake")
            Task {
                let x = Fixer(), r = await x.work(c.brain)
                print("RESULT", r ?? "ready: \(x.ready!.summary) \(x.ready!.files.keys.sorted())")
                if x.ready != nil { try! x.install(); print("open reports left:", Bugs.open().count) }
                exit(0)
            }
        case "selftest": exit(selftest())
        case "card": print(a.dropFirst().map { Safety.looksLikeCard($0) }); exit(0)
        case "risky": print(a.dropFirst().map { "\($0)=\(Safety.isRisky($0))" }); exit(0)
        case "say":     // run whole instructions, one after another
            c.setup()
            var rest = Array(a.dropFirst())
            func next() { if rest.isEmpty { exit(0) }; let t = rest.removeFirst(); let s = Date(); done = { print("DONE", t, String(format: "%.2fs", Date().timeIntervalSince(s))); DispatchQueue.main.async { next() } }; c.heard(t) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["DELAY"] ?? "") ?? 0.3)) { next() }
        case "talk":    // a whole conversation, spoken word by word at a natural pace
            c.setup(); c.woke()
            Task {
                for (n, l) in a.dropFirst().enumerated() {
                    if l == "^J" { print("PRESS Control+J"); c.summon(); try? await Task.sleep(nanoseconds: 400_000_000); print("  -> state", c.state, "micOff", c.micOff); continue }
                    print("SAY \"\(l)\"")
                    var t: [String] = []
                    for w in l.components(separatedBy: " ") {
                        if w == "|" { c.spoken(n, t.joined(separator: " "), stable: true); try? await Task.sleep(nanoseconds: 300_000_000); continue }
                        t.append(w); c.spoken(n, t.joined(separator: " "), stable: false); try? await Task.sleep(nanoseconds: 60_000_000)
                    }
                    c.spokenEnd(n, t.joined(separator: " "))
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    print("  -> state", c.state, "micOff", c.micOff)
                }
                exit(0)
            }
        case "override":    // a new instruction replaces a running one, then stop ends a running one
            c.setup()
            func at(_ t: Double, _ f: @escaping @MainActor () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { f() } } }
            done = { print("DONE state", c.state) }
            at(0.3) { c.heard("slow first task") }
            at(1.0) { print("override"); c.heard("impossible thing") }
            at(2.0) { c.heard("slow second task") }
            at(2.6) { c.stop(); print("stopped, state", c.state) }
            at(3.2) { c.heard("please act") }
            at(4.2) { exit(0) }
        case "tool":    // name json
            c.setup()
            Task {
                try? await Task.sleep(nanoseconds: UInt64((Double(env["DELAY"] ?? "") ?? 0.3) * 1e9))
                var i = 1
                while i + 1 < a.count {
                    let s = Date()
                    do { let j = try JSONSerialization.jsonObject(with: Data(a[i + 1].utf8)) as! [String: Any]; print("RESULT", try await c.tools.run(a[i], j, reads: env["READS"] != nil)) } catch { print("ERROR", error.localizedDescription) }
                    print(String(format: "  %.2fs", Date().timeIntervalSince(s))); i += 2
                }
                exit(0)
            }
        case "icon":    // the menu bar logo, on a light and a dark bar, at real size and 6 times larger
            let o = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 760, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: o)
            for (k, dark) in [false, true].enumerated() {
                let y = CGFloat(k) * 150; (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(red: 0.55, green: 0.62, blue: 0.75, alpha: 1)).setFill(); NSRect(x: 0, y: y, width: 760, height: 150).fill()
                for (n, off) in [false, true].enumerated() {
                    var i = Style.menuIcon(off: off)
                    if off { let t = i; i = NSImage(size: t.size, flipped: false) { r in t.draw(in: r); (dark ? NSColor.white : NSColor.black).set(); r.fill(using: .sourceAtop); return true } }
                    i.draw(in: NSRect(x: 20 + CGFloat(n) * 370, y: y + 54, width: 42, height: 36)); i.draw(in: NSRect(x: 110 + CGFloat(n) * 370, y: y + 21, width: 126, height: 108))
                }
            }
            try! o.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1])); exit(0)
        case "line":    // the dot, large, in each state
            NSApp.appearance = NSAppearance(named: .darkAqua)
            let v = Slab(.paper, 0, NSRect(x: 0, y: 0, width: 1000, height: 220)), w = NSWindow(contentRect: v.frame, styleMask: [], backing: .buffered, defer: false); w.contentView = v
            for (i, l) in [(Mark.Look.listening, CGFloat(0)), (.listening, 0.5), (.listening, 1), (.working, 0), (.paused, 0)].enumerated() { let m = Mark(frame: NSRect(x: 20 + i * 200, y: 30, width: 160, height: 160)); m.look = l.0; m.level = l.1; v.addSubview(m) }
            snap(v, a[1]); exit(0)
        case "profiles":    // names and matching only, nothing is switched
            let all = AX.profiles(); print(all.map { $0.name + ($0.active ? " (in use)" : "") }, "window:", AX.chromeHasWindow())
            for s in a.dropFirst() { print(s, "->", AX.pick(s, all.map(\.name)).map { all[$0].name } ?? "none") }
            exit(0)
        case "verify":  // verify TRUSTED.app CANDIDATE.app VERSION CURRENT: would an update to CANDIDATE be accepted?
            guard let rq = Updater.requirement(of: URL(fileURLWithPath: a[1])) else { print("no signer to compare with"); exit(1) }
            do { try Updater.verify(URL(fileURLWithPath: a[2]), requirement: rq, version: a[3], over: a[4]); print("ACCEPTED") } catch { print("refused:", error.localizedDescription) }
            exit(0)
        case "pill":    // changes the pill many times, at every awkward moment, and checks nothing is ever left cut off
            Task {
                var bad = 0; var g = SystemRandomNumberGenerator()
                func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
                for i in 0..<36 {
                    c.pill.show(.listening); await pause(Double.random(in: 0...0.16, using: &g))
                    switch i % 4 {
                    case 0: c.pill.say("Mic off", off: true)
                    case 1: c.pill.show(.working); c.pill.now(["Setting a timer", "Looking", "Summarizing"].randomElement()!, start: true)
                    case 2: c.pill.hide(); c.pill.say("Reposted @someone_long")
                    default: c.pill.show(.paused); await pause(0.05); c.pill.say("Mic off", off: true)
                    }
                    await pause(0.75); if let t = c.pill.trouble { bad += 1; print("  ", i, t) }
                    c.pill.hide()
                }
                print("36 changes, wrong:", bad); exit(bad == 0 ? 0 : 1)
            }
        case "change":  // change REQUEST SECONDS WORDS: says something else while she is about to do it
            c.setup(); c.woke()
            Task { try? await Task.sleep(nanoseconds: 300_000_000); c.heard(a[1]); try? await Task.sleep(nanoseconds: UInt64(Double(a[2])! * 1e9)); print("SAYS", a[3]); c.spokenEnd(9, a[3]); try? await Task.sleep(nanoseconds: 4_500_000_000); print("END", c.state); exit(0) }
        case "window":  // takes the camera path on a harmless app: window BUNDLE-ID
            Task { let s = Date(); do { let d = try await c.tools.ax.camera(a[1]); try Data(base64Encoded: d)!.write(to: URL(fileURLWithPath: a[2])); print(String(format: "picture %d KB in %.1fs", d.count * 3 / 4096, Date().timeIntervalSince(s))) } catch { print("ERROR", error.localizedDescription) }; exit(0) }
        case "clicks":  // presses the mic switch many times and checks every press counts exactly once
            c.setup(); c.dash.build(); c.dash.refresh()
            var wrong = 0
            for i in 0..<200 { let was = c.micOff; c.dash.pressMic(); if i % 3 == 0 { c.dash.refresh() }; if c.micOff == was { wrong += 1 } }
            print("200 presses, wrong:", wrong); exit(wrong == 0 ? 0 : 1)
        case "welcome":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            let w = Welcome(c), v = w.build()
            for i in 0..<5 { w.turn(to: i); snap(v, "\(a[1])/w\(i).png") }
            w.turn(to: 0, scene: 1); snap(v, "\(a[1])/w5.png"); w.turn(to: 0, scene: 2); snap(v, "\(a[1])/w6.png"); exit(0)
        case "memory":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            snap(MemoryWindow().build(sample: "My sister\u{2019}s name is Anna\nI like lofi when I work\n\u{201C}The chat\u{201D} means #general in Lighthouse"), a[1]); exit(0)
        case "report":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            for l in ["heard \"play some drake\"", "site site=youtube action=play query=drake", "chrome action=open target=https://secret.example", "failed: No contact named Sam", "page_act action=click ref=4"] { Log.debug(l); _ = l }
            let r = Report(c); snap(r.build(sample: "I asked for a song and it opened two tabs."), a[1])
            Task { _ = await Report.post(try? JSONSerialization.data(withJSONObject: Report.body("Test @everyone", "Sam", Report.details(said: false)), options: [.sortedKeys]), to: Report.address!); exit(0) }
        case "dash":
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            Answers.home = nil; c.setup(); if let v = env["UPDATE"] { c.updater.pretend(v) }; let v = c.dash.build(); c.dash.refresh(); snap(v, a[1]); exit(0)
        case "ui":      // draws each look for screenshots
            NSApp.appearance = NSAppearance(named: a.count > 2 ? .darkAqua : .aqua)
            c.pill.view.window?.appearance = NSApp.appearance; c.bubble.paint(NSApp.appearance)
            c.pill.show(.listening); c.bubble.show("Send to Sam (+1 555 0100)\n\nRunning ten minutes late, see you soon.", ok: "Send")
            let looks: [Pill.Look] = [.listening, .working, .paused, .typing]
            func rest(_ s: Double = 0.35) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
            for (i, l) in looks.enumerated() { c.pill.show(l); rest(); snap(c.pill.view, "\(a[1])/pill\(i).png") }
            c.pill.hide(); c.pill.show(.working)
            for (i, w) in ["Looking", "Searching", "Clicking", "Setting a timer", "Indexing"].enumerated() { c.pill.now(w, start: true); if i == 3 { rest(0.07); snap(c.pill.view, "\(a[1])/mid.png") }; rest(); snap(c.pill.view, "\(a[1])/do\(i).png") }
            for (i, t) in ["Mic off", "Volume 40", "Timer set"].enumerated() { c.pill.show(.listening); c.pill.say(t, off: i == 0); snap(c.pill.view, "\(a[1])/say\(i).png") }
            snap(c.bubble.view!, "\(a[1])/bubble.png")
            for (i, t) in ["82% and charging.", "All done. 12 pages sent to Google.\nIt may take a few days to show up.", "They won 24 to 10.\nespn.com", "Tell me how you like things done and say \"remember.\"\nAnd flag it when I get something wrong so I can do it your way.", "It\u{2019}s 77\u{B0} and clear in Miami.\nHigh 81\u{B0}, low 67\u{B0}, 31% rain.", "What city are you in?"].enumerated() { c.bubble.fail(t); c.bubble.finish(); snap(c.bubble.view!, "\(a[1])/ans\(i).png") }
            c.bubble.type("3 of 12 are in.", more: false, soft: true); c.bubble.finish(); snap(c.bubble.view!, "\(a[1])/note.png")
            exit(0)
        default: print("usage"); exit(1)
        }
    }
}
#endif
