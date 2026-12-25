import time
"""Local test server: a fake message page and a scripted Claude. Usage: server.py PORT"""
import http.server, json, sys
PAGE = """<title>Chat with Sam</title><h1>Sam</h1><p>Hi there</p>
<form id=l><input name=user><input type=password name=password></form>
<input type=search placeholder="Search" id=s onkeydown="if(event.key=='Enter')document.title='searched '+this.value">
<div contenteditable=true role=textbox aria-label="Message Sam" id=c style="height:40px" onkeydown="if(event.key=='Enter')send()"></div>
<button id=b onclick="send()">Send</button><button onclick="document.title='liked'">Like</button><button onclick="document.title='icon'">&nbsp;</button>
<script>window.sent=[];function send(){sent.push(c.innerText);document.title='SENT '+c.innerText;c.innerText=''}</script>"""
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
        for i, b in enumerate(j["content"]):
            t = b["type"]; k = {"text": "text", "thinking": "thinking"}.get(t)
            ev({"type": "content_block_start", "index": i, "content_block": {**b, **({k: ""} if k else {"input": {}}), **({"signature": ""} if t == "thinking" else {})}})
            for n in range(0, len(b[k]) if k else 0, 6): ev({"type": "content_block_delta", "index": i, "delta": {"type": k + "_delta", k: b[k][n:n + 6]}}); time.sleep(0.03)
            if t == "thinking": ev({"type": "content_block_delta", "index": i, "delta": {"type": "signature_delta", "signature": b["signature"]}})
            if t == "tool_use":
                for n in range(0, len(json.dumps(b["input"])), 9): ev({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(b["input"])[n:n + 9]}})
            ev({"type": "content_block_stop", "index": i})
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
        if s.path == "/service": return s.out(200, "text/html", b"""<title>hourly-report</title><h1>hourly-report</h1><button onclick="box.hidden=false">Delete service</button><div id=box hidden role=dialog><p>Are you sure?</p><button onclick="document.title='GONE';document.body.innerHTML='<p>Service deleted</p>'">Delete</button></div><button onclick="document.title='PAID'">Pay now</button>""")
        if s.path == "/slow": return s.out(200, "text/html", b"<title>Slow</title><p id=t>Checking the page</p><script>setTimeout(()=>t.textContent='Indexing requested',3000)</script>")
        if s.path == "/canvas": return s.out(200, "text/html", canvas.encode())
        s.out(200, "text/html", (check if s.path == "/check" else shop % "Results: earbuds one, earbuds two" if s.path == "/results" else shop % "Welcome" if s.path == "/shop" else PAGE).encode())
    def do_POST(s):
        r = json.loads(s.rfile.read(int(s.headers["Content-Length"]))); m = r["messages"]
        assert s.headers["x-api-key"] and s.headers["anthropic-version"] == "2026-10-21"
        # every tool_use must be answered in the next user message
        for a, b in zip(m, m[1:]):
            if a["role"] == "assistant":
                need = {c["id"] for c in a["content"] if c["type"] == "tool_use"}; have = {c.get("tool_use_id") for c in b["content"]}
                if not need <= have: print("BAD HISTORY", need - have, flush=True)
        last = m[-1]["content"]; txt = next((c["text"] for c in last if c["type"] == "text"), None)
        print("REQ", len(m), txt.split("\n\n[")[0] if txt else "tool_result: " + str(last[-1]["content"])[:300], flush=True)
        if r["tools"][0]["name"] == "propose_fix":
            n = len(m) // 2
            e = [{"file": "Safety.swift", "old": "enum Safety", "new": "enum Safety2"}, {"file": "Fast.swift", "old": "enum Fast {", "new": "enum Fast { let"}, {"file": "Fast.swift", "old": "enum Fast {", "new": "enum Fast {  // fixed"}][n]
            return s.out(200, "application/json", json.dumps(tool("propose_fix", {"can_fix": True, "summary": "Test fix.", "edits": [e]}, "f%d" % n)).encode())
        if txt and "asked you to remember" in txt: print("  MEMORY SENT:", txt.split("asked you to remember:")[1].strip()[:200], flush=True)
        c = last[-1].get("content"); print("  GOT", [x["type"] for x in c] if isinstance(c, list) else "words only", time.strftime("%X"), flush=True)
        if txt and txt.startswith("tap "): x, y = txt.split()[1:3]; return s.out(200, "application/json", json.dumps(tool("click_at", {"x": int(x), "y": int(y), "label": "Card"}, "k1")).encode())
        if txt and txt.startswith("window keys"): return s.out(200, "application/json", json.dumps(tool("app_read", {"app": "Finder"}, "w1")).encode())
        if not txt and last[-1]["tool_use_id"] == "w1" and not last[-1].get("is_error"): return s.out(200, "application/json", json.dumps(tool("app_act", {"action": "key", "text": "escape"}, "w2")).encode())
        if txt and "slow" in txt: time.sleep(3)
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
        elif not txt and last[-1]["tool_use_id"] == "d1": j = tool("page_act", {"action": "click", "ref": 1}, "d2")
        elif not txt and last[-1]["tool_use_id"] == "d2" and "Stop here" not in str(last[-1]["content"]): j = tool("page_act", {"action": "click", "ref": 2}, "d3")
        elif not txt and last[-1]["tool_use_id"] == "d3": j = say("All done. hourly-report is deleted.")
        elif txt and "pay for it" in txt.lower(): j = tool("page_act", {"action": "click", "ref": 2}, "d4")
        elif txt and "drop once" in txt:
            H.drops = getattr(H, "drops", 0) + 1; j = say("This one made it through."); j["drop"] = H.drops == 1
        if r.get("stream"): return s.live(j)
        s.out(200, "application/json", json.dumps(j).encode())
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
