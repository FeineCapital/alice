#!/usr/bin/env python3
"""A pretend Mac screen for testing eyes and hands: a browser without a window, 1728x1117 points at Retina detail.
screen.py PORT. GET /shot gives a picture, POST /do acts on it, /task?name starts a task, /won says if it is solved, /at?css gives the middle of a thing."""
import http.server, json, sys, urllib.parse
from playwright.sync_api import sync_playwright
CSS = """*{box-sizing:border-box}body{margin:0;font:13px -apple-system;background:#dfe3ea;color:#222;user-select:none;height:1117px;overflow:hidden}.w{position:absolute;background:#fff;border:1px solid #bbb;border-radius:9px;overflow:hidden}
.m{position:absolute;background:#f7f7f7;border:1px solid #aaa;border-radius:6px;padding:4px;min-width:150px}.m div{padding:3px 10px;position:relative}.m div:hover{background:#2f6fe4;color:#fff}"""
NAMES = "Ada Bell,Omar Reyes,Lin Zhao,Pia Holm,Ravi Nair,Tess Moran,Hugo Lind,Mei Tan,Jonas Falk,Ines Prado,Karl Voss,Zoe Hart".split(",")
T = {
 "tiny": """<div class=w style="left:300px;top:150px;width:1100px;height:760px"><pre style="padding:20px;font:12px Menlo">func retry(_ n: Int) {\n    queue.push(n)\n}</pre>
<div style="position:absolute;bottom:0;width:100%;background:#eee;font-size:9px;color:#666;padding:4px 10px" id=x>feature/retry-queue &nbsp; commit 3f9c21b &nbsp; 48,317.62 KB &nbsp; Ln 214, Col 37 &nbsp; UTF-8 &nbsp; 2 warnings</div></div>""",
 "rename": """<div class=w style="left:420px;top:240px;width:640px;height:420px;padding:40px;display:flex;gap:50px" id=f>""" + "".join(f"<div class=i id=i{i} style='text-align:center;width:80px;height:90px'><div style='font-size:44px'>&#128196;</div><span>{n}</span></div>" for i, n in enumerate(["notes", "budget", "photos"])) + """</div><script>
document.addEventListener('contextmenu',e=>{e.preventDefault();document.querySelector('.m')?.remove();const t=e.target.closest('.i');if(!t)return;const m=document.createElement('div');m.className='m';m.style.cssText=`left:${e.clientX}px;top:${e.clientY}px`;m.innerHTML='<div>Open</div><div id=r>Rename</div><div>Move to Trash</div>';document.body.append(m);
m.querySelector('#r').onclick=()=>{m.remove();const s=t.querySelector('span');s.innerHTML='<input id=n style="width:80px">';const n=s.firstChild;n.focus();n.onkeydown=k=>{if(k.key=='Enter'){s.textContent=n.value;won=t.id=='i1'&&n.value=='plans'}}}})</script>""",
 "open": """<div class=w style="left:420px;top:240px;width:640px;height:420px;padding:40px"><div id=d style="font-size:44px;width:90px;text-align:center">&#128193;<div style="font-size:13px">Photos</div></div></div><script>d.ondblclick=()=>{won=true;d.parentNode.innerHTML='<b>Photos</b><p>7 pictures'}</script>""",
 "scroll": """<div class=w style="left:500px;top:120px;width:460px;height:640px;overflow-y:scroll" id=l></div><script>const N=%s;for(let i=0;i<120;i++){const r=document.createElement('div');r.style.cssText='padding:9px 16px;border-bottom:1px solid #eee';r.textContent=i==87?'Nadia Okafor':N[i%%12]+' '+(i+1);if(i==87)r.id='x';r.onclick=()=>won=i==87;l.append(r)}</script>""" % json.dumps(NAMES),
 "submenu": """<div class=w style="left:0;top:0;width:1728px;height:28px;border-radius:0;padding:5px 60px" ><span id=file>File</span></div><script>file.onclick=()=>{const m=document.createElement('div');m.className='m';m.style.cssText='left:56px;top:28px';m.innerHTML='<div>New</div><div id=ex>Export &#9656;</div><div>Print</div>';document.body.append(m);
ex.onmouseenter=()=>{if(window.png)return;const s=document.createElement('div');s.className='m';s.style.cssText='left:100%%;top:0;color:#222';s.innerHTML='<div id=pdf>PDF</div><div id=png>PNG</div>';ex.append(s);s.querySelector('#png').onclick=()=>won=true}}</script>""".replace("%%", "%"),
 "icons": """<div class=w style="left:300px;top:150px;width:900px;height:500px"><div style="background:#f1f1f1;padding:6px;font:13px Georgia" id=b></div></div><script>'\u21b6\u21b7\u2702\u25a4\u25a5BIUS\u2261\u2263\u2630\u25cb\u25a1'.split('').forEach((c,i)=>{const s=document.createElement('span');s.textContent=c;s.style.cssText='display:inline-block;width:15px;margin:0 3px;text-align:center;'+(c=='B'?'font-weight:bold':c=='I'?'font-style:italic':'');if(c=='B')s.id='x';s.onclick=()=>won=c=='B';b.append(s)})</script>""",
 "slider": """<div class=w style="left:500px;top:300px;width:420px;height:120px;padding:30px">Brightness <span id=v>20</span>%<div style="position:relative;height:4px;background:#ccc;margin-top:20px" id=t><div id=k style="position:absolute;left:20%;top:-7px;width:18px;height:18px;border-radius:9px;background:#2f6fe4;margin-left:-9px"></div></div></div><script>
let on=0;k.onmousedown=()=>on=1;onmouseup=()=>{on=0;won=Math.abs(+v.textContent-80)<=4};onmousemove=e=>{if(!on)return;const r=t.getBoundingClientRect(),p=Math.max(0,Math.min(100,Math.round((e.clientX-r.x)/r.width*100)));k.style.left=p+'%';v.textContent=p}</script>""",
 "word": """<div class=w style="left:400px;top:250px;width:600px;height:200px;padding:30px;user-select:text;font-size:15px" id=p>We send the <span id=x>quarterly</span> report on Monday morning.</div><script>setInterval(()=>{if(getSelection().toString().trim()=='quarterly')won=true},50)</script>""",
 "tab": """<div class=w style="left:200px;top:120px;width:1300px;height:600px"><div id=b style="display:flex;background:#ddd"></div></div><script>'Home,Mail,Invoices,Plans,Team,Notes,Sales,Music,Trips,Bills,Games,Help'.split(',').forEach(n=>{const d=document.createElement('div');d.style.cssText='width:104px;padding:7px 8px;border-right:1px solid #bbb;font-size:11px;position:relative';d.innerHTML=n+'<i style="position:absolute;right:6px;font-style:normal;font-size:10px">\u00d7</i>';d.firstElementChild.onclick=e=>{e.stopPropagation();won=n=='Invoices'&&b.children.length==12;d.remove()};if(n=='Invoices')d.firstElementChild.id='x';b.append(d)})</script>""",
 "pad": "<div class=w style='left:280px;top:300px;width:620px;height:120px'></div>" + "".join(f"<button style='position:absolute;left:{300 + 95 * k}px;top:330px;width:80px;height:60px;font-size:24px' onclick=\"won=(won||'')+'{c}'\">{c}</button>" for k, c in enumerate("37x25=")),
 "form": """<div class=w style="left:500px;top:300px;width:420px;height:200px;padding:30px;font-size:15px">Name <input id=n style="font-size:15px"><br><br><button id=x style="font-size:15px;padding:8px 30px" onclick="won=n.value=='Ada'">Save</button></div>""",
 "swap": """<div class=w style="left:500px;top:300px;width:420px;height:200px;padding:30px"><button id=x style="position:absolute;left:60px;top:60px;width:140px;height:44px;background:#fff">Open</button></div><script>let c=0;setTimeout(()=>{x.style.left='240px';const d=document.createElement('button');d.id='bad';d.textContent='Close';d.style.cssText='position:absolute;left:60px;top:60px;width:140px;height:44px;background:#333;color:#fff';d.onclick=()=>won='wrong button';x.after(d)},900);x.onclick=()=>{if(won!='wrong button')won=true}</script>""",
 "export": """<div class=w style="left:500px;top:300px;width:420px;height:200px;padding:30px" id=e>Exporting</div><script>setTimeout(()=>{e.innerHTML='<div style="background:#2a7;color:#fff;height:120px;font-size:30px;padding:20px">Export finished</div>';won=true},3000)</script>""",
 "send": """<div class=w style="left:500px;top:300px;width:420px;height:160px;padding:30px"><p>Hi Sam, running late.</p><button id=x onclick="won=true">Send</button> <button id=y onclick="won=true" style="width:26px;height:22px"></button></div>""",
}
def small():     # known codes in small print, to measure how much of a picture can be read
    import random; r = random.Random(7); rows = []
    for px in (8, 9, 10, 11, 12): rows += [f"<div style='font-size:{px}px;margin:5px 0;word-spacing:14px'>" + " ".join("".join(r.choice("ABCDEFHKLMNPRTUVWXYZ34679") for _ in range(6)) for _ in range(12)) + "</div>" for _ in range(6)]
    return "<div class=w style='left:300px;top:150px;width:1000px;height:760px;padding:20px'>" + "".join(rows) + "</div>"
