#!/usr/bin/env python3
"""Says the sentences from public voice-agent demos to the fast lane and checks the first plan. No screen, about 1 cent. Needs ANTHROPIC_API_KEY.
A pass means the first step is sensible, not that the whole task works."""
import http.client, json, os, pathlib, re, sys
src = (pathlib.Path(os.environ.get("PLANNER", pathlib.Path(__file__).parent.parent / "Sources/Slipstream/Planner.swift"))).read_text()
SYSTEM = re.search(r'static let system = """\n(.*?)\n    """', src, re.S)[1].replace("\n    ", "\n").strip()
DESK = 'app: Finder\nwindow: Desktop\ncontrols:'
NOTE = DESK + '\n\nearlier, oldest first:\n(written on screen now: hello = Yes, I can hear you)'
MAIL = 'app: Google Chrome\nsite: mail.google.com\nwindow: Inbox\ncontrols:\n1 Button "Compose"\n2 TextField "Search mail"\n3 Link "Inbox"\n4 Link "Drafts"'
DRAFT = 'app: Google Chrome\nsite: mail.google.com\nwindow: New Message\ncontrols:\n1 Button "Compose"\n2 ComboBox "To recipients"\n3 TextField "Subject"\n4 TextArea "Message Body" = "Hey Andrew, it has been a while. Skydive soon."\n5 Button "Send"\n6 Button "Formatting options"\n7 Button "Underline"\n8 PopUpButton "Font"'
BOOTH = 'app: Photo Booth\nwindow: Photo Booth\ncontrols:\n1 Button "Take photo"\n2 Button "Effects"\n3 RadioButton "Take a still picture"'
VIDEO = 'app: QuickTime Player\nwindow: devday.mov\ncontrols:\n1 Button "Play"\n2 Slider "timeline"\n3 Button "Full screen"'
PREM = 'app: Adobe Premiere Pro\nwindow: edit.prproj\ncontrols:\n1 MenuBarItem "File"\n2 MenuBarItem "Edit"\n3 MenuBarItem "Sequence"'
CAL = 'app: Calendar\nwindow: Calendar\ncontrols:\n1 Button "Today"\n2 Button "Creative crit, 2 PM to 3 PM"\n3 Button "Neighborhood potluck, 6 PM"\n4 Button "Next day"'
EX = 'app: Google Chrome\nsite: excalidraw.com\nwindow: Excalidraw\ncontrols:\n1 RadioButton "Rectangle"\n2 RadioButton "Arrow"\n3 RadioButton "Text"'
T = [("on-screen text", "can you write that in red", NOTE, r"^color #"), ("on-screen text", "make it way bigger", NOTE, r"^size (large|huge)"), ("on-screen text", "get rid of that", NOTE, r"^(erase|clear)"),
     ("game", "can you go to 2048", DESK, r"^open_url \S*2048"), ("game", "can you actually play the game yourself", 'app: Google Chrome\nsite: play2048.co\nwindow: 2048\ncontrols:\n1 Button "New Game"\n  Score 120', r"^(look|key|watch|next)"),
     ("email", "go to gmail and draft a new email", DESK, r"^open_url \S*mail\.google\S*\s+(next|done)"), ("email", "write it to andrew, make the subject skydive", DRAFT, r"press 2[\s\S]*type andrew[\s\S]*(next|press 3)"), ("email", "underline every instance of skydive in the email", DRAFT, r"(?![\s\S]*^watch)[\s\S]*^look"), ("email", "press send", DRAFT, r"^press 5"),
     ("drawing", "close this and open excalidraw", MAIL, r"(close_tabs|close_windows front|key cmd\+w)\s+open_url \S*excalidraw"), ("drawing", "draw a box that says client with an arrow to a box that says server", EX, r"(?![\s\S]*^type)[\s\S]*^look"),
     ("video search", "go to videos on the desktop and open the devday one", DESK, r"(?![\s\S]*^watch)[\s\S]*^(look|next|open_app finder)"), ("video search", "find the spot where a man on stage wears sunglasses", VIDEO, r"(?![\s\S]*^watch)[\s\S]*^look"),
     ("rock paper scissors", "open photo booth", DESK, r"^open_app photo booth\s+done"), ("rock paper scissors", "this is luke on the left and ryan on the right, put a label above each head", BOOTH, r"(?![\s\S]*^watch)[\s\S]*^look"),
     ("rock paper scissors", "keep the score, start at zero, and if luke wins take a photo, luke is on the left in blue", BOOTH, r"(?=[\s\S]*^write )[\s\S]*^watch .*luke.*photo"),
     ("illustrator", "open illustrator and make a new square document", DESK, r"^open_app (adobe )?illustrator\s+(next|key|look)"), ("premiere", "put the playhead at 15 minutes and 15 seconds", PREM, r"(?![\s\S]*^watch)[\s\S]*^(look|key|press)"), ("premiere", "no i dont like that go back", PREM, r"^key cmd\+z"),
     ("calendar", "move the crit to tomorrow", CAL, r"(?![\s\S]*^watch)[\s\S]*^(press 2|look)"), ("calendar", "what is happening today", CAL, r"^done .*(crit|potluck)"), ("music", "start my morning playlist", DESK, r"open_(app|url)"),
     ("shopping", "read the recipe i am holding up to the camera and list the ingredients", BOOTH, r"look"), ("email", "every time i snap my fingers hit send", DRAFT, r"(?![\s\S]*^(whenever|watch|press))[\s\S]*^done ")]
c = http.client.HTTPSConnection("api.anthropic.com", timeout=60); by = {}
for k in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
    for g, said, ctx, want in T:
        b = {"model": "claude-haiku-5-5", "max_tokens": 3000, "output_config": {"effort": "low"}, "system": [{"type": "text", "text": SYSTEM, "cache_control": {"type": "ephemeral"}}], "messages": [{"role": "user", "content": f"{ctx}\n\nrequest: {said}"}]}
        c.request("POST", "/v1/messages", json.dumps(b), {"x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01", "content-type": "application/json"})
        t = "".join(x.get("text", "") for x in json.load(c.getresponse())["content"]).strip(); ok = bool(re.search(want, t, re.I | re.M)); by.setdefault(g, []).append(ok)
        if k == 0 or not ok: print("ok " if ok else "BAD", said[:62], "->", t.replace("\n", " | ")[:150])
print(); [print(f"{g:20} {sum(v)}/{len(v)}") for g, v in by.items()]
