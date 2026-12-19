#!/usr/bin/env python3
"""Tests the self-check on a small window that stays in the background. Uses a fake planner: no key, no cost, no mouse or keyboard."""
import http.server, json, os, pathlib, re, subprocess, sys, tempfile, threading, time
tmp = pathlib.Path(tempfile.mkdtemp())
(tmp / "w.swift").write_text('''
import AppKit
final class D: NSObject, NSApplicationDelegate {
  let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 320, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
  let label = NSTextField(labelWithString: "Waiting"); var flaky = 0
  func applicationDidFinishLaunching(_ n: Notification) {
    let s = NSStackView(); s.orientation = .vertical
    s.addArrangedSubview(label)
    for (t, a) in [("Works", #selector(works)), ("Broken", #selector(broken)), ("Flaky", #selector(flakyOne)), ("Slow", #selector(slow))] { s.addArrangedSubview(NSButton(title: t, target: self, action: a)) }
    if CommandLine.arguments.count > 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.label.stringValue = "The person clicked" } }
    w.title = "Self-check test"; w.contentView = s; w.orderBack(nil); print("up"); fflush(stdout)
  }
  @objc func works() { label.stringValue = "It worked" }
  @objc func broken() {}
  @objc func flakyOne() { flaky += 1; if flaky == 2 { label.stringValue = "Second time lucky" } }
  @objc func slow() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.label.stringValue = "Slow but fine" } }
}
let d = D(); NSApplication.shared.delegate = d; NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
''')
subprocess.run(["swiftc", "-o", tmp / "w", tmp / "w.swift"], check=True)
prompts, shots, glances, decided = [], [], [], []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_HEAD(self): self.send_response(405); self.end_headers()
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["content-length"]))); p = b["messages"][0]["content"]
        if isinstance(p, list) and "tools" not in b:  # a standing instruction looking at the screen
            if b["max_tokens"] == 80:
                glances.append(1); n = len(glances)
                return self.say("see it " + str(n) + " | " + ("yes" if n in (2, 3, 5, 6) else "no"))
            decided.append(p[0]["text"]); return self.say(f"see it\nwrite tally {len(decided)}")
        if "request: count these" in str(p): return self.say("write tally 0\nwatch count each event in tally\ndone Counting")
        if "tools" in b:  # the step that sees the screen, made to take 0.8 s
            shots.append(time.time()); time.sleep(0.8)
            self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
            for o in [{"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "id": "t1", "name": "finish", "input": {}}}, {"type": "content_block_delta", "index": 0, "delta": {"type": "input_json_delta", "partial_json": '{"reply": "Seen"}'}},
                      {"type": "content_block_stop", "index": 0}, {"type": "message_delta", "delta": {"stop_reason": "tool_use"}, "usage": {}}, {"type": "message_stop"}]: self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
            return
        prompts.append(p)
        if "request: what is in this picture" in p: time.sleep(0.5); return self.say("look")
        if "request: watch this" in p: return self.say("whenever The person clicked | say They clicked\ndone Watching")
        if "request: teach me" in p:
            n = re.search(r'^(\d+) Button "Works"', p, re.M)
            return self.say("done Well done" if "The person clicked" in p and "(the user did that)" in p else f"show {n[1]} Click Works\nexplain This is the first step.\nnext")
        want = re.search(r"request: press (\w+)", p)[1]; n = re.search(r'^(\d+) Button "' + want + '"', p, re.M | re.I)
        # Like a good planner: try once, retry when the check says nothing happened, accept when the label changed.
        good = any(x in p for x in ("It worked", "Second time lucky", "Slow but fine"))
        self.say("done Pressed it" if good or not n else f"press {n[1]}\ndone Pressed it")
    def say(self, text):
        self.send_response(200); self.send_header("content-type", "text/event-stream"); self.end_headers()
        for o in [{"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}, {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text}},
                  {"type": "content_block_stop", "index": 0}, {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {}}, {"type": "message_stop"}]: self.wfile.write(f"data: {json.dumps(o)}\n\n".encode())
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
bad = 0
for name, calls, says in [("works", 1, "Pressed it"), ("slow", 1, "Pressed it"), ("flaky", 2, "Pressed it"), ("broken", 3, "doesn’t seem to have worked")]:
    w = subprocess.Popen([tmp / "w"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(0.5); prompts.clear(); t = time.time()
    try: o = subprocess.run([sys.argv[1], "run", f"press {name} for me right now"], env=dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test", SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1"),
                            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=40).stdout.strip()
    finally: w.terminate(); w.wait()
    ok = len(prompts) == calls and says in o.splitlines()[-1]; bad += not ok
    print("PASS" if ok else "FAIL", f"{name:7} asked the planner {len(prompts)}x (expected {calls}), {time.time() - t:.1f} s: {o.splitlines()[-1]}")
# A lesson: it must wait for the person (here the window changes by itself after 3 s), then go on.
w = subprocess.Popen([tmp / "w", "later"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(0.5); prompts.clear(); t = time.time()
try: o = subprocess.run([sys.argv[1], "run", "teach me this window step by step"], env=dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test", SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1"),
                        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=40).stdout.strip()
finally: w.terminate(); w.wait()
ok = len(prompts) == 2 and "waiting for you" in o and o.endswith("Well done") and time.time() - t > 2; bad += not ok
print("PASS" if ok else "FAIL", f"lesson  waited for the person, then went on, {time.time() - t:.1f} s: {o.splitlines()[-1]}")
# A standing instruction: nothing at first, then it must speak up once the words appear.
w = subprocess.Popen([tmp / "w", "later"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(0.5); prompts.clear(); t = time.time()
try: o = subprocess.run([sys.argv[1], "run", "watch this window for me"], env=dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test", SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1"),
                        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=40).stdout.strip()
finally: w.terminate(); w.wait()
ok = len(prompts) == 1 and o.count("says: They clicked") == 1 and time.time() - t > 2; bad += not ok
print("PASS" if ok else "FAIL", f"watch   spoke up by itself with no further AI calls, {time.time() - t:.1f} s")
# Two events, each held for two looks: they must be counted as exactly two, and watching must stop when told.
w = subprocess.Popen([tmp / "w"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(0.5)
p = subprocess.Popen([sys.argv[1], "run", "count these events for me"], env=dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test", SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1", SLIPSTREAM_SHAKE="1"), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
t = time.time()
while len(glances) < 8 and time.time() - t < 25: time.sleep(0.1)
p.terminate(); o = p.communicate()[0]; w.terminate(); w.wait()
tally = re.findall(r"screen\[tally\] (\d+)", o); ok = tally == ["0", "1", "2"] and 2 <= len(decided) <= 8 and "none" in decided[0] and "write tally 1" in decided[-1]; bad += not ok
print("PASS" if ok else "FAIL", f"two events counted as {tally[-1] if tally else '?'} in {len(glances)} looks, {len(decided)} careful ones")
# Thinking and looking together. In a window with little text the look starts early, and only one look is ever paid for.
took = {}
for flag in ("--warm", "--spoken"):
    w = subprocess.Popen([tmp / "w"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(0.5); prompts.clear(); shots.clear()
    p = subprocess.Popen([sys.argv[1], "run", flag, "what is in this picture"], env=dict(os.environ, SLIPSTREAM_TEST_PORT=str(srv.server_port), ANTHROPIC_API_KEY="test", SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1"), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True)
    t = None; last = ""
    for l in p.stdout:
        if l.strip() == "READY": t = time.time()
        last = l.strip() or last
    took[flag] = time.time() - t; p.wait(); w.terminate(); w.wait()
    ok = last == "Seen" and len(shots) == 1 and len(prompts) == 1; bad += not ok
    print("PASS" if ok else "FAIL", f"{'look after thinking' if flag == '--warm' else 'look while thinking'}: {took[flag]:.2f} s, {len(shots)} look")
ok = took["--spoken"] < took["--warm"] - 0.5; bad += not ok
print("PASS" if ok else "FAIL", f"saved {took['--warm'] - took['--spoken']:.2f} s")
sys.exit(bad > 0)
