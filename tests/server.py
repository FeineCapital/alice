import time
"""Local test server: a fake message page and a scripted Claude. Usage: server.py PORT"""
import hashlib, http.server, json, sys
def sign(r, n):     # what a thinking block is tied to: the instructions, the tools and everything before it
    return "sig" + hashlib.sha256(json.dumps([r["system"], r["tools"], r["messages"][:n]], sort_keys=True).encode()).hexdigest()[:24]
PAGE = """<title>Chat with Sam</title><h1>Sam</h1><p>Hi there</p>
<form id=l><input name=user><input type=password name=password></form>
<input type=search placeholder="Search" id=s onkeydown="if(event.key=='Enter')document.title='searched '+this.value">
<div contenteditable=true role=textbox aria-label="Message Sam" id=c style="height:40px" onkeydown="if(event.key=='Enter')send()"></div>
<button id=b onclick="send()">Send</button><button onclick="document.title='liked'">Like</button><button onclick="document.title='icon'">&nbsp;</button>
<script>window.sent=[];function send(){sent.push(c.innerText);document.title='SENT '+c.innerText;c.innerText=''}</script>"""
LOOK, AT = ("screenshot", {}), lambda x, y, l, **k: ("click_at", {"x": x, "y": y, "label": l, **k})
PLANS = {"fill in the form": [[LOOK], [AT(650, 342, "Name"), ("app_act", {"action": "type", "text": "Ada"}), AT(588, 395, "Save")]],     # three steps from one picture
         "press open": [[LOOK], [AT(630, 382, "Open"), AT(630, 382, "Open")], [AT(810, 382, "Open")]],      # the button moves while Claude thinks
         "tell me when it's exported": [[LOOK], [("screenshot", {"wait": 30})]],
         "click the empty desk": [[LOOK], [AT(200, 900, "desk")]],
         # 37 x 25 = 925 in the real Calculator, which may stay hidden: open -g -j -a Calculator
         "multiply key by key": [[("app_read", {"app": "Calculator"})], [("app_act", {"action": "click", "ref": r}) for r in (15, 5, 8, 14, 10, 20)]],
         "multiply in one go": [[("app_read", {"app": "Calculator"})], [("app_act", {"action": "click", "refs": [15, 5, 8, 14, 10, 20]})]],
         "press a missing key": [[("app_read", {"app": "Calculator"})], [("app_act", {"action": "click", "refs": [2, 15, 99, 5]}), ("app_act", {"action": "click", "ref": 5})]],
         "fire up the good stuff": [[("open_app", {"name": "Finder"})]],      # one step, so the next time it runs without Claude
         # with the picture that came along (1280 wide), so no look first, and "ok" in front when that is all of it
         "fill it in right away": [[("text", "ok"), AT(481, 253, "Name"), ("app_act", {"action": "type", "text": "Ada"}), AT(436, 293, "Save")]],
         "fill it in the old way": [[LOOK], [AT(650, 342, "Name"), ("app_act", {"action": "type", "text": "Ada"}), AT(588, 395, "Save")]],
         "click something broken": [[("text", "ok"), AT(5000, 5000, "Nowhere")]],
         "click send right away": [[("text", "ok"), AT(411, 287, "Send")]],
         "send it to sam": [[LOOK], [AT(556, 390, "Send"), ("app_act", {"action": "type", "text": "more"}), AT(556, 390, "Send")]],      # a no has to stop the rest
         "guess the menu": [[LOOK], [AT(72, 14, "File"), AT(120, 45, "New")]]}      # the second spot is covered by the menu the first one opens
KEYS = lambda t: [AT(340 + 95 * "37x25=".index(c), 360, c) for c in t]
READ = [LOOK]
# What can go wrong while steps already run. All of them have to end at 37x25= on the keypad, with nothing pressed twice.
SEEN, HOW = set(), {"slow writer": {"gap": 0.3}, "stop halfway": {"gap": 0.6}, "line drops": {"gap": 0.3, "cut": 2}, "drops mid step": {"gap": 0.3, "cut": 3.5}, "overloaded": {"gap": 0.3, "over": 2}, "drops before a step": {"cut": 0.5, "once": 1},
    "overloaded at once": {"over": 0, "once": 1}, "too long": {"gap": 0.3, "end": 2, "why": "max_tokens"}, "backup takes over": {"gap": 0.3}, "refused halfway": {"gap": 0.3, "end": 2, "why": "refusal"}, "send then drop": {"gap": 0.5, "cut": 1}, "page send drops": {"gap": 0.5, "cut": 1}, "send then refuse": {"gap": 0.5, "end": 1, "why": "refusal"}}
