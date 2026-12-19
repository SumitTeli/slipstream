#!/usr/bin/env python3
"""Sixty seconds of clicking a square that jumps around a 16x16 grid.
Usage: reflex_bench.py <binary>. Needs ANTHROPIC_API_KEY. Takes over the mouse, locked to its own window.

What it measures: the AI looks once to find the target, then the Mac reacts by itself. That is not the same
as a model that looks at every square, so say so whenever you quote this number."""
import http.server, json, os, pathlib, signal, statistics, subprocess, sys, tempfile, threading, time
PAGE = """<!doctype html><title>Grid test</title><body style="margin:0;background:#15181d;color:#ccd;font:18px -apple-system;text-align:center"><p id=t style="margin:10px">Click the square</p><canvas id=c width=800 height=800 style="cursor:crosshair"></canvas><script>
const c=document.getElementById('c'),x=c.getContext('2d'),N=16,S=50;let cell=[3,5],shown=0,start=0,hits=[],miss=0,over=false;
function draw(){x.fillStyle='#1c222b';x.fillRect(0,0,800,800);x.strokeStyle='#39424f';for(let i=0;i<=N;i++){x.beginPath();x.moveTo(i*S,0);x.lineTo(i*S,800);x.moveTo(0,i*S);x.lineTo(800,i*S);x.stroke()}if(!over){x.fillStyle='#3f9bff';x.fillRect(cell[0]*S+2,cell[1]*S+2,S-4,S-4)}requestAnimationFrame(()=>{if(!shown)shown=performance.now()})}
c.addEventListener('mousedown',e=>{if(over)return;const r=c.getBoundingClientRect(),i=Math.floor((e.clientX-r.left)/S),j=Math.floor((e.clientY-r.top)/S),now=performance.now();
 if(i!=cell[0]||j!=cell[1]){if(start)miss++;return} if(!start)start=now;else hits.push(now-shown);
 let n;do{n=[Math.floor(Math.random()*N),Math.floor(Math.random()*N)]}while(n[0]==cell[0]&&n[1]==cell[1]);cell=n;shown=0;draw()});
setInterval(()=>{if(start&&!over){const l=60-(performance.now()-start)/1000;document.getElementById('t').textContent=hits.length+' hits, '+Math.max(0,l).toFixed(0)+' s left';if(l<=0){over=true;draw();fetch('/done',{method:'POST',body:JSON.stringify({hits,miss})})}}},100);draw()</script>"""
result, first = {}, []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self): self.send_response(200); self.send_header("content-type", "text/html"); self.end_headers(); self.wfile.write(PAGE.encode())
    def do_POST(self): result.update(json.loads(self.rfile.read(int(self.headers["content-length"])))); self.send_response(200); self.end_headers()
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
tmp = pathlib.Path(tempfile.mkdtemp()); (tmp / "f.swift").write_text("import AppKit\nprint(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)")
subprocess.run(["swiftc", "-o", tmp / "f", tmp / "f.swift"], check=True, capture_output=True)
c = subprocess.Popen(["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", f"--user-data-dir={tmp}/c", "--no-first-run", "--no-default-browser-check", "--window-position=200,30", "--window-size=1000,1000", f"http://127.0.0.1:{srv.server_port}/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
p = None
try:
    time.sleep(4)
    if int(subprocess.run([tmp / "f"], capture_output=True, text=True).stdout) != c.pid: sys.exit("Stopped: another app came to the front")
    t = time.time()
    p = subprocess.Popen([sys.argv[1], "run", "--warm", "click the blue square every time it jumps to a new place"], env=dict(os.environ, SLIPSTREAM_ONLY_PID=str(c.pid)), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
    out = []; threading.Thread(target=lambda: [out.append((time.time() - t, l.rstrip())) for l in p.stdout], daemon=True).start()
    while not result and time.time() - t < 95 and p.poll() is None: time.sleep(0.1)
finally:
    if p and p.poll() is None: p.terminate()
    c.terminate(); c.wait()
for s, l in out[:14]: print(f"  {s:5.1f} s {l}")
h = result.get("hits")
if not h: sys.exit("No result")
h.sort(); q = lambda f: h[min(len(h) - 1, int(len(h) * f))]
print(f"{len(h)} hits in 60 s, {result['miss']} misses. Reaction: average {statistics.mean(h):.0f} ms, median {q(.5):.0f}, p95 {q(.95):.0f}, best {h[0]:.0f}")
