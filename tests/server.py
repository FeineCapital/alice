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
    def do_HEAD(s): s.send_response(405); s.send_header("Content-Length", "0"); s.end_headers()
    def do_GET(s):
        shop = "<title>Shop</title><h1>Shop</h1><p>%s</p><a href=/check>Earbuds</a> <button onclick=\"document.body.append('Added to your list')\">Pick</button>"
        check = "<title>One moment</title><p>Check the box to continue</p><label><input type=checkbox id=box onchange=\"setTimeout(()=>location='/results',300)\"> I am a human</label>"
        canvas = """<title>Sketch</title><body style="margin:0;background:#fff"><button onclick="c.dataset.pressed=1">Clear</button><br><canvas id=c width=480 height=300 style="border:1px solid #ccc"></canvas><script>
window.P=[];let g=c.getContext('2d'),d=0,n=0;g.lineWidth=2;c.onpointerdown=e=>{d=1;n++;g.beginPath();g.moveTo(e.offsetX,e.offsetY)};c.onpointermove=e=>{if(d){for(const q of e.getCoalescedEvents()){g.lineTo(q.offsetX,q.offsetY);P.push([q.offsetX,q.offsetY])}g.stroke()}};onpointerup=()=>{d=0;c.dataset.p=JSON.stringify(P)}</script>"""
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
        if txt and "bad key" in txt: return s.out(401, "application/json", b'{"error":{"message":"no"}}')
        if txt and "act" in txt: j = tool("page_read", {}, "t1")
        elif txt and "send hi" in txt: j = tool("page_act", {"action": "type", "ref": 4, "text": "hi sam", "approved": {"to": "x", "text": "hi sam"}}, "t2")
        elif not txt and last[-1]["tool_use_id"] == "t2": j = tool("page_act", {"action": "click", "ref": 5, "approved": {"to": "x", "text": "hi sam"}}, "t3")
        elif txt and "impossible" in txt: j = tool("fail", {"reason": "I can't do that one."}, "t4")
        elif txt and txt.startswith("how are you"): j = {"stop_reason": "end_turn", "content": [{"type": "text", "text": "Doing great. What do you need?"}]}
        else: j = {"stop_reason": "end_turn", "content": [{"type": "text", "text": "ok"}]}
        s.out(200, "application/json", json.dumps(j).encode())
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
