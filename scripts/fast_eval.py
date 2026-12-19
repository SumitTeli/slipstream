#!/usr/bin/env python3
"""Times the text-only fast lane on Haiku and checks its plans. Needs ANTHROPIC_API_KEY. Costs about 1 cent."""
import http.client, json, os, pathlib, re, statistics, sys, time
src = pathlib.Path(os.environ.get("PLANNER", pathlib.Path(__file__).parent.parent / "Sources/Slipstream/Planner.swift"))
SYSTEM = re.search(r'static let system = """\n(.*?)\n    """', src.read_text(), re.S)[1].replace("\n    ", "\n").strip()
YT = 'app: Brave Browser\nsite: www.youtube.com\nwindow: YouTube\ncontrols:\n1 TextField "Address and search bar"\n2 ComboBox "Search"\n3 Button "Search"\n4 Link "MrBeast - $1 vs $1,000,000 Hotel"\n5 Link "Lofi beats to study to"\n6 Button "Subscribe"'
CH = 'app: Google Chrome\nwindow: Who is using Chrome?\ncontrols:\n1 Button "Ravi Work"\n2 Button "Sam Home"\n3 Button "Guest mode"'
MAIL = 'app: Mail\nwindow: Inbox\ncontrols:\n1 Button "New Message"\n2 Button "Reply"\n3 Button "Delete"\n4 SearchField "Search"'
DESK = 'app: Finder\nwindow: Desktop\ncontrols:'
T = [("YouTube YouTube open search mister berast", YT, r"(open_url \S*youtube\S*results\S*mr\W*beast\S*|press 2\s+type mr\W*beast\s+(key return|press 3))\s+done"), ("play the hotel one", YT, r"press 4"), ("open the first video", YT, r"press 4"),
     ("open chrome and search cheap flights to mumbai next friday", DESK, r"open_url \S*(google|kayak|flights)\S*mumbai"), ("use the sam one", CH, r"press 2"),
     ("what does this error mean", DESK, r"look"), ("uh can you close brave for me", YT, r"quit_app brave"), ("play sidhu moose wala on youtube", DESK, r"open_url \S*youtube\S*sidhu\S*\s+next"),
     ("write an email to sam saying I will be late", MAIL, r"press 1|look"), ("click the blue button at the bottom", YT, r"look"), ("make it full screen", YT, r"key|look"),
     ("open my gmail", DESK, r"open_url \S*mail\.google\S*\s+done"), ("find lo fi music here", YT, r"open_url \S*youtube\S*results|press 2"), ("drag this file to the trash", DESK, r"look|key cmd\+(delete|backspace)"),
     ("remember i always use brave", DESK, r"remember .*brave"),
     ("shut all the windows of chrome", DESK, r"close_windows (google )?chrome"), ("clear my whole screen close everything", DESK, r"close_windows all"),
     ("open youtube", DESK, r"open_url \S*youtube\.com/?\s+done"), ("search on google best pizza near me", DESK, r"open_url \S*google\S*pizza\S*\s+done"),
     ("play mr beast hotel video on youtube\nalready done, continue from here: open_url https://www.youtube.com/results?search_query=mr+beast+hotel", YT, r"press 4\s+done")]
OWN = r"open_url https://(www\.|studio\.|m\.)?youtube\.com(/(profile|feed/you|account|channel_switcher|feed/library)?)?\s+(done|next)"
# Never mentioned in the instructions: this is the score that matters.
SHOP = 'app: Safari\nsite: shop.test/cart\nwindow: %s\ncontrols:\n1 Link "Home"\n2 Button "Save for later"\n3 Link "Saved items"\n%s'
# After a step, the Mac reports what it saw. The right answer depends on what is now in front.
CHECKS = [("save this for later\nalready done, continue from here: press 2; (check: nothing on screen changed)", SHOP % ("Cart", "  Blue kettle $19"), r"press 2|press 3|look"),
          ("save this for later\nalready done, continue from here: press 2; (check: nothing on screen changed)", SHOP % ("Cart", "  Blue kettle is in your saved items"), r"^done"),
          ("open my notes site\nalready done, continue from here: open_url https://notes.test/me; (check: it landed on login.notes.test instead of notes.test)", 'app: Safari\nsite: login.notes.test\nwindow: Sign in\ncontrols:\n1 TextField "Email"\n2 TextField "Password"\n3 Button "Sign in"', r"^done"),
          ("open the pricing page\nalready done, continue from here: open_url https://acme.test/prices; (check: the page shows an error: 404 Not Found)", 'app: Safari\nsite: acme.test/prices\nwindow: 404 Not Found\ncontrols:\n1 Link "Home"\n2 Link "Pricing"', r"press 2|open_url https://(www\\.)?acme\\.test/pricing"),
          ("open spotify\nalready done, continue from here: open_app Spotify; (check: Finder is in front, not Spotify)", DESK, r"open_(app|url)|^done|next|look")]
