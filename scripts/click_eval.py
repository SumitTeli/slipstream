#!/usr/bin/env python3
"""Times models on a made-up app window and checks each click lands. Needs ANTHROPIC_API_KEY and Google Chrome."""
import base64, http.client, json, os, pathlib, re, statistics, subprocess, sys, tempfile, time

W, H = 1280, 831
B = {  # name: x, y, w, h
    "New folder": (20, 60, 110, 26), "Search": (1010, 14, 240, 26), "Invoices": (20, 140, 180, 22), "Contracts": (20, 166, 180, 22),
    "Share": (900, 14, 60, 26), "Filter": (830, 14, 60, 26), "Cancel": (960, 780, 90, 30), "Save changes": (1065, 780, 130, 30), "x": (1226, 70, 16, 16),
}
html = "<body style='margin:0;font:13px -apple-system;background:#f4f4f6'>" + "".join(
    f"<div style='position:absolute;left:{x}px;top:{y}px;width:{w}px;height:{h}px;box-sizing:border-box;border:1px solid #bbb;border-radius:5px;background:#fff;text-align:center;line-height:{h-2}px'>{n}</div>"
    for n, (x, y, w, h) in B.items()) + "<div style='position:absolute;left:240px;top:66px;width:980px;height:24px;background:#ffe9a8;padding:4px'>Your trial ends in 3 days</div>" + "".join(
    f"<div style='position:absolute;left:240px;top:{120+i*30}px'>Document {i+1}.pdf &nbsp; edited {i+2} days ago</div>" for i in range(20))
TASKS = [("Open the Contracts folder", "Contracts"), ("Dismiss the yellow trial banner", "x"), ("Click the search box", "Search"),
         ("Save my changes", "Save changes"), ("Make a new folder", "New folder"), ("Filter the list", "Filter")]
d = pathlib.Path(tempfile.mkdtemp())
# The close button must sit above the banner.
(d / "p.html").write_text("<style>div:nth-of-type(9){z-index:2}</style>" + html)
subprocess.run(["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--headless", "--hide-scrollbars", f"--user-data-dir={d}/c",
                f"--window-size={W},{H}", f"--screenshot={d}/p.png", f"file://{d}/p.html"], check=True, capture_output=True)
subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", f"{d}/p.png", "--out", f"{d}/p.jpg"], check=True, capture_output=True)
print("picture:", d / "p.jpg")
img = base64.b64encode((d / "p.jpg").read_bytes()).decode()
src = (pathlib.Path(__file__).parent.parent / "Sources/Slipstream/Claude.swift").read_text()
system = re.search(r'static let system = """\n(.*?)\n    """', src, re.S)[1].replace("\n    ", "\n").strip()
def t(n, p, ty): return {"name": n, "description": n, "input_schema": {"type": "object", "properties": {p: {"type": ty}}, "required": [p], "additionalProperties": False}}
conn = http.client.HTTPSConnection("api.anthropic.com", timeout=60)
def run(model, effort, task, fast=False):
    body = {"model": model, "max_tokens": 4000, "stream": True, "output_config": {"effort": effort},
            "system": [{"type": "text", "text": system, "cache_control": {"type": "ephemeral"}}],
            "tools": [{"type": "computer_toolset_20260801"}, t("open_app", "name", "string"), t("press_element", "id", "integer")],
            "messages": [{"role": "user", "content": [{"type": "text", "text": task}, {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": img}}]}]}
    if fast: body["speed"] = "fast"
    s = time.time()
    conn.request("POST", "/v1/messages", json.dumps(body), {"x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01", "content-type": "application/json"})
    r = conn.getresponse()
    if r.status != 200: raise SystemExit(f"{model}: {r.status} {r.read()[:400]}")
    name, buf, first, click = None, "", None, None
    for line in r:
        if not line.startswith(b"data:"): continue
        e = json.loads(line[5:])
        if e["type"] == "content_block_start": name, buf = e["content_block"].get("name"), ""
        elif e["type"] == "content_block_delta": buf += e["delta"].get("partial_json", "")
        elif e["type"] == "content_block_stop" and name:
            if first is None: first = (time.time() - s) * 1000
            if name == "left_click" and click is None: click = json.loads(buf).get("coordinate")
            name = None
    return first, click
configs = [("claude-haiku-5-5", "low", False)]
if "--all" in sys.argv:  # costs far more
    sys.argv.remove("--all")
    configs += [("claude-sonnet-5-5", "low", False), ("claude-opus-5-5", "low", False), ("claude-opus-5-5", "low", True)]
for model, effort, fast in configs:
    run(model, effort, "Click Share", fast)  # fills the cache and opens the connection
    ms, hits, notes = [], 0, []
    for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 2):
        for task, want in TASKS:
            f, c = run(model, effort, task, fast)
            x, y, w, h = B[want]
            ok = bool(c) and x <= c[0] <= x + w and y <= c[1] <= y + h
            hits += ok
            if f: ms.append(f)
            if not ok: notes.append(f"{want}:{c}")
    n = len(TASKS) * (int(sys.argv[1]) if len(sys.argv) > 1 else 2)
    print(f"{model:20} {'fast' if fast else '    '} hits {hits}/{n}  first action p50 {statistics.median(ms):.0f} ms  max {max(ms):.0f} ms  misses {notes}", flush=True)
