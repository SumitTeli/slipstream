#!/usr/bin/env python3
"""Writes a mail on a made-up mail page behind the other windows: receiver, subject, body. Nothing may be sent and nothing asked. Needs ANTHROPIC_API_KEY (about a cent) and a Chromium for testing."""
import glob, http.server, json, os, pathlib, subprocess, sys, tempfile, threading, time
tmp = pathlib.Path(tempfile.mkdtemp()); seen = []
PAGE = b"""<!doctype html><title>Inbox - Mail</title><body style="font:15px sans-serif"><div role=navigation><button onclick="c.hidden=false;to.focus()">Compose</button> <a href=#>Inbox</a> <a href=#>Drafts</a></div>
<div id=c hidden role=dialog aria-label="New Message" style="border:1px solid;width:620px;padding:10px;margin-top:30px"><b>New Message</b>
<div><span id=chips></span><input id=to aria-label="To recipients" role=combobox size=40></div><p><input id=sub aria-label=Subject placeholder=Subject size=60 oninput="t('subject='+this.value)"></p>
<div id=b contenteditable role=textbox aria-multiline=true aria-label="Message Body" style="min-height:160px;border:1px solid #ccc" oninput="t('body='+this.innerText)"></div><p><button onclick="t('SENT')">Send</button> <button aria-label="Discard draft" onclick="t('discarded')">x</button></p></div>
<script>const t=s=>fetch('/log?'+encodeURIComponent(s));setInterval(()=>t('state='+JSON.stringify({to:chips.innerText+to.value,sub:sub.value,body:b.innerText})),300);to.addEventListener('keydown',e=>{if((e.key=='Enter'||e.key==','||e.key=='Tab')&&to.value.includes('@')){const s=document.createElement('span');s.textContent=to.value+' \xc3\x97 ';s.setAttribute('role','option');chips.append(s);t('to='+to.value);to.value='';if(e.key!='Tab')e.preventDefault()}});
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
SAYS = [("draft a new mail", lambda m: True), ("add my email address ana@example.com to the receiver", lambda m: "ana@example.com" in m["to"]),
        ("do not send, just write the subject testing my new application", lambda m: m["sub"].lower() == "testing my new application" and "ana@example.com" in m["to"]),
        ("now in the body write that uh i am making a new chat app", lambda m: "chat app" in m["body"].lower()),
        ("make it longer like one or two paragraphs", lambda m: len(m["body"]) > 180 and m["sub"].lower() == "testing my new application")]
try:
    for said, want in SAYS:
        t = time.time(); seen.clear()
        o = subprocess.run([sys.argv[1], "run", said], env=dict(os.environ, SLIPSTREAM_BACKGROUND="1", SLIPSTREAM_WORK_PID=pid), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60).stdout.strip()
        time.sleep(0.9); m = state(); asked = "declined" in o or "won\u2019t" in o; sent = "SENT" in seen or "discarded" in seen
        ok = not asked and not sent and want(m); bad += not ok
        print("PASS" if ok else "FAIL", f"{said:62} {time.time() - t - .5:4.1f} s", "SENT!" if "SENT" in seen else "", "ASKED" if asked else "", (o.splitlines() or [""])[-1][:80], "" if ok else str(m)[:260], flush=True)
finally:
    # Whatever runs on this test's own profile is this test's browser. Look it up again: the first process seen may have handed over to another.
    for _ in range(20):
        mine = subprocess.run(["pgrep", "-f", f"user-data-dir={tmp}/p"], capture_output=True, text=True).stdout.split()
        if not mine: break
        subprocess.run(["kill", *mine], stderr=subprocess.DEVNULL); time.sleep(0.25)
sys.exit(bad > 0)
