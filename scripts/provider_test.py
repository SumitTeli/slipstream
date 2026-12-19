#!/usr/bin/env python3
"""Runs the real agent loop against a fake chat-completions server on this Mac, through the provider adapter.
Like loop_test.py but for every provider that is not Claude. Only harmless actions are used."""
import http.server, json, os, subprocess, sys, threading, time

seen, plans, rejected, headers = [], [], [], []
def call(i, name, args, pieces=1, index=None):
    s = json.dumps(args)
    n = max(1, min(pieces, len(s)))
    cut = [s[k * len(s) // n:(k + 1) * len(s) // n] for k in range(n)]
    return {"index": i if index is None else index, "id": f"c{i}", "type": "function", "function": {"name": name, "arguments": ""}}, cut

# Turn 1: two calls whose arguments arrive in pieces, interleaved. Then finish.
TURNS = [
    "503",
    [call(0, "zoom", {"x1": 0, "y1": 0, "x2": 90, "y2": 60}, 4), call(1, "write_on_screen", {"name": "n", "text": "hi", "x": 50, "y": 50}, 3)],
    [call(0, "finish", {"reply": "All good."}, 3)],
]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def sse(self, o): self.wfile.write(f"data: {json.dumps(o)}\n\n".encode()); self.wfile.flush()
    def do_POST(self):
        assert self.path == "/v1/chat/completions", self.path
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        headers.append({k.lower(): v for k, v in self.headers.items()})
        if body["model"] == "gpt-6.3-astra" and "reasoning_effort" in body and not rejected:
            rejected.append(body)
            self.send_response(400); self.send_header("content-type", "application/json"); self.end_headers()
            self.wfile.write(b'{"error":{"message":"Unsupported parameter: reasoning_effort"}}'); return
        if "tools" not in body:  # the fast lane
            plans.append(body); self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            said = body["messages"][-1]["content"]
            words = "done Hello there" if "say hello" in said else "look"
            for w in (words[:4], words[4:]):
                self.sse({"choices": [{"index": 0, "delta": {"content": w}, "finish_reason": None}]})
            self.sse({"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]})
            self.wfile.write(b"data: [DONE]\n\n"); return
        seen.append(body)
        n = len(seen) - 1
        t = TURNS[min(n, len(TURNS) - 1)]
        if t == "503":
            self.send_response(503); self.end_headers(); self.wfile.write(b'{"error":{"message":"busy"}}'); return
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        self.wfile.write(b": keepalive\n\n")
        self.sse({"id": "x", "choices": [{"index": 0, "delta": {"role": "assistant", "content": None, "reasoning_content": "thinking..."}, "finish_reason": None}]})
        first = [dict(c[0]) for c in t]
        self.sse({"choices": [{"index": 0, "delta": {"tool_calls": [{**f, "function": {**f["function"], "arguments": c[1][0]}} for f, c in zip(first, t)]}, "finish_reason": None}]})
        for k in range(1, max(len(c[1]) for c in t)):
            ds = [{"index": f["index"], "function": {"arguments": c[1][k]}} for f, c in zip(first, t) if k < len(c[1])]
            self.sse({"choices": [{"index": 0, "delta": {"tool_calls": ds}, "finish_reason": None}]})
            time.sleep(0.2)
        self.sse({"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]})  # "stop" together with tool calls
        self.sse({"choices": [], "usage": {"prompt_tokens": 5, "completion_tokens": 2}})
        self.wfile.write(b"data: [DONE]\n\n")

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
# ANTHROPIC_API_KEY is set on purpose: it must never be sent to another provider.
env = dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), SLIPSTREAM_PROVIDER="openai", OPENAI_API_KEY="test-openai-key", ANTHROPIC_API_KEY="claude-secret-must-not-leak")
p = subprocess.Popen([sys.argv[1], "run", "check the loop"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
out = p.communicate(timeout=90)[0]
print(out)
quick = subprocess.run([sys.argv[1], "run", "say hello"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
# A model on this Mac needs no key at all.
n0 = len(headers)
local = subprocess.run([sys.argv[1], "run", "say hello"], env={**env, "SLIPSTREAM_PROVIDER": "ollama", "SLIPSTREAM_MODEL": "llama-test", "OPENAI_API_KEY": ""}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
nokey = subprocess.run([sys.argv[1], "run", "say hello"], env={**env, "OPENAI_API_KEY": ""}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)

def roles(b): return [m["role"] for m in b["messages"]]
def tool_msgs(b): return [m for m in b["messages"] if m["role"] == "tool"]
b2 = seen[2] if len(seen) > 2 else {"messages": [], "model": ""}
after = b2["messages"]
i_asst = max((i for i, m in enumerate(after) if m["role"] == "assistant" and m.get("tool_calls")), default=-1)
pics = [x for m in after if m["role"] == "user" and isinstance(m["content"], list) for x in m["content"] if x["type"] == "image_url"]
all_headers = json.dumps(headers)
checks = {
    "fast lane asked first, no tools": len(plans) >= 2 and plans[0]["model"] == "gpt-6-luna",
    "fast lane can finish alone": quick.stdout.strip().endswith("Hello there"),
    "retried after 503": len(seen) > 1 and seen[0] == seen[1],
    "model that refused reasoning_effort is asked again without it": len(rejected) == 1 and "reasoning_effort" not in seen[0] and "reasoning_effort" not in seen[-1],
    "finished with the reply": p.returncode == 0 and out.strip().endswith("All good."),
    "key sent as Bearer": all(h.get("authorization") == "Bearer test-openai-key" for h in headers[:n0]),
    "Claude key never sent": "claude-secret-must-not-leak" not in all_headers and not any("x-api-key" in h for h in headers),
    "openai limit name": "max_completion_tokens" in seen[0] and "max_tokens" not in seen[0],
    "tools are functions": all(t["type"] == "function" and "parameters" in t["function"] for t in seen[0]["tools"]),
    "system message first": roles(seen[0])[0] == "system",
    "no cache_control sent": "cache_control" not in json.dumps(seen),
    "assistant calls kept in order, tool answers directly after": i_asst >= 0 and [c["id"] for c in after[i_asst]["tool_calls"]] == ["c0", "c1"] and [m["tool_call_id"] for m in after[i_asst + 1:i_asst + 3]] == ["c0", "c1"] and all(m["role"] == "tool" for m in after[i_asst + 1:i_asst + 3]),
    "arguments rebuilt from pieces": json.loads(after[i_asst]["tool_calls"][0]["function"]["arguments"]) == {"x1": 0, "y1": 0, "x2": 90, "y2": 60} if i_asst >= 0 else False,
    "picture came as a user message after the tool messages": bool(pics) and roles(b2)[i_asst + 3] == "user" if i_asst >= 0 else False,
    "picture is a data URL": bool(pics) and pics[0]["image_url"]["url"].startswith("data:image/jpeg;base64,"),
    "second turn answers every call before finishing": len(seen) >= 3 and p.returncode == 0,
    "model on this Mac needs no key": local.stdout.strip().endswith("Hello there") and all("authorization" not in h for h in headers[n0:n0 + 1]) and any(pl["model"] == "llama-test" for pl in plans),
    "missing key is said in plain words": "OpenAI API key" in nokey.stdout + nokey.stderr,
}
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
sys.exit(0 if all(checks.values()) else 1)
