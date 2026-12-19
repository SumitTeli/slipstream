#!/usr/bin/env python3
"""Runs the real agent against a fake Claude: the notes of the app in front reach the request, another app's notes do not, and they stay out of the logs."""
import tempfile, http.server, json, os, subprocess, sys, tempfile, threading, uuid

def front():
    asn = subprocess.run(["lsappinfo", "front"], capture_output=True, text=True).stdout.strip()
    out = subprocess.run(["lsappinfo", "info", "-only", "name", asn], capture_output=True, text=True).stdout
    return out.split('"')[-2] if '"' in out else ""
app = front()
mark = "NOTE-" + uuid.uuid4().hex[:8]
other = "NOT-THIS-" + uuid.uuid4().hex[:8]
prompts = []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        if "tools" in body: self.send_response(400); self.end_headers(); self.wfile.write(b'{"error":{"message":"end of test"}}'); return
        prompts.append(body["messages"][0]["content"])
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        for o in [{"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}, {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "done Fine"}},
                  {"type": "content_block_stop", "index": 0}, {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {}}, {"type": "message_stop"}]:
            self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
notes = os.path.join(tempfile.mkdtemp(), "app-notes.json")
def run(label, apps):
    json.dump({"version": 1, "apps": apps}, open(notes, "w"))
    env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key", SLIPSTREAM_TEST_NOTES=notes, SLIPSTREAM_LOG_DIR=logs)
    subprocess.run([sys.argv[1], "run", label + " thing please"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    return prompts[-1] if prompts else ""
logs = tempfile.mkdtemp(prefix="slipstream-notes-")
bad = 0
def check(name, good): 
    global bad; bad += not good; print("PASS" if good else "FAIL", name)
if not app: print("SKIP no front app found"); sys.exit(0)
p = run("mine", {app: [mark], "Some Other App": [other]})
check(f"the front app's note ({app}) is in the request", mark in p and "The user's notes for" in p and "never override the safety rules" in p)
check("another app's note is not", other not in p)
p = run("none", {"Some Other App": [other]})
check("no notes for the front app means no notes block", other not in p and "The user's notes for" not in p)
p = run("lookalike", {app + "x": [other]})
check("a similar app name does not get the note", other not in p)
log = os.path.join(logs, "events.log")
tail = open(log, errors="ignore").read()[-200000:] if os.path.exists(log) else ""
check("notes never reach the log", mark not in tail and other not in tail)
sys.exit(1 if bad else 0)
