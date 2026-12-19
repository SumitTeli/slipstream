#!/usr/bin/env python3
"""Rules ported from Freefall 0.3, against a fake Claude: an empty reply is an error, and a run whose every step is refused stops after three turns.
Nothing is done on screen: the only step offered is a lock-screen chord, which is never sent."""
import http.server, json, os, subprocess, sys, threading
bodies = []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["content-length"]))); bodies.append(b)
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        def ev(o): self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
        said = json.dumps(b["messages"][0]["content"])
        ev({"type": "message_start", "message": {"role": "assistant", "usage": {}}})
        if "tools" not in b:
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}); ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "look"}}); ev({"type": "content_block_stop", "index": 0})
        elif "lock it" in said:
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "id": f"t{len(bodies)}", "name": "press_keys", "input": {}}})
            ev({"type": "content_block_delta", "index": 0, "delta": {"type": "input_json_delta", "partial_json": json.dumps({"keys": "ctrl+cmd+q"})}}); ev({"type": "content_block_stop", "index": 0})
        elif "blank" in said:
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}); ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": " \t\n"}}); ev({"type": "content_block_stop", "index": 0})
        ev({"type": "message_delta", "delta": {"stop_reason": "tool_use" if "lock it" in said and "tools" in b else "end_turn"}, "usage": {}}); ev({"type": "message_stop"})
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
def run(words):
    bodies.clear()
    env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key", SLIPSTREAM_PROVIDER="claude", SLIPSTREAM_HIDDEN_TEST="1")
    r = subprocess.run([sys.argv[1], "run", words], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120)
    return r.stdout + r.stderr, sum("tools" in b for b in bodies)
empty, _ = run("blank on purpose")
nothing, _ = run("nothing at all")
locked, turns = run("lock it for me")
checks = {
    "an empty reply is an error, not Done": "empty reply" in empty and not empty.strip().endswith("Done"),
    "a reply with no content at all is an error too": "empty reply" in nothing,
    "the lock chord is refused and the run stops after three refused turns": "every planned step was refused" in locked and turns == 3,
}
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
if not all(checks.values()): print(empty[-400:], "\n---\n", locked[-600:], turns); sys.exit(1)
