#!/usr/bin/env python3
"""A command typed in pieces is read whole when Return runs it, through the real agent loop against a fake Claude.
Dry run: nothing is typed or pressed; the agent only prints what it would run and what it would ask."""
import http.server, json, os, subprocess, sys, threading

def tool(i, name, inp): return {"type": "tool_use", "id": f"t{i}", "name": name, "input": {}}, inp
PLANS = {
    "pieces": [tool(1, "type_text", {"text": "su"}), tool(2, "type_text", {"text": "do ls"}), tool(3, "press_keys", {"keys": "return"})],
    "plain": [tool(1, "type_text", {"text": "hello"}), tool(2, "type_text", {"text": " world"}), tool(3, "press_keys", {"keys": "return"})],
}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["content-length"])))
        said = json.dumps(b["messages"][0]["content"])
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        def ev(o): self.wfile.write(f"event: {o['type']}\ndata: {json.dumps(o)}\n\n".encode()); self.wfile.flush()
        ev({"type": "message_start", "message": {"usage": {"input_tokens": 1}}})
        plan = next((v for k, v in PLANS.items() if k in said), None)
        if "tools" not in b or plan is None:
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
            ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "look"}})
            ev({"type": "content_block_stop", "index": 0})
            ev({"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {}}); ev({"type": "message_stop"}); return
        for i, (blk, inp) in enumerate(plan):
            ev({"type": "content_block_start", "index": i, "content_block": blk})
            ev({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(inp)}})
            ev({"type": "content_block_stop", "index": i})
        ev({"type": "message_delta", "delta": {"stop_reason": "tool_use"}, "usage": {"output_tokens": 1}}); ev({"type": "message_stop"})
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key", SLIPSTREAM_PROVIDER="claude")
def run(words):
    r = subprocess.run([sys.argv[1], "run", "--dry-run", words], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    return r.stdout + r.stderr
pieces, plain = run("type the pieces"), run("type the plain words")
checks = {
    "su + do ls + Return asks with the whole line": "would ask: Run the line typed so far" in pieces and "sudo ls" in pieces,
    "nothing is ever really typed (dry run)": "would run: type(\"su\")" in pieces,
    "hello + world + Return does not ask about the line": "Run the line typed so far" not in plain and "would run: key(\"return\"" in plain,
}
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
if not all(checks.values()): print(pieces[-1500:], "\n---\n", plain[-800:]); sys.exit(1)