PLANS.update({"stop halfway": [READ, KEYS("37x25=")], "slow writer": [READ, KEYS("37x25=")], "line drops": [READ, KEYS("37x25="), KEYS("25=")], "drops mid step": [READ, KEYS("37x25="), KEYS("25=")], "overloaded": [READ, KEYS("37x25="), KEYS("25=")],
    "drops before a step": [READ, KEYS("37x25=")], "overloaded at once": [READ, KEYS("37x25=")], "too long": [READ, KEYS("37x25="), KEYS("25=")],
    "backup takes over": [READ, KEYS("37x") + [("fallback", {})] + KEYS("37x25="), KEYS("25=")], "refused halfway": [READ, KEYS("37x25=")],
    "page send drops": [[("page_read", {})], [("page_act", {"action": "type", "ref": 4, "text": "hi sam"}), ("page_act", {"action": "click", "ref": 5})], [("page_read", {})]],
    "send then drop": [[LOOK], [AT(700, 360, "Hi Sam"), AT(556, 390, "Send"), AT(700, 360, "Hi Sam")]], "send then refuse": [[LOOK], [AT(700, 360, "Hi Sam"), AT(556, 390, "Send"), AT(700, 360, "Hi Sam")]]})
CHAOS = len(sys.argv) > 2
# small talk: how long she thinks, and what she says
TALK = {"I just got a new bike and a free 30 day gym pass": (0.5, "A bike and a gym pass, somebody has plans! Where is the first ride going?"), "what should I cook for eight people tomorrow": (2.6, "Chili. One big pot, nobody complains, and it gets better overnight."),
        "to the beach": (0.2, "Perfect, take the long way."), 
        "check my messages": (0.2, "ok"), "search elon musk's account on x": (0.2, "ok"), "I just got a promotion": (0.2, "No way, congrats! What is the new job?"), "it starts on monday": (0.2, "Then this weekend is a party."),
        "my day was long": (0.4, "Sounds like a couch kind of evening."), "tell me something about the moon": (1.6, "It drifts away from us by about an inch and a half every year. Rude, honestly.")}
