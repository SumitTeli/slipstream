#!/usr/bin/env python3
"""Runs the real app against a stand-in for Codex: the ChatGPT plan path from request to action. No account, no network, nothing clicked.
The cases follow Freefall's tests/test_chatgpt_provider.py (MIT License). See THIRD_PARTY.md."""
import json, os, pathlib, shutil, subprocess, sys, tempfile
app, tmp = os.path.abspath(sys.argv[1]), tempfile.mkdtemp(prefix="codex-test-", dir=pathlib.Path.home())
stub = os.path.join(tmp, "codex"); shutil.copy(os.path.join(os.path.dirname(os.path.abspath(__file__)), "codex_stub.py"), stub); os.chmod(stub, 0o755); os.chmod(tmp, 0o755)
def run(mode, words, **more):
    log = os.path.join(tmp, f"log-{len(os.listdir(tmp))}")
    env = dict(os.environ, SLIPSTREAM_TEST_PORT="9", SLIPSTREAM_PROVIDER="chatgpt", SLIPSTREAM_CODEX_BIN=stub, CODEX_STUB_LOG=log, CODEX_STUB_MODE=mode,
               OPENAI_API_KEY="sk-test-not-for-codex", ANTHROPIC_API_KEY="sk-test-not-for-codex", PATH=f".:{tmp}:/usr/bin:/bin", **more)
    r = subprocess.run([app, "run", words], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=120)
    return r.stdout, [json.loads(l) for l in open(log)] if os.path.exists(log) else []
try:
    hello, h = run("ok", "say hello")
    full, f = run("ok", "check the loop")
    starts = [e["in"]["params"] for e in f if e.get("in", {}).get("method") == "thread/start"]
    turns = [e["in"]["params"] for e in f if e.get("in", {}).get("method") == "turn/start"]
    methods = [e["in"].get("method") for e in h if "in" in e]
    runs = [e for e in h + f if "argv" in e]
    server = next(e["argv"] for e in h if e.get("argv", [""])[0] == "app-server")
    bad = {m: run(m, "say hello") for m in ["signed-out", "api-key", "no-shell-feature", "mcp-list-fails", "mcp-list-garbage", "mcp-still-on", "mcp-status-unsupported"]}
    mid = {m: run(m, "check the loop") for m in ["shell", "approval", "limit", "dies"]}
    missing = run("ok", "say hello", **{})[0] and subprocess.run([app, "run", "say hello"], env=dict(os.environ, SLIPSTREAM_TEST_PORT="9", SLIPSTREAM_PROVIDER="chatgpt", SLIPSTREAM_CODEX_BIN="/nonexistent/codex"), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60).stdout
    os.chmod(stub, 0o757); open_to_all = run("ok", "say hello"); os.chmod(stub, 0o755)
    texts = lambda p: " ".join(i.get("text", "") for i in p["input"])
    checks = {
        "the fast lane answers from streamed text": hello.strip().endswith("Hello there"),
        "actions run and the answer comes back": full.strip().endswith("All good.") and "screen[n] hi" in full,
        "results reach the next turn": len(turns) == 3 and "did write_on_screen" in texts(turns[2]) and "On screen" in texts(turns[2]) and "check the loop" in texts(turns[2]),
        "pictures travel inside the message": any(i["type"] == "image" and i["url"].startswith("data:image/") for i in turns[1]["input"]),
        "at most two pictures": all(sum(i["type"] == "image" for i in t["input"]) <= 2 for t in turns),
        "exactly one tool, and none for the fast lane": [len(s["dynamicTools"]) for s in starts] == [0, 1, 1],
        "checks come before the first thread": methods[:5] == ["initialize", "initialized", "account/read", "mcpServerStatus/list", "mcpServerStatus/list"] and methods[5] == "thread/start",
        "one process answers everything": sum(1 for e in f if e.get("argv", [""])[0] == "app-server") == 1,
        "only known switches are used": "fast_mode" not in server and "computer_use" not in server and "unified_exec" in server,
        "every server is switched off": "mcp_servers.demo-server.enabled=false" in server and "mcp_servers.already-off.enabled=false" in server and not any("plugin-server" in a for a in server),
        "no key reaches Codex": all(not any("API_KEY" in k for k in e["env"]) for e in runs),
        "only full folders to run things from": all(all(d.startswith("/") for d in e["path"].split(":")) for e in runs),
        "it works in an empty folder": all(not os.listdir(s["cwd"]) and os.stat(s["cwd"]).st_mode & 0o077 == 0 for s in starts),
        "signed out and key sign-in say what to do": all("codex login" in bad[m][0] for m in ["signed-out", "api-key"]),
        "a Codex that cannot be locked down is refused": all(not any(e.get("in", {}).get("method") == "thread/start" for e in l) and "Hello there" not in o for o, l in bad.values()),
        "a server still on is named": "plugin-server" in bad["mcp-still-on"][0],
        "doing something by itself ends it": all("stopped" in mid[m][0] for m in ["shell", "approval"]) and {"id": 900, "result": {"decision": "cancel"}} in [e.get("in") for e in mid["approval"][1]],
        "a stopped turn is called off": any(e.get("in", {}).get("method") == "turn/interrupt" for e in mid["shell"][1]),
        "the plan's limit is told": "usage limit" in mid["limit"][0],
        "a crash does not hang": "error" in mid["dies"][0],
        "missing Codex says how to get it": "Codex was not found" in missing,
        "a file others can change is never run": "Codex was not found" in open_to_all[0] and not open_to_all[1],
    }
finally: shutil.rmtree(tmp)
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
if not all(checks.values()):
    print(hello, full, {m: o[0][-300:] for m, o in {**bad, **mid}.items()}); sys.exit(1)
