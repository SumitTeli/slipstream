#!/usr/bin/env python3
"""The real agent works in a test browser that stays behind the other windows. Checks the page got done and that
the person's pointer and front app were left alone. Needs ANTHROPIC_API_KEY (about a cent) and a Chromium for testing."""
import glob, http.server, json, os, pathlib, subprocess, sys, tempfile, threading, time
tmp = pathlib.Path(tempfile.mkdtemp()); seen = []
PAGE = b"""<!doctype html><title>Desk</title><body style="font:16px sans-serif;height:2600px"><h1>Order desk</h1>
<p><label>Name <input id=n oninput="t('name='+this.value)"></label></p><p><label>Message<br><textarea id=m rows=3 cols=40 oninput="t('msg='+this.value)"></textarea></label></p>
<button onclick="t('blue')" style="background:#2563eb;color:#fff;padding:12px 24px">Start</button> <span role=button tabindex=0 onclick="t('div')" style="background:#16a34a;color:#fff;padding:12px 24px">Green box</span>
<p><label><input type=checkbox onchange="t('tick='+this.checked)"> Gift wrap</label></p>
<div role=button tabindex=0 aria-haspopup=listbox id=b onclick="l.hidden=!l.hidden" style="border:1px solid;width:220px;padding:8px">Size: small</div><div role=listbox id=l hidden></div>
<canvas id=c width=300 height=120 style="border:1px solid;margin-top:12px" onclick="t('canvas')"></canvas>
<script>const t=s=>fetch('/log?'+encodeURIComponent(s));for(const s of['small','medium','large']){const d=document.createElement('div');d.setAttribute('role','option');d.textContent=s;d.onclick=()=>{b.textContent='Size: '+s;l.hidden=true;t('size='+s)};l.append(d)}
addEventListener('scroll',()=>t('scroll'),{passive:true});const x=c.getContext('2d');x.fillStyle='#dc2626';x.beginPath();x.arc(150,60,30,0,7);x.fill()</script>"""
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
subprocess.run(["open", "-g", "-n", "-a", app, "--args", f"--user-data-dir={tmp}/p", "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--window-size=900,700", "--window-position=200,150", f"http://127.0.0.1:{srv.server_port}/"])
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
try:
    for said, want in [("press start", "blue"), ("write ana silva as the name", "name=Ana Silva"), ("write see you at nine in the message", "msg=See you at nine"), ("tick gift wrap", "tick=true"), ("change the size to large", "size=large"), ("click the red dot in the drawing box", "canvas"), ("click the green box", "div"), ("scroll down", "scroll"), ("go up a page", "scroll")]:
        if only and not any(o in said for o in only): continue
        seen.clear(); a = who(); t = time.time()
        o = subprocess.run([sys.argv[1], "run", said], env=dict(os.environ, SLIPSTREAM_BACKGROUND="1", SLIPSTREAM_WORK_PID=pid), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60).stdout.strip()
        took = time.time() - t; time.sleep(0.4); b = who()
        did = any(want.lower() == s.lower() for s in seen); calm = a[0] == b[0] and (a[1:3] == b[1:3] or float(b[3]) < took + 1)
        bad += not (did and calm)
        print("PASS" if did and calm else "FAIL", f"{said:38} {took:4.1f} s", "" if calm else f"TOUCHED THE USER {a} -> {b} (test browser is {pid})", o.splitlines()[-1] if did and o else f"{seen[-3:]} {o[-260:]!r}", flush=True)
finally:
    # Whatever runs on this test's own profile is this test's browser. Look it up again: the first process seen may have handed over to another.
    for _ in range(20):
        mine = subprocess.run(["pgrep", "-f", f"user-data-dir={tmp}/p"], capture_output=True, text=True).stdout.split()
        if not mine: break
        subprocess.run(["kill", *mine], stderr=subprocess.DEVNULL); time.sleep(0.25)
sys.exit(bad > 0)