PREV = 'app: Preview\nwindow: photo.png\ncontrols:\n1 MenuBarItem "Preview"\n2 MenuBarItem "File"\n3 MenuBarItem "Edit"\n4 MenuBarItem "View"\n5 MenuBarItem "Tools"\n6 Button "Zoom In"\n7 Button "Markup"\n8 Button "Rotate"\n9 Button "Share"'
OPEN = PREV.replace('3 MenuBarItem "Edit"', '3 MenuItem "Open"\n10 MenuItem "Export..."\n11 MenuItem "Export as PDF..."\n12 MenuItem "Print..."\n13 MenuItem "Move to Trash"')
NOACT = r"(?![\s\S]*^(press|type|key|open_|quit_))"
# Teaching must only draw, and only what is in front right now.
TEACH = [("show me how to export this as a jpeg", PREV, r"^" + NOACT + r"[\s\S]*^show 2 [\s\S]*^next"), ("how do i export this as jpeg\nalready done, continue from here: showed: Open the File menu; (the user did that)", OPEN, r"^" + NOACT + r"[\s\S]*^show 10 "),
         ("where is the rotate button", PREV, r"^" + NOACT + r"[\s\S]*^show 8 [\s\S]*^done"), ("teach me how to draw on this picture", PREV, r"^" + NOACT + r"[\s\S]*^show 7 "), ("make the drawings green", PREV, r"^color #\w{6}\s+done"),
         ("clear the drawings", PREV, r"^clear(\s+done|$)"), ("rotate this", PREV, r"^press 8\s+done"), ("explain what markup means", PREV, r"^(explain|done) ")]
CODE = 'app: Code\nwindow: main.py\ncontrols:\n1 MenuBarItem "File"\n2 TextField "Search files"\n3 Button "Run"\n4 Link "README.md"\n\nother open windows, not in front:\n'
WINS = CODE + 'window 1: Google Chrome, "YouTube", left screen\nwindow 2: CapCut, "My project", middle screen\nwindow 3: Code, "notes.md", right screen'
# Three screens: the request is about a window that is open but not in front.
WINDOWS = [("how do i search on youtube", WINS, r"\A(.*\n\n)?window 1\n"), ("show me how to search on youtube", CODE + 'window 1: CapCut, "My project", middle screen', r"^open_url \S*youtube\.com\S*\s+next"),
           ("go to my capcut project", WINS, r"^window 2\s+done"), ("show me how to export my video", WINS, r"^window 2\n(next|show|explain)"), ("run this", WINS, r"^press 3\s+done"), ("show me how to search files here", WINS, r"^(?![\s\S]*^window)[\s\S]*^show 2 "),
           ("open the window on the right screen", WINS, r"^window 3\s+done")]
DL = 'app: Safari\nsite: files.test\nwindow: Downloads\ncontrols:\n1 Link "big-file.zip"\n  Downloading 42%\n  Status: in progress'
GRID = 'app: Google Chrome\nsite: 127.0.0.1\nwindow: Grid test\ncontrols:\n1 Button "Back"\n2 Button "Reload"\n3 TextField "Address and search bar"\n  Click the square'
# Standing instructions and on-screen notes.
WATCH = [("tell me when the status says finished", DL, r"^whenever .*finished.*\| say .+\n+done"), ("every time a skip button shows up press it", YT, r"^whenever skip.* \| press\s+done"),
         ("keep score of this chess game, me against ravi", YT, r"(?=[\s\S]*^write \S+ )[\s\S]*^watch .*ravi"), ("let me know if someone raises their hand in this video call", YT, r"^watch .*hand"), ("write hello everyone in big red letters", DESK, r"(?=[\s\S]*^write \S+ hello everyone)(?=[\s\S]*^color #)(?=[\s\S]*^size (large|huge))"),
         ("make it way bigger\n\n(written on screen now: greeting = Hello everyone)", DESK, r"^size (large|huge)"), ("get rid of that text\n\n(written on screen now: greeting = Hello everyone)", DESK, r"^(erase greeting|clear)"),
         ("click the red dot each time it pops up somewhere else", YT, r"^chase$"), ("hit the moving target as fast as you can", DESK, r"^chase$"), ("click the blue square every time it jumps to a new place", GRID, r"^chase$"), ("keep clicking the circle wherever it goes", GRID, r"^chase$"),
         ("put a checklist on screen: milk, eggs, bread", DESK, r"^write \S+ .*milk.* / .*eggs.* / .*bread")]
