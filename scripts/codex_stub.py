#!/usr/bin/env python3
"""A stand-in for the Codex tool, for tests only: no model, no network. Adapted from Freefall (tests/codex_stub.py), MIT License. See THIRD_PARTY.md.
It refuses to run unless Slipstream's lockdown is really in place.
CODEX_STUB_LOG: file for everything received. CODEX_STUB_MODE: which behaviour to play."""
import json, os, sys
MODE, LOG = os.environ.get("CODEX_STUB_MODE", "ok"), os.environ.get("CODEX_STUB_LOG")
FEATURES = ["shell_tool", "unified_exec", "apps", "plugins", "view_image", "multi_agent", "image_generation", "fast_mode"]
def log(o):
    if LOG: open(LOG, "a").write(json.dumps(o) + "\n")
def out(o): print(json.dumps(o), flush=True)
def servers(off):
    s = [{"name": "demo-server", "enabled": True}, {"name": "already-off", "enabled": False}]
    return s if "plugins" in off else s + [{"name": "plugin-server", "enabled": True}]
args = sys.argv[1:]
log({"argv": args, "cwd": os.getcwd(), "env": sorted(os.environ), "path": os.environ.get("PATH", "")})
disabled = [args[i + 1] for i, a in enumerate(args[:-1]) if a == "--disable"]
if args[:2] == ["features", "list"]:
    for f in FEATURES:
        if not (MODE == "no-shell-feature" and f == "shell_tool"): print(f"{f:<40} stable  true")
    sys.exit(0)
if args[-3:] == ["mcp", "list", "--json"]:
    if MODE == "mcp-list-fails": sys.exit(1)
    print("Name  Command" if MODE == "mcp-list-garbage" else json.dumps(servers(disabled))); sys.exit(0)
if args[:1] != ["app-server"]: sys.exit(2)
off = {a.split(".")[1] for a in args if a.startswith("mcp_servers.") and a.endswith(".enabled=false")}
if "shell_tool" not in disabled or off - {s["name"] for s in servers(disabled)}:
    print("stub: not locked down", file=sys.stderr); sys.exit(3)
turns = 0
for line in sys.stdin:
    m = json.loads(line); log({"in": m})
    method, rid, p = m.get("method"), m.get("id"), m.get("params") or {}
    if rid is None or method is None: continue
    if method == "initialize": out({"id": rid, "result": {}})
    elif method == "account/read": out({"id": rid, "result": {"account": None if MODE == "signed-out" else {"type": "apiKey"} if MODE == "api-key" else {"type": "chatgpt", "planType": "plus"}}})
    elif method == "mcpServerStatus/list":
        if MODE == "mcp-status-unsupported": out({"id": rid, "error": {"code": -32601, "message": "unknown method"}}); continue
        d = [{"name": n, "tools": {}} for n in sorted(off)] + ([{"name": "plugin-server", "tools": {"send": {}}}] if MODE == "mcp-still-on" else [])
        # Two pages, so a server hiding on the second is found too.
        out({"id": rid, "result": {"data": d[1:] if p.get("cursor") else d[:1], "nextCursor": None if p.get("cursor") else "p2"}})
    elif method == "thread/start":
        ok = p.get("sandbox") == "read-only" and p.get("approvalPolicy") == "never" and p.get("ephemeral") is True and (p.get("config") or {}).get("web_search") == "disabled"
        tools = bool(p.get("dynamicTools"))
        out({"id": rid, "result": {"thread": {"id": f"t{rid}{'x' if tools else ''}"}}} if ok else {"id": rid, "error": {"message": "stub: thread is not locked down"}})
    elif method == "turn/start":
        tid, base = p["threadId"], {"threadId": p["threadId"], "turnId": f"u{rid}"}
        say = lambda meth, **k: out({"method": meth, "params": {**base, **k}})
        out({"id": rid, "result": {"turn": {"id": f"u{rid}"}}})
        say("item/started", item={"type": "userMessage", "id": "m"}); say("item/started", item={"type": "reasoning", "id": "r"})
        if MODE == "hang": continue
        if MODE == "dies": print("stub: out of memory", file=sys.stderr); sys.exit(9)
        if MODE == "limit": say("error", error={"message": "You have hit your usage limit"}, willRetry=False); continue
        if MODE == "shell": say("item/started", item={"type": "commandExecution", "id": "c"}); continue
        if MODE == "approval": out({"id": 900, "method": "item/commandExecution/requestApproval", "params": {**base, "command": "ls"}}); continue
        if not tid.endswith("x"):  # the fast lane: plain text, in pieces
            for c in (["do", "ne He", "llo there"] if "say hello" in json.dumps(p["input"]) else ["lo", "ok"]): say("item/agentMessage/delta", itemId="a", delta=c)
            say("turn/completed", turn={"id": f"u{rid}", "status": "completed"}); continue
        turns += 1
        acts = [[{"tool": "zoom", "input": {"x1": 0, "y1": 0, "x2": 90, "y2": 60}}, {"tool": "write_on_screen", "input": {"name": "n", "text": "hi", "x": 50, "y": 50}}], [{"tool": "finish", "input": {"reply": "All good."}}]][min(turns, 2) - 1]
        say("item/started", item={"type": "dynamicToolCall", "id": "d", "tool": "slipstream_actions"})
        out({"id": 900 + turns, "method": "item/tool/call", "params": {**base, "callId": "c", "tool": "slipstream_actions", "namespace": None, "arguments": {"actions": acts}}})
    elif method == "turn/interrupt": out({"id": rid, "result": {}})
    else: out({"id": rid, "error": {"code": -32601, "message": "unsupported"}})
