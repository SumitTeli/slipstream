#!/usr/bin/env python3
"""Haiku only: what makes a multi-step reply faster? Made-up contact form. Needs ANTHROPIC_API_KEY and Google Chrome."""
import base64, http.client, json, os, pathlib, re, statistics, subprocess, sys, tempfile, time
W, H = 1280, 831
F = [("TextField", "Full name", 300, 150, 500, 30), ("TextField", "Email", 300, 210, 500, 30), ("TextField", "Company", 300, 270, 500, 30),
     ("CheckBox", "Subscribe to updates", 300, 330, 20, 20), ("Button", "Cancel", 560, 400, 100, 32), ("Button", "Save contact", 680, 400, 120, 32),
     ("Button", "Contacts", 20, 100, 180, 28), ("Button", "Groups", 20, 134, 180, 28), ("SearchField", "Search contacts", 980, 20, 260, 28)]
html = "<body style='margin:0;font:14px -apple-system;background:#f4f4f6'><h2 style='position:absolute;left:300px;top:80px'>New contact</h2>"
for r, n, x, y, w, h in F:
    inside = n if r in ("Button", "SearchField") else ""
    html += f"<div style='position:absolute;left:{x}px;top:{y}px;width:{w}px;height:{h}px;box-sizing:border-box;border:1px solid #aaa;border-radius:5px;background:#fff;text-align:center;line-height:{h-2}px'>{inside}</div>"
    if not inside: html += f"<div style='position:absolute;left:{x if r=='TextField' else x+30}px;top:{y-20 if r=='TextField' else y}px'>{n}</div>"
d = pathlib.Path(tempfile.mkdtemp()); (d / "p.html").write_text(html)
subprocess.run(["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "--headless", "--hide-scrollbars", f"--user-data-dir={d}/c",
                f"--window-size={W},{H}", f"--screenshot={d}/p.png", f"file://{d}/p.html"], check=True, capture_output=True)
subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "70", f"{d}/p.png", "--out", f"{d}/p.jpg"], check=True, capture_output=True)
img = {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": base64.b64encode((d / "p.jpg").read_bytes()).decode()}}
elems = {"type": "text", "text": '<screen_elements app="Contacts" window="New contact">\n' + "".join(f'{i+1} {r} "{n}" {x+w//2},{y+h//2}\n' for i, (r, n, x, y, w, h) in enumerate(F)) + "</screen_elements>"}
src = (pathlib.Path(__file__).parent.parent / "Sources/Slipstream/Claude.swift").read_text()
system = re.search(r'static let system = """\n(.*?)\n    """', src, re.S)[1].replace("\n    ", "\n").strip()
BATCH = "\n\nSpeed matters most. Every reply costs the user about a second, so put the whole remaining sequence in one reply: for a form, press each field and type into it, one after another, then press the final button. Stop early only when you cannot predict what the next screen will look like."
def t(n, p, ty, desc): return {"name": n, "description": desc, "input_schema": {"type": "object", "properties": {p: {"type": ty}}, "required": [p], "additionalProperties": False}}
tools = [{"type": "computer_toolset_20260801"}, t("open_app", "name", "string", "Open or switch to a Mac app by name, for example Safari."),
         t("press_element", "id", "integer", "Press a control by its id in the newest screen_elements list.")]
conn = http.client.HTTPSConnection("api.anthropic.com", timeout=60)
spent = 0.0
def run(task, think, content, sys_text):
    global spent
    body = {"model": "claude-haiku-5-5", "max_tokens": 4000, "stream": True, "output_config": {"effort": "low"}, "tools": tools,
            "system": [{"type": "text", "text": sys_text, "cache_control": {"type": "ephemeral"}}], "messages": [{"role": "user", "content": [{"type": "text", "text": task}] + content}]}
    if not think: body["thinking"] = {"type": "disabled"}
    s = time.time()
    conn.request("POST", "/v1/messages", json.dumps(body), {"x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01", "content-type": "application/json"})
    r = conn.getresponse()
    if r.status != 200: raise SystemExit(f"{r.status} {r.read()[:400]}")
    calls, name, buf, first, out = [], None, "", None, 0
    for line in r:
        if not line.startswith(b"data:"): continue
        e = json.loads(line[5:])
        if e["type"] == "message_start":
            u = e["message"]["usage"]; spent += (u["input_tokens"] + 1.25 * u.get("cache_creation_input_tokens", 0) + .1 * u.get("cache_read_input_tokens", 0)) * .1e-6
        elif e["type"] == "content_block_start": name, buf = e["content_block"].get("name"), ""
        elif e["type"] == "content_block_delta": buf += e["delta"].get("partial_json", "")
        elif e["type"] == "content_block_stop" and name:
            first = first or (time.time() - s) * 1000; calls.append((name, json.loads(buf or "{}"))); name = None
        elif e["type"] == "message_delta": out = e["usage"]["output_tokens"]; spent += out * .5e-6
    return first, (time.time() - s) * 1000, calls
def hit(c, i):
    r, n, x, y, w, h = F[i]
    if c[0] == "press_element": return c[1].get("id") == i + 1
    p = c[1].get("coordinate"); return c[0].endswith("_click") and bool(p) and x <= p[0] <= x + w and y <= p[1] <= y + h
def good(calls, want):
    """Every wanted step appears, in order."""
    k = 0
    for c in calls:
        if k < len(want) and (hit(c, want[k]) if isinstance(want[k], int) else c[0] == "type" and want[k] in c[1].get("text", "")): k += 1
    return k == len(want)
TASKS = [("Fill in Ada Lovelace, ada@example.com, company Analytical, then save the contact", [0, "Ada Lovelace", 1, "ada@example.com", 2, "Analytical", 5]),
         ("Put Grace Hopper as the name and subscribe her to updates, then save", [0, "Grace Hopper", 3, 5]),
         ("Open groups", [7]), ("Search my contacts for Turing", [8, "Turing"])]
N = int(sys.argv[1]) if len(sys.argv) > 1 else 3
print(f"{'setup':44} first p50  whole p50  actions  complete in one reply")
for label, think, content, st in [("now: thinking, picture + list", True, [elems, img], system), ("no thinking", False, [elems, img], system),
        ("thinking + batch prompt", True, [elems, img], system + BATCH), ("no thinking + batch prompt", False, [elems, img], system + BATCH),
        ("no thinking + batch prompt, list only", False, [elems], system + BATCH), ("no thinking + batch prompt, picture only", False, [img], system + BATCH)]:
    run("Open groups", think, content, st)
    f, w, a, ok = [], [], [], 0
    for _ in range(N):
        for task, want in TASKS:
            x, y, c = run(task, think, content, st)
            if x: f.append(x)
            w.append(y); a.append(len(c)); ok += good(c, want)
    print(f"{label:44} {statistics.median(f):6.0f} ms {statistics.median(w):7.0f} ms {statistics.mean(a):7.1f}   {ok}/{N*len(TASKS)}", flush=True)
print(f"spent about ${spent:.4f}")
