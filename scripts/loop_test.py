#!/usr/bin/env python3
"""Runs the real agent loop against a fake Claude on this Mac. Only harmless actions are used."""
import http.server, json, os, subprocess, sys, threading, time

seen, plans = [], []
def tool(i, name, inp, ts="computer"):
    b = {"type": "tool_use", "id": f"t{i}", "name": name, "input": {}}
    if ts: b["toolset_name"] = ts
    return b, inp
TURNS = [
    "503",
    [tool(1, "zoom", {"x1": 0, "y1": 0, "x2": 90, "y2": 60}, None), tool(2, "write_on_screen", {"name": "n", "text": "hi", "x": 50, "y": 50}, None), tool(3, "zoom", {"x1": 0, "y1": 0, "x2": 200, "y2": 100}, None)],
    [tool(4, "click", {"x": 99999, "y": 5}, None), tool(5, "type_text", {"text": "must never run"}, None)],
    [tool(6, "wait", {"duration": 1}), tool(7, "screenshot", {})],
    [tool(8, "zoom", {"x1": 0, "y1": 0, "x2": 90, "y2": 60}, None), tool(9, "finish", {"reply": "All good."}, None)],
    [tool(10, "finish", {"reply": "All good."}, None)],
]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        if "tools" not in body:  # the fast lane
            plans.append(body); self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            said = body["messages"][0]["content"]
            words = "done Hello there" if "say hello" in said else "write a Milk\ndone Noted" if "note milk" in said else "look"
            for o in [{"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}, {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": words}},
                      {"type": "content_block_stop", "index": 0}, {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {}}, {"type": "message_stop"}]:
                self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
            return
        seen.append(body)
        n = len(seen) - 1
        t = TURNS[min(n, len(TURNS) - 1)]
        if t == "503":
            self.send_response(503); self.end_headers(); self.wfile.write(b'{"error":{"message":"busy"}}'); return
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        def ev(o): self.wfile.write(f"event: {o['type']}\ndata: {json.dumps(o)}\n\n".encode()); self.wfile.flush()
        ev({"type": "message_start", "message": {"usage": {"input_tokens": 1}}})
        if t == "text":
            ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
            ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "All good."}})
            ev({"type": "content_block_stop", "index": 0})
        else:
            for i, (b, inp) in enumerate(t):
                ev({"type": "content_block_start", "index": i, "content_block": b})
                ev({"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(inp)}})
                ev({"type": "content_block_stop", "index": i})
                time.sleep(0.4)
        ev({"type": "message_delta", "delta": {"stop_reason": "end_turn" if t == "text" else "tool_use"}, "usage": {"output_tokens": 1}})
        ev({"type": "message_stop"})

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test-key")
p = subprocess.Popen([sys.argv[1], "run", "check the loop"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
start, lines = time.time(), []
out = p.communicate(timeout=60)[0]
print(out)
def results(r): return [b for b in r["messages"][-1]["content"] if b["type"] == "tool_result"]
quick = subprocess.run([sys.argv[1], "run", "say hello"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
checks = {
    "fast lane asked first, without a picture": len(plans) == 2 and isinstance(plans[0]["messages"][0]["content"], str),
    "notes are written": "screen[a] Milk" in subprocess.run([sys.argv[1], "run", "note milk for me"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30).stdout,
    "fast lane can finish alone": quick.stdout.strip().endswith("Hello there"),
    "retried after 503": seen[0] == seen[1],
    "finished with the reply": p.returncode == 0 and out.strip().endswith("All good."),
    "instruction comes before the picture": seen[1]["messages"][0]["content"][0].get("text") == "check the loop" and seen[1]["messages"][0]["content"][-1]["type"] == "image",
    "every call answered in order": [b["tool_use_id"] for b in results(seen[2])] == ["t1", "t2", "t3"],
    "no built-in mouse package": all("type" not in t for t in seen[1]["tools"]),
    "zoom returned a picture": results(seen[2])[2]["content"][0]["type"] == "image",
    "new picture after each group": results(seen[2])[2]["content"][-1]["type"] == "image" and seen[3]["messages"][-1]["content"][-1]["type"] == "image",
    "bad click reported": results(seen[3])[0].get("is_error") is True and "outside" in results(seen[3])[0]["content"],
    "later action not run": results(seen[3])[1]["content"] == "Not executed: an earlier computer action in this turn failed.",
    "asked-for screenshot returned": [b["tool_use_id"] for b in results(seen[4])] == ["t6", "t7"] and results(seen[4])[1]["content"][0]["type"] == "image",
    "looks once at what it did before finishing": len(seen) == 6 and "Not finished yet" in seen[5]["messages"][-1]["content"][-1]["text"] and "check the loop" in seen[5]["messages"][-1]["content"][-1]["text"],
    "history is append-only": seen[3]["messages"][:len(seen[2]["messages"])] == seen[2]["messages"],
}
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
sys.exit(0 if all(checks.values()) else 1)