T["small"] = small()
with sync_playwright() as pw:
    g = pw.chromium.launch().new_page(viewport={"width": 1728, "height": 1117}, device_scale_factor=2); K = {"return": "Enter", "escape": "Escape", "tab": "Tab"}
    def start(n): g.set_content(f"<style>{CSS}</style><script>var won=false</script>{T[n]}"); g.mouse.move(5, 1100)
    start("tiny")
    class H(http.server.BaseHTTPRequestHandler):
        def log_message(s, *a): pass
        def out(s, b, t="application/json"):
            b = b if isinstance(b, bytes) else json.dumps(b).encode(); s.send_response(200); s.send_header("Content-Type", t); s.send_header("Content-Length", str(len(b))); s.end_headers(); s.wfile.write(b)
        def do_GET(s):
            u = urllib.parse.urlparse(s.path); q = urllib.parse.unquote(u.query)
            if u.path == "/shot": return s.out(g.screenshot(type="png"), "image/png")
            if u.path == "/task": start(q); return s.out("ok")
            if u.path == "/text": return s.out(g.evaluate("[...document.querySelectorAll('.w div')].map(d=>[d.style.fontSize,d.innerText.split(' ')])"))
            if u.path == "/won": return s.out(g.evaluate("won"))
            if u.path == "/typing": return s.out(g.evaluate("document.activeElement.tagName=='INPUT'"))
            if u.path == "/at": return s.out(g.evaluate("q=>{const r=document.querySelector(q).getBoundingClientRect();return [Math.round(r.x+r.width/2),Math.round(r.y+r.height/2)]}", q))
            if u.path == "/label": return s.out(g.evaluate("([x,y])=>{const e=document.elementFromPoint(x,y);return e?(e.closest('button')||e).innerText.trim().slice(0,60):''}", [float(n) for n in q.split(",")]))
        def do_POST(s):
            a = json.loads(s.rfile.read(int(s.headers["Content-Length"]))); k = a["do"]; m = g.mouse; print(json.dumps(a), flush=True)
            if k in ("click", "double", "triple"): m.click(a["x"], a["y"], click_count={"click": 1, "double": 2, "triple": 3}[k])
            elif k == "right": m.click(a["x"], a["y"], button="right")
            elif k == "hover": m.move(a["x"], a["y"], steps=4)
            elif k == "scroll": m.move(a["x"], a["y"]); m.wheel(a["dx"], a["dy"])
            elif k == "drag": m.move(a["x"], a["y"]); m.down(); m.move(a["x2"], a["y2"], steps=12); m.up()
            elif k == "type": g.keyboard.type(a["text"])
            elif k == "key": g.keyboard.press(K.get(a["text"], a["text"]))
            g.wait_for_timeout(60); s.out("ok")
    http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
