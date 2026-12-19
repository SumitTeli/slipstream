#!/usr/bin/env python3
"""Show-only mode against a fake Claude that tries to act anyway. The only thing it could do is make one empty folder in a temporary place, and it must not."""
import http.server, json, os, shutil, subprocess, sys, tempfile, threading
tmp = tempfile.mkdtemp(dir=os.path.expanduser("~")); made = os.path.join(tmp, "made"); bodies = []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["content-length"]))); bodies.append(b)
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        def ev(o): self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
        step = sum("tools" in x for x in bodies)
        if "tools" not in b:
            said = json.dumps(b["messages"][0]["content"])
            text = f"make_folder {made}\ndone Made it" if "make one" in said else "explain Press the plus button\ndone Shown" if "teach me" in said else "look"
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}); ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text}}); ev({"type": "content_block_stop", "index": 0})
        else:
            for i, (n, inp) in enumerate([("make_folder", {"path": made})] if step % 2 else [("finish", {"reply": "All good."})]):
                ev({"type": "content_block_start", "index": i, "content_block": {"type": "tool_use", "id": f"t{len(bodies)}{i}", "name": n, "input": {}}}); ev({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(inp)}}); ev({"type": "content_block_stop", "index": i})
        ev({"type": "message_delta", "delta": {"stop_reason": "tool_use" if "tools" in b else "end_turn"}, "usage": {}}); ev({"type": "message_stop"})
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
def run(words, **more):
    bodies.clear()
    env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key", SLIPSTREAM_PROVIDER="claude", **more)
    r = subprocess.run([sys.argv[1], "run", words], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=90)
    there = os.path.exists(made); shutil.rmtree(made, ignore_errors=True)
    return r.stdout, there, list(bodies)
try:
    on = {"SLIPSTREAM_SHOW_ONLY": "1"}
    fast, fast_made, fb = run("please make one", **on)
    slow, slow_made, sb = run("look at this", **on)
    teach, _, _ = run("teach me this", **on)
    _, normal_made, nb = run("please make one")
    instant = [run(w, **on) for w in ["scroll down", "open Calculator"]]
finally: shutil.rmtree(tmp)
tools = {t["name"] for b in sb if "tools" in b for t in b["tools"]}
told = json.dumps([m for b in sb for m in b["messages"]])
checks = {
    "the same request does act when the mode is off": normal_made,
    "the fast lane is refused": not fast_made,
    "the screen step is refused": not slow_made and "Show-only mode is on" in told,
    "acting tools are not even offered": "show" in tools and not tools & {"click", "type_text", "press_keys", "open_app", "make_folder", "drag", "scroll", "copy_picture"},
    "both prompts say so": all("Show-only mode is on" in json.dumps(b["system"]) for b in fb + sb) and not any("Show-only mode is on" in json.dumps(b["system"]) for b in nb),
    "explaining still works": "plus button" in teach,
    "instant commands are refused too": all("Show-only" in o or "only point" in o or b for o, _, b in instant),
}
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
if not all(checks.values()): print(fast, slow, teach, [i[0] for i in instant], sorted(tools)); sys.exit(1)
