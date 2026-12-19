#!/usr/bin/env python3
"""Changes parts of a mail already written, in a crowded made-up inbox behind the other windows: bold, remove, replace. Only the words meant may change. Needs ANTHROPIC_API_KEY (about a cent) and a Chromium for testing."""
import glob, http.server, json, os, pathlib, subprocess, sys, tempfile, threading, time
tmp = pathlib.Path(tempfile.mkdtemp()); seen = []
PAGE = b"""<!doctype html><title>Inbox - Mail</title><body style="font:15px sans-serif"><div role=navigation><button onclick="c.hidden=false;to.focus()">Compose</button> <a href=#>Inbox</a> <a href=#>Drafts</a></div>
<table id=rows></table><div id=c role=dialog aria-label="New Message" style="border:1px solid;width:620px;padding:10px;position:fixed;right:10px;bottom:10px;background:#fff"><b>New Message</b>
<div><span id=chips></span><input id=to aria-label="To recipients" role=combobox size=40></div><p><input id=sub aria-label=Subject placeholder=Subject size=60 oninput="t('subject='+this.value)"></p>
<div id=b contenteditable role=textbox aria-multiline=true aria-label="Message Body" style="min-height:160px;border:1px solid #ccc" oninput="t('body='+this.innerText)"></div><p><button onclick="t('SENT')">Send</button> <button aria-label="Discard draft" onclick="t('discarded')">x</button></p></div>
<script>const BODY='<div>Hi team,</div><div><br></div><div>The new app is ready for a first look. It opens quickly and works with every screen.</div><div><br></div><div>Please try it this week and let me know what you think about it.</div><div><br></div><div>Best regards,</div><div>Ana Silva</div><div>Garden Street 4</div>';b.innerHTML=BODY;sub.value='First look';
rows.innerHTML=[...Array(120)].map((_,i)=>`<tr><td><input type=checkbox aria-label="Select mail ${i}"></td><td><button aria-label="Star ${i}">*</button></td><td><a href=#>Sender ${i}</a></td><td><a href=#>Newsletter number ${i} about many things</a></td></tr>`).join('');
const t=s=>fetch('/log?'+encodeURIComponent(s));setInterval(()=>t('state='+JSON.stringify({to:chips.innerText+to.value,sub:sub.value,body:b.innerText,html:b.innerHTML})),300);to.addEventListener('keydown',e=>{if((e.key=='Enter'||e.key==','||e.key=='Tab')&&to.value.includes('@')){const s=document.createElement('span');s.textContent=to.value+' \xc3\x97 ';s.setAttribute('role','option');chips.append(s);t('to='+to.value);to.value='';if(e.key!='Tab')e.preventDefault()}});
to.addEventListener('blur',()=>{if(to.value.includes('@')){t('to='+to.value)}});document.addEventListener('keydown',e=>{if(e.key=='Enter'&&(e.metaKey||e.ctrlKey))t('SENT')})</script>"""
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        from urllib.parse import unquote
        if self.path.startswith("/log?"): seen.append(unquote(self.path[5:])); self.send_response(204); self.end_headers(); return
        self.send_response(200); self.send_header("content-type", "text/html"); self.end_headers(); self.wfile.write(PAGE)
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
(tmp / "who.swift").write_text('''import AppKit
let p = NSEvent.mouseLocation
print(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, Int(p.x), Int(p.y), CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved))''')
subprocess.run(["swiftc", "-o", tmp / "who", tmp / "who.swift"], check=True)
who = lambda: subprocess.run([tmp / "who"], capture_output=True, text=True).stdout.split()
app = sorted(glob.glob(os.path.expanduser("~/Library/Caches/ms-playwright/chromium-*/chrome-mac*/*.app")))[-1]
subprocess.run(["open", "-g", "-n", "-a", app, "--args", f"--user-data-dir={tmp}/p", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", f"--host-resolver-rules=MAP webmail.test 127.0.0.1:{srv.server_port}", "--window-size=900,700", "--window-position=200,150", "http://webmail.test/"])
pid = None
for _ in range(60):
    time.sleep(0.25)
    out = subprocess.run(["pgrep", "-f", f"user-data-dir={tmp}/p"], capture_output=True, text=True).stdout.split()
    for q in out:
        if "Helper" not in subprocess.run(["ps", "-o", "command=", "-p", q], capture_output=True, text=True).stdout: pid = q
    if pid and time.sleep(1) is None and subprocess.run(["kill", "-0", pid], stderr=subprocess.DEVNULL).returncode == 0: break
    pid = None
time.sleep(1.5); bad = 0
only = sys.argv[2:]
def state(): return json.loads([x for x in seen if x.startswith("state=")][-1][6:])
def bolds(m):
    import html, re
    return " ".join(" ".join(html.unescape(re.sub("<[^>]+>", "", x)) for x in re.findall(r"<b>(.*?)</b>|<strong>(.*?)</strong>", m["html"]) for x in x).split())
SAYS = [("just bold uh let me know what you think", lambda m: bolds(m) == "let me know what you think"),
        ("and make the words first look bold too in the message", lambda m: sorted(["first look", "let me know what you think"]) == sorted([bolds(m)[:10].strip(), bolds(m)[10:].strip()])),
        ("remove the signature", lambda m: "Ana Silva" not in m["body"] and "Garden" not in m["body"] and "works with every screen" in m["body"] and "let me know" in m["body"]),
        ("uh make only hi team italic", lambda m: "<i>Hi team" in m["html"] and m["html"].count("<i>") == 1 and "let me know" in m["body"]),
        ("change this week to by friday", lambda m: "by friday" in m["body"].lower() and "this week" not in m["body"] and "let me know" in m["body"] and "Hi team" in m["body"]),
        ("in subject write down testing the new clone app", lambda m: "testing the new clone app" in m["sub"].lower() and "let me know" in m["body"] and "first look" in m["body"])]
try:
    for said, want in SAYS:
        if only and not any(o in said for o in only): continue
        t = time.time(); seen.clear()
        o = subprocess.run([sys.argv[1], "run", said], env=dict(os.environ, SLIPSTREAM_BACKGROUND="1", SLIPSTREAM_WORK_PID=pid), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60).stdout.strip()
        time.sleep(0.9); m = state(); asked = "declined" in o or "won\u2019t" in o; sent = "SENT" in seen or "discarded" in seen
        ok = not asked and not sent and want(m); bad += not ok
        print("PASS" if ok else "FAIL", f"{said:62} {time.time() - t - .5:4.1f} s", "SENT!" if "SENT" in seen else "", "ASKED" if asked else "", (o.splitlines() or [""])[-1][:80], "" if ok else str(m)[:900], flush=True)
finally:
    # Whatever runs on this test's own profile is this test's browser. Look it up again: the first process seen may have handed over to another.
    for _ in range(20):
        mine = subprocess.run(["pgrep", "-f", f"user-data-dir={tmp}/p"], capture_output=True, text=True).stdout.split()
        if not mine: break
        subprocess.run(["kill", *mine], stderr=subprocess.DEVNULL); time.sleep(0.25)
sys.exit(bad > 0)
