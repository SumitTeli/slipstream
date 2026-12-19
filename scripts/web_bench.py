#!/usr/bin/env python3
"""Times real multi-step web tasks in a throwaway Chrome window on made-up local pages.
The binary is locked to that window: it refuses to act anywhere else.
Usage: web_bench.py <binary> [<binary> ...] [--runs N]. Needs ANTHROPIC_API_KEY. Takes over the front window while it runs."""
import http.server, json, os, pathlib, statistics, subprocess, sys, tempfile, threading, time, urllib.parse

done = []
def page(title, body, slow=True):
    # Content arrives late, as it does on real sites.
    js = f"<script>setTimeout(()=>{{document.getElementById('m').innerHTML={json.dumps(body)}}},{500 if slow else 0});function ok(x){{fetch('/ok?'+x)}}</script>"
    return f"<!doctype html><title>{title}</title><style>body{{font:17px -apple-system;margin:40px}}a,button,input{{font-size:17px;margin:6px;padding:6px}}div{{margin:8px 0}}</style><nav><a href='/'>Home</a> <a href='/shop'>Shop</a> <a href='/videos'>Videos</a> <a href='/help'>Help</a> <a href='/settings'>Settings</a> <a href='/contact'>Contact</a></nav><h1>{title}</h1><main id=m>Loading</main>{js}"
ITEMS = [("Blue kettle classic", 42), ("Blue kettle mini", 19), ("Blue kettle pro", 88)]
PAGES = {
    "/": page("Home", "Welcome."),
    "/shop": page("Shop", "<form action=/results><input name=q placeholder='Search products' aria-label='Search products'><button>Search</button></form>"),
    "/results": page("Results", "".join(f"<div><a href='/item?{i}'>{n}</a> ${p}</div>" for i, (n, p) in enumerate(ITEMS))),
    "/item": page("Product", "Product details"),
    "/videos": page("Videos", "".join(f"<div><button onclick=\"ok('play{i}');document.title='Playing'\">{n}</button></div>" for i, n in enumerate(["Morning yoga", "Pasta in ten minutes", "City walk"], 1))),
    "/help": page("Help", "<p>Orders arrive in 3 to 5 days.</p><p>You can return any item within 45 days for a full refund.</p>"),
    "/settings": page("Settings", "<a href='/settings/display'>Display</a><br><a href='/settings/privacy'>Privacy</a>"),
    "/settings/display": page("Display", "<label><input type=checkbox onchange=\"ok('dark'+this.checked)\">Dark mode</label><br><label><input type=checkbox>Large text</label>"),
    "/contact": page("Contact", "<div><input id=n aria-label='Full name' placeholder='Full name'></div><div><input id=e aria-label='Email' placeholder='Email'></div><button onclick=\"ok('save'+document.getElementById('n').value+'|'+document.getElementById('e').value);document.getElementById('m').innerHTML='Saved.'\">Save</button>"),
}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        if u.path == "/ok": done.append((time.time(), urllib.parse.unquote(u.query)))
        if u.path == "/item": done.append((time.time(), "item" + u.query))
        b = PAGES.get(u.path, "").encode()
        self.send_response(200 if b else 404); self.send_header("content-type", "text/html; charset=utf-8"); self.end_headers(); self.wfile.write(b)
TASKS = [("/shop", "search for blue kettle and open the cheapest one", "item1"), ("/", "go to videos and play the second one", "play2"),
         ("/help", "how many days do i have to return something", "45"), ("/", "on this site open the help page and tell me how long orders take", "3 to 5"),
         ("/contact", "put the name Ada Lovelace and email ada@example.com and save", "saveAda Lovelace|ada@example.com")]
args = sys.argv[1:]; runs = 1
if "--runs" in args: i = args.index("--runs"); runs = int(args[i + 1]); del args[i:i + 2]
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
front_src = "import AppKit\nprint(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)"
tmp = pathlib.Path(tempfile.mkdtemp()); (tmp / "front.swift").write_text(front_src)
subprocess.run(["swiftc", "-o", tmp / "front", tmp / "front.swift"], check=True, capture_output=True)
total = {b: [] for b in args}; right = {b: 0 for b in args}
for r in range(runs):
    for path, said, want in TASKS:
        for b in args:
            c = subprocess.Popen(["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", f"--user-data-dir={tempfile.mkdtemp()}", "--no-first-run", "--no-default-browser-check",
                                  "--window-position=0,0", "--window-size=1900,1040", f"http://127.0.0.1:{srv.server_port}{path}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                time.sleep(4)
                # Never act on someone's own window.
                if int(subprocess.run([tmp / "front"], capture_output=True, text=True).stdout) != c.pid: print("skipped: another app came to the front"); continue
                done.clear(); ready = []; t = time.time()
                p = subprocess.Popen([b, "run", "--warm", said], env=dict(os.environ, SLIPSTREAM_ONLY_PID=str(c.pid)), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
                killer = threading.Timer(45, p.kill); killer.start(); lines = []
                for l in p.stdout:
                    if l.strip() == "READY": ready.append(time.time())
                    elif l.strip(): lines.append(l.strip())
                p.wait(); killer.cancel(); out = "\n".join(lines) or "nothing"
                wall = time.time() - t
                time.sleep(0.8)  # a click made in the last moment still has to reach the page
                # The clock starts when the app is ready, as it is when you stop talking.
                begin = next((x for x in ready if x >= t), t); wall -= begin - t; t = begin; hit = [x for x in done if x[1] == want]
                ok = bool(hit) or want in out.splitlines()[-1]
                at = hit[0][0] - t if hit else wall
                right[b] += ok
                if ok: total[b].append(at)
                print(f"{pathlib.Path(b).name:18} {'ok ' if ok else 'BAD'} goal {at:5.1f} s  finished {wall:5.1f} s  shots {out.count('Look')}  {said[:44]!r} -> {out.splitlines()[-1][:70] if out else ''}", flush=True)
            finally: c.terminate(); c.wait(); time.sleep(0.5)
for b in args: print(f"{pathlib.Path(b).name}: right {right[b]}/{runs * len(TASKS)}, median time to goal {statistics.median(total[b]) if total[b] else 0:.1f} s")