import random
def tool(n, i, id): return {"stop_reason": "tool_use", "content": [{"type": "thinking", "thinking": "", "signature": "x"}, {"type": "tool_use", "id": id, "name": n, "input": i}]}
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(s, *a): pass
    def out(s, code, ct, b): s.send_response(code); s.send_header("Content-Type", ct); s.send_header("Content-Length", str(len(b))); s.end_headers(); s.wfile.write(b)
    def live(s, j):
        """Sends a reply the way Claude streams it: a few characters at a time."""
        s.send_response(200); s.send_header("Content-Type", "text/event-stream; charset=utf-8"); s.send_header("Transfer-Encoding", "chunked"); s.end_headers()
        def ev(d): b = ("event: %s\ndata: %s\n\n" % (d["type"], json.dumps(d))).encode(); s.wfile.write(b"%x\r\n%s\r\n" % (len(b), b)); s.wfile.flush()
        ev({"type": "message_start", "message": {"type": "message", "role": "assistant", "model": "test", "content": [], "usage": {"input_tokens": 10, "output_tokens": 1}}}); ev({"type": "ping"})
        for b in j["content"]:
            if b["type"] == "thinking": b["signature"] = s.sig
        if j["content"][0]["type"] != "thinking": j = {**j, "content": [{"type": "thinking", "thinking": "", "signature": s.sig}] + j["content"], **{k: j[k] + 1 for k in ("cut", "over", "end") if k in j}}
        for i, b in enumerate(j["content"]):
            if i and j.get("gap"): time.sleep(j["gap"])
            t = b["type"]; k = {"text": "text", "thinking": "thinking"}.get(t)
            ev({"type": "content_block_start", "index": i, "content_block": {**b, **({k: ""} if k else {} if t.endswith("_result") else {"input": {}}), **({"signature": ""} if t == "thinking" else {})}})
            for n in range(0, len(b[k]) if k else 0, 6): ev({"type": "content_block_delta", "index": i, "delta": {"type": k + "_delta", k: b[k][n:n + 6]}}); time.sleep(0.03)
            if t == "thinking": ev({"type": "content_block_delta", "index": i, "delta": {"type": "signature_delta", "signature": b["signature"]}})
            if t in ("tool_use", "server_tool_use"):
                for n in range(0, len(json.dumps(b["input"])), 9): ev({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(b["input"])[n:n + 9]}})
            if j.get("cut") == i + 0.5: s.wfile.flush(); s.close_connection = True; s.connection.close(); return      # in the middle of a step
            ev({"type": "content_block_stop", "index": i})
            if j.get("cut") == i: s.wfile.flush(); s.close_connection = True; s.connection.close(); return
            if j.get("over") == i: ev({"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}}); s.wfile.write(b"0\r\n\r\n"); return
            if j.get("end") == i: j = {**j, "stop_reason": j["why"]}; break
        if j.get("drop"): s.wfile.write(b"0\r\n\r\n"); s.close_connection = True; return
        ev({"type": "message_delta", "delta": {"stop_reason": j["stop_reason"]}, "usage": {"output_tokens": 20}}); ev({"type": "message_stop"}); s.wfile.write(b"0\r\n\r\n"); s.wfile.flush()
    def do_HEAD(s): s.send_response(405); s.send_header("Content-Length", "0"); s.end_headers()
    def do_GET(s):
        shop = "<title>Shop</title><h1>Shop</h1><p>%s</p><a href=/check>Earbuds</a> <button onclick=\"document.body.append('Added to your list')\">Pick</button>"
        check = "<title>One moment</title><p>Check the box to continue</p><label><input type=checkbox id=box onchange=\"setTimeout(()=>location='/results',300)\"> I am a human</label>"
        canvas = """<title>Sketch</title><body style="margin:0;background:#fff"><button onclick="c.dataset.pressed=1">Clear</button><br><canvas id=c width=480 height=300 style="border:1px solid #ccc"></canvas><script>
window.P=[];let g=c.getContext('2d'),d=0,n=0;g.lineWidth=2;c.onpointerdown=e=>{d=1;n++;g.beginPath();g.moveTo(e.offsetX,e.offsetY)};c.onpointermove=e=>{if(d){for(const q of e.getCoalescedEvents()){g.lineTo(q.offsetX,q.offsetY);P.push([q.offsetX,q.offsetY])}g.stroke()}};onpointerup=()=>{d=0;c.dataset.p=JSON.stringify(P)}</script>"""
        if s.path == "/home" or "/status/" in s.path:
            card = lambda h, n, t: "<article style='height:300px;border:1px solid'><a href='/%s/status/%s'><time>1h</time></a> <b>@%s</b><div lang=en>%s</div><button aria-label='12 replies. Reply'>r</button><button class=rp aria-label='253 reposts. Repost'>rp</button><button class=lk aria-label='9 Likes. Like'>lk</button><button class=bm aria-label='Bookmark'>bm</button></article>" % (h, n, h, t)
            return s.out(200, "text/html", ("<title>X</title>" + card("first", "111", "one") + card("second", "222", "two") + card("third", "333", "three") + """<div style="height:1500px"></div><div id=menu style="position:fixed;top:0"></div><p id=state style="position:fixed;bottom:0;right:0"></p><script>window.did=[];let tip=0;scrollTo(0,140);setInterval(()=>state.textContent="scrolled "+Math.round(scrollY)+", label "+(tip?"SHOWING":"hidden"),50);
document.querySelectorAll("button").forEach(b=>{b.onmouseover=b.onfocus=()=>tip=1;b.onmouseout=b.onblur=()=>tip=0});
document.querySelectorAll('.lk,.bm').forEach(b=>b.onclick=()=>{const l=b.className=='lk'?['9 Likes. Like','10 Likes. Liked']:['Bookmark','Bookmarked'];b.setAttribute('aria-label',b.getAttribute('aria-label')==l[0]?l[1]:l[0]);did.push(b.className)});
document.querySelectorAll('.rp').forEach(b=>b.onclick=()=>{const u=/Reposted$/.test(b.getAttribute('aria-label'));setTimeout(()=>{menu.innerHTML='<div role=menuitem>'+(u?'Undo repost':'Repost')+'</div><div role=menuitem>Quote</div>';menu.firstChild.onclick=()=>{menu.innerHTML='';setTimeout(()=>b.focus(),60);b.setAttribute('aria-label',u?'253 reposts. Repost':'254 reposts. Reposted');did.push('rp')}},250)})</script>""").encode())
        if s.path.startswith("/typed"): import urllib.parse; print("TYPED", urllib.parse.unquote(s.path[7:]), flush=True); return s.out(200, "text/plain", b"")
        if s.path.startswith("/type"): return s.out(200, "text/html", ("""<title>Stand-in chat</title><style>body{font:16px system-ui;margin:0;height:100vh;display:flex;flex-direction:column;justify-content:space-between}#b{border:1px solid #999;border-radius:12px;margin:20px;padding:12px;min-height:60px;width:600px;font:inherit}</style><h2>Chat</h2>
<input placeholder="Search"><p id=sent></p>""" + ('<div id=b contenteditable role=textbox aria-label="Write a message"></div>' if "ce" in s.path else '<textarea id=b aria-label="Write a message"></textarea>') + """<script>let q=Promise.resolve(),t0=0;const v=()=>b.value??b.innerText,log=x=>{const t=performance.now();t0||(t0=t);const u='/typed?'+((t-t0)/1000).toFixed(2)+' '+encodeURIComponent(x);q=q.then(()=>fetch(u))};
b.addEventListener('input',()=>log(v()));b.addEventListener('keydown',e=>{if(e.key=='Enter'){e.preventDefault();log('SENT '+v());sent.textContent=v();b.value!==undefined?b.value='':b.innerText=''}})</script>""").encode())
        if s.path == "/service": return s.out(200, "text/html", b"""<title>hourly-report</title><h1>hourly-report</h1><button onclick="box.hidden=false">Delete service</button><div id=box hidden role=dialog><p>Are you sure?</p><button onclick="document.title='GONE';document.body.innerHTML='<p>Service deleted</p>'">Delete</button></div><button onclick="document.title='PAID'">Pay now</button>""")
        if s.path == "/slow": return s.out(200, "text/html", b"<title>Slow</title><p id=t>Checking the page</p><script>setTimeout(()=>t.textContent='Indexing requested',3000)</script>")
        if s.path == "/canvas": return s.out(200, "text/html", canvas.encode())
        s.out(200, "text/html", (check if s.path == "/check" else shop % "Results: earbuds one, earbuds two" if s.path == "/results" else shop % "Welcome" if s.path == "/shop" else PAGE).encode())
    def do_POST(s):
        r = json.loads(s.rfile.read(int(s.headers["Content-Length"]))); m = r["messages"]
        if "private memory" in str(r["system"])[:200]:      # the note taker
            said = m[0]["content"].split("They just said:\n")[1]; print("NOTE TAKER GOT", said.replace("\n", " | "), flush=True)
            w = {"add": [], "change": [], "drop": []}
            if "gym pass" in said: w["add"] = [{"text": "Got a free 30-day gym pass with a new bike.", "until": "+30"}]
            if "moved to Friday" in said: w["change"] = [{"id": 1, "text": "Dinner with Sam is on Friday.", "until": "+3"}]
            return s.out(200, "application/json", json.dumps({"stop_reason": "end_turn", "content": [{"type": "text", "text": json.dumps(w)}], "usage": {"input_tokens": 9, "output_tokens": 9}}).encode())
        assert s.headers["x-api-key"] and s.headers["anthropic-version"] == "2026-10-21"
        # every tool_use must be answered in the next user message
        for a, b in zip(m, m[1:]):
            if a["role"] == "assistant":
                need = {c["id"] for c in a["content"] if c["type"] == "tool_use"}; have = {c.get("tool_use_id") for c in b["content"]}
                if not need <= have: print("BAD HISTORY", need - have, flush=True)
        # as strict as the real one: a thinking block only counts in the conversation it was written in
        for i, a in enumerate(m):
            if i == 0 and a["role"] != "user": print("BAD FIRST", a["role"], flush=True)
            if not a["content"]: print("BAD EMPTY", i, flush=True)
            for c in a["content"] if isinstance(a["content"], list) else []:
                if c["type"] == "thinking" and c["signature"].startswith("sig") and c["signature"] != sign(r, i):
                    print("BAD THINKING", i, "of", len(m), flush=True)
                    return s.out(400, "application/json", json.dumps({"error": {"message": "messages.%d.content.0: Invalid `signature` in `thinking` block. The block is bound to a different conversation." % i}}).encode())
        # a web search that was started next to other steps runs once their results come back, and only when nothing else comes with them
        found = {c.get("tool_use_id") for a in m for c in a["content"] if isinstance(a["content"], list) and c["type"] == "web_search_tool_result"}; s.waiting = []
        for i, a in enumerate(m):
            for c in a["content"] if isinstance(a["content"], list) else []:
                if c["type"] != "server_tool_use" or c["id"] in found: continue
                if i == len(m) - 1 or i == len(m) - 2 and any(x["type"] == "tool_use" for x in a["content"]) and not any(x["type"] != "tool_result" for x in m[i + 1]["content"]): s.waiting.append(c["id"]); continue
                print("BAD SEARCH", i, "of", len(m), flush=True)
                return s.out(400, "application/json", json.dumps({"error": {"message": "messages.%d: `web_search` tool use with id `%s` was found without a corresponding `web_search_tool_result` block" % (i, c["id"])}}).encode())
        if CHAOS and len(m) > 2 and random.random() < 0.06:      # anything else it might not like about a conversation
            print("ODD", flush=True); return s.out(400, "application/json", b'{"error":{"message":"messages.1: something it can not read"}}')
        s.sig = sign(r, len(m))
        last = m[-1]["content"]; told = [c for c in last if c["type"] == "tool_result"]
        if told: print("  NOTE", *[c["text"] for c in last if c["type"] == "text"], flush=True) if len(told) < len(last) else None; last = told      # words after the results are for Claude, not a new request
        txt = next((c["text"] for c in last if c["type"] == "text"), None)
        print("REQ", len(m), txt.split("\n\n[")[0] if txt else "tool_result: " + str(last[-1]["content"])[:300], flush=True)
        print("  MODEL", r["model"].split("-")[1], flush=True)
        if txt and "\n\n[" in txt: print("  TOLD ABOUT:", txt.split("\n\n[")[1][:330].rstrip("]"), flush=True)
        if r["tools"][0]["name"] == "propose_fix":
            n = len(m) // 2
            e = [{"file": "Safety.swift", "old": "enum Safety", "new": "enum Safety2"}, {"file": "Fast.swift", "old": "enum Fast {", "new": "enum Fast { let"}, {"file": "Fast.swift", "old": "enum Fast {", "new": "enum Fast {  // fixed"}][n]
            return s.out(200, "application/json", json.dumps(tool("propose_fix", {"can_fix": True, "summary": "Test fix.", "edits": [e]}, "f%d" % n)).encode())
        for c in last:
            if c["type"] == "text" and c["text"].startswith(("[The page", "[The window", "[Their screen")): print("  CAME ALONG:", c["text"][:70], flush=True)
            if c["type"] == "image": print("  CAME ALONG: picture, %d KB" % (len(c["source"]["data"]) * 3 // 4096), flush=True)
        txt = next((c["text"] for c in last if c["type"] == "text" and not c["text"].startswith(("[The page", "[The window", "[Their screen"))), None) if any(c["type"] == "text" and c["text"].startswith(("[The page", "[The window", "[Their screen")) for c in last) else txt
        more = " ".join(c["text"] for c in last if c["type"] == "text")
        for k, w in (("asked you to remember:", "MEMORY"), ("Your own notes about them", "NOTES"), ("[Coming up:", "COMING UP"), ("conversation so far today", "EARLIER"), ("it was handled right away:", "MEANWHILE")):
            if k in more: print("  %s SENT:" % w, more.split(k)[1].strip()[:260].replace("\n", " / "), flush=True)
        c = last[-1].get("content"); print("  GOT", [x["type"] for x in c] if isinstance(c, list) else "words only", time.strftime("%X"), flush=True)
        if txt and txt.startswith("tap "): x, y = txt.split()[1:3]; return s.out(200, "application/json", json.dumps(tool("click_at", {"x": int(x), "y": int(y), "label": "Card"}, "k1")).encode())
        if txt and txt.startswith("window keys"): return s.out(200, "application/json", json.dumps(tool("app_read", {"app": "Finder"}, "w1")).encode())
        if not txt and last[-1]["tool_use_id"] == "w1" and not last[-1].get("is_error"): return s.out(200, "application/json", json.dumps(tool("app_act", {"action": "key", "text": "escape"}, "w2")).encode())
        if txt and "slow" in txt: time.sleep(3)
        if txt and txt.split("\n")[0] in TALK: d, words = TALK[txt.split("\n")[0]]; time.sleep(d); return s.live({"stop_reason": "end_turn", "content": [{"type": "text", "text": words}]})
        if CHAOS: time.sleep(random.uniform(0, 0.9))
        if txt and "no notes" in txt and "thinking" in r: return s.out(400, "application/json", b'{"error":{"message":"thinking.display: updates is not available"}}')
        if txt and "bad key" in txt: return s.out(401, "application/json", b'{"error":{"message":"no"}}')
        if txt and "act" in txt: j = tool("page_read", {}, "t1")
        elif txt and "send hi" in txt: j = tool("page_act", {"action": "type", "ref": 4, "text": "hi sam", "approved": {"to": "x", "text": "hi sam"}}, "t2")
        elif not txt and last[-1]["tool_use_id"] == "t2": j = tool("page_act", {"action": "click", "ref": 5, "approved": {"to": "x", "text": "hi sam"}}, "t3")
        elif txt and "impossible" in txt: j = tool("fail", {"reason": "I can't do that one."}, "t4")
        elif txt and txt.startswith("how are you"): j = {"stop_reason": "end_turn", "content": [{"type": "text", "text": "Doing great. What do you need?"}]}
        else: j = {"stop_reason": "end_turn", "content": [{"type": "text", "text": "ok"}]}
        say = lambda t: {"stop_reason": "end_turn", "content": [{"type": "text", "text": t}]}
        if txt and "index my pages" in txt: j = {"stop_reason": "tool_use", "content": [{"type": "text", "text": "Opening Search Console."}, {"type": "tool_use", "id": "p1", "name": "mac_info", "input": {"what": "time"}}]}
        elif not txt and last[-1]["tool_use_id"] == "p1": time.sleep(1.2); j = {"stop_reason": "tool_use", "content": [{"type": "thinking", "thinking": "3 of 12 are in.", "signature": "sig"}, {"type": "tool_use", "id": "p2", "name": "mac_info", "input": {"what": "date"}}]}
        elif not txt and last[-1]["tool_use_id"] == "p2": time.sleep(1.2); j = say("All done. 12 pages sent to Google.\nIt may take a few days to show up.")
        elif txt and "long job" in txt or not txt and last[-1]["tool_use_id"].startswith("L"):
            n = 0 if txt else int(last[-1]["tool_use_id"][1:]); j = say("All done. %d steps." % n) if n == 45 else {"stop_reason": "tool_use", "content": [{"type": "tool_use", "id": "L%d" % (n + 1), "name": "mac_info", "input": {"what": "date"}}]}
        elif txt and txt.lower().startswith("open my calendar"): j = {"stop_reason": "tool_use", "content": [{"type": "tool_use", "id": "c1", "name": "chrome", "input": {"action": "open", "target": "http://127.0.0.1:8899/home"}}]}
        elif txt and ("delete the hourly report" in txt.lower() or "check this page" in txt.lower()): j = {"stop_reason": "tool_use", "content": [{"type": "tool_use", "id": "d1", "name": "page_read", "input": {}}]}
        elif txt and ("sam" in txt.lower() and "for real" in txt.lower() or "read the chat" in txt.lower()): j = tool("page_read", {}, "s1")      # writes to Sam in the page and presses Send
        elif not txt and last[-1]["tool_use_id"] == "s1":
            t = str(last[-1]["content"]); print("  PAGE", t[:600], flush=True); import re; n = lambda w: int(re.search(r"\[?(\d+)\]?[^\n\\]*" + w, t).group(1)); H.sendref = n("Send"); j = tool("page_act", {"action": "type", "ref": n("Message Sam"), "text": "Running ten minutes late, sorry about that."}, "s2")
        elif not txt and last[-1]["tool_use_id"] == "s2": j = tool("page_act", {"action": "click", "ref": H.sendref}, "s3")
        elif not txt and last[-1]["tool_use_id"] == "s3": print("  AFTER SEND", str(last[-1]["content"])[:160], flush=True); j = say("Done.")
        elif not txt and last[-1]["tool_use_id"] == "d1": j = tool("page_act", {"action": "click", "ref": 1}, "d2")
        elif not txt and last[-1]["tool_use_id"] == "d2" and "Stop here" not in str(last[-1]["content"]): j = tool("page_act", {"action": "click", "ref": 2}, "d3")
        elif not txt and last[-1]["tool_use_id"] == "d3": j = say("All done. hourly-report is deleted.")
        elif txt and "pay for it" in txt.lower(): j = tool("page_act", {"action": "click", "ref": 2}, "d4")
        elif txt and txt.split("\n")[0].lower() in PLANS or not txt and last[-1]["tool_use_id"].startswith("plan"):
            name, n = (txt.split("\n")[0].lower(), 0) if txt else (last[-1]["tool_use_id"].split("|")[1], int(last[-1]["tool_use_id"].split("|")[2]) + 1)
            if n == 1: time.sleep(1.2)      # Claude thinks for a moment
            for c in last if not txt else []: x = c["content"]; print("  TOLD", (x if isinstance(x, str) else " ".join(b.get("text", "<picture>") for b in x))[:110], flush=True)
            steps = PLANS[name]
            if name in HOW and "send" not in name and n > 1:      # reads what is done, like Claude does, and presses only what is left
                all = [b for x in m for b in (x["content"] if isinstance(x["content"], list) else []) if b["type"] == "tool_result"]; words = [c["content"] if isinstance(c["content"], str) else c["content"][0].get("text", "") for c in all]
                n0 = sum(w.startswith("Clicked") for w in words) + max([w.count("click_at") for w in words if "already done" in w] or [0]); steps = steps[:n] + ([KEYS("37x25="[n0:])] if n0 < 6 else [])
            how = HOW.get(name, {}) if n == 1 and not (HOW.get(name, {}).get("once") and name in SEEN) else {}; SEEN.add(name) if n == 1 else None
            j = say("ok") if n >= len(steps) else {**how, "stop_reason": "tool_use", "content": [{"type": "text", "text": i} if t == "text" else {"type": "tool_use", "id": "plan|%s|%d|%d" % (name, n, k), "name": t, "input": i} if t != "fallback" else {"type": "fallback", "from": {"model": "a"}, "to": {"model": "b"}} for k, (t, i) in enumerate(steps[n])]}
        elif txt and "rename the budget" in txt.lower(): j = tool("screenshot", {}, "n0")      # on the pretend screen
        elif not txt and last[-1]["tool_use_id"].startswith("n"):
            n = int(last[-1]["tool_use_id"][1:]); q = [("click_at", {"x": 631, "y": 326, "how": "right", "label": "budget"}), ("zoom", {"x": 600, "y": 300, "to_x": 800, "to_y": 420}), ("click_at", {"x": 706, "y": 363, "label": "Rename"}), ("app_act", {"action": "type", "text": "plans"}), ("app_act", {"action": "key", "text": "return"})]
            j = tool(q[n][0], q[n][1], "n%d" % (n + 1)) if n < len(q) else say("ok")
        elif txt and "drop once" in txt:
            H.drops = getattr(H, "drops", 0) + 1; j = say("This one made it through."); j["drop"] = H.drops == 1
        if CHAOS and any(c["type"] == "tool_use" for c in j["content"]) and random.random() < 0.5:
            k = random.choice([1, len(j["content"])]); j = {**j, "content": j["content"][:k] + [{"type": "server_tool_use", "id": "srv%d" % random.randrange(10 ** 9), "name": "web_search", "input": {"query": "dinner"}}] + j["content"][k:]}
        if s.waiting: j = {**j, "content": [{"type": "web_search_tool_result", "tool_use_id": w, "content": []} for w in s.waiting] + j["content"]}; print("SEARCHED", len(s.waiting), flush=True)
        if r.get("stream"): return s.live(j)
        s.out(200, "application/json", json.dumps(j).encode())
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