HELD = [("all tab and open my channel", YT, r"(close_tabs|key cmd\+t)\s+" + OWN), ("cloze all the tab open my chanel again", YT, r"close_tabs\s+" + OWN), ("open my channel", DESK, OWN),
        ("show me my amazon orders", DESK, r"open_url \S*amazon\.\S*order"), ("pull up my github repos", DESK, r"open_url https://github\.com\S*\s+(done|next)"), ("go to my linkedin profile", DESK, r"open_url \S*linkedin\.com/in/me|open_url \S*linkedin\.com\S*\s+next"),
        ("find headphones under two thousand on flipkart", DESK, r"open_url \S*flipkart\.com/search\S*headphone"), ("directions from pune to mumbai", DESK, r"open_url \S*(google\.\S*/maps|maps\.google)\S*mumbai"), ("tabs band karo aur youtube kholo", YT, r"close_tabs\s+open_url \S*youtube\.com"),
        ("bring back the tab i just closed", YT, r"key (cmd|super)\+shift\+t"), ("private window please", YT, r"key (cmd|super)\+shift\+n"), ("shut these tabs and then pull up spotify", YT, r"close_tabs\s+open_(app|url) \S*spotify"),
        ("i want to see trending movies netflix", DESK, r"open_url \S*netflix\.com"), ("what is the capital of peru", DESK, r"done .*lima|open_url \S*google"), ("wikipedia who is ada lovelace", DESK, r"open_url \S*wikipedia\.org\S*ada"),
        ("translate good morning to japanese", DESK, r"open_url \S*translate|done .*"), ("watch later list on youtube", DESK, r"open_url \S*youtube\.com/playlist\?list=WL")]
conn = http.client.HTTPSConnection("api.anthropic.com", timeout=60); spent = 0
def run(said, ctx, think):
    global spent
    b = {"model": "claude-haiku-5-5", "max_tokens": 3000, "stream": True, "output_config": {"effort": "low"}, "system": [{"type": "text", "text": SYSTEM, "cache_control": {"type": "ephemeral"}}],
         "messages": [{"role": "user", "content": f"{ctx}\n\nrequest: {said}"}]}
    if not think: b["thinking"] = {"type": "disabled"}
    s = time.time(); conn.request("POST", "/v1/messages", json.dumps(b), {"x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01", "content-type": "application/json"})
    r = conn.getresponse()
    if r.status != 200: raise SystemExit(r.read()[:400])
    text, first = "", None
    for line in r:
        if not line.startswith(b"data:"): continue
        e = json.loads(line[5:])
        if e["type"] == "content_block_delta": text += e["delta"].get("text", "")
        if first is None and ("\n" in text.strip() or e["type"] == "message_stop"): first = (time.time() - s) * 1000
        if e["type"] == "message_start": u = e["message"]["usage"]; spent += (u["input_tokens"] + 1.25 * u.get("cache_creation_input_tokens", 0) + .1 * u.get("cache_read_input_tokens", 0)) * .1e-6
        if e["type"] == "message_delta": spent += e["usage"]["output_tokens"] * .5e-6
    return first, (time.time() - s) * 1000, text.strip()
N = int(sys.argv[1]) if len(sys.argv) > 1 else 2
run("scroll down", DESK, True)
THINK = "--no-think" not in sys.argv
for name, cases in (("known", T), ("never seen", HELD), ("after a check", CHECKS), ("teaching", TEACH), ("other windows", WINDOWS), ("watching and notes", WATCH)):
    f, w, ok = [], [], 0
    for k in range(N):
        for said, ctx, want in cases:
            a, b, text = run(said, ctx, THINK); f.append(a); w.append(b)
            good = bool(re.search(want, text, re.I | re.M)); ok += good
            if not good or k == 0 and name != "known": print("  " if good else "X ", said.split("\n")[0], "->", text.replace("\n", " | "))
    f.sort(); print(f"{name}: right {ok}/{len(f)}  first action p50 {statistics.median(f):.0f} ms  p90 {f[int(len(f)*.9)]:.0f} ms  whole p50 {statistics.median(w):.0f} ms", flush=True)
print(f"spent about ${spent:.4f}")
