#!/usr/bin/env python3
"""Writes real files through the real agent, with a fake Claude, in a throwaway folder in the home folder."""
import http.server, json, os, shutil, subprocess, sys, threading, uuid

name = "slipstream-test-" + uuid.uuid4().hex[:8]
home = os.path.expanduser("~"); box = os.path.join(home, name)
PLANS = {
    "first": f"write_file ~/{name}/a.html | <p>Hello</p>\\n<p>World</p>\ndone Made",
    "again": f"write_file ~/{name}/a.html | changed\ndone Made",
    "relative": f"write_file {name}/b.txt | b\ndone Made",
    "hidden": f"write_file ~/{name}/.zshrc | bad\ndone Made",
    "link": f"write_file ~/{name}/out/c.txt | bad\ndone Made",
}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        if "tools" in body: self.send_response(400); self.end_headers(); self.wfile.write(b'{"error":{"message":"end of test"}}'); return
        said = body["messages"][0]["content"].rsplit("request: ", 1)[1].split("\n")[0]
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        for o in [{"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}, {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": PLANS[said.split()[0]]}},
                  {"type": "content_block_stop", "index": 0}, {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {}}, {"type": "message_stop"}]:
            self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key")
def run(w): return subprocess.run([sys.argv[1], "run", w + " thing please"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60).stdout
def read(p): return open(os.path.join(box, p)).read() if os.path.exists(os.path.join(box, p)) else None
bad = 0
try:
    os.mkdir(box); os.symlink("/private/tmp", os.path.join(box, "out"))
    for what, go, ok in [("writes every line", "first", lambda: read("a.html") == "<p>Hello</p>\n<p>World</p>"),
                         ("does not replace without a yes", "again", lambda: read("a.html") == "<p>Hello</p>\n<p>World</p>"),
                         ("finds the folder by name", "relative", lambda: read("b.txt") == "b"),
                         ("refuses hidden files", "hidden", lambda: read(".zshrc") is None),
                         ("refuses a link out of home", "link", lambda: not os.path.exists("/private/tmp/c.txt"))]:
        out = run(go); good = ok(); bad += not good
        print("PASS" if good else "FAIL", what, "" if good else out)
finally: shutil.rmtree(box)
sys.exit(bad > 0)
