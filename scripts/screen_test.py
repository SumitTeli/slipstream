#!/usr/bin/env python3
"""Everyday tasks on the real screen, checked by what the Mac shows afterwards, not by what the AI says.
Takes over the main display for about fifteen minutes (31 and 32 are games: TypeRacer and a public skribbl.io room); windows it opens are kept there and closed afterwards.
Uses your key (Haiku, a few cents). Usage: screen_test.py <Slipstream binary> [task number or words ...]"""
import os, pathlib, re, subprocess, sys, tempfile, time

BIN = sys.argv[1]
ONLY = sys.argv[2:]
HOME = pathlib.Path.home()
TMP = pathlib.Path(tempfile.mkdtemp(prefix="slipstream-screen-"))
BOUNDS = "{60, 60, 1400, 1000}"  # on the main display, which starts at 0,0


def osa(s, wait=20):
    try:
        r = subprocess.run(["osascript", "-e", s], capture_output=True, text=True, timeout=wait)
    except subprocess.TimeoutExpired:
        print("      (a check did not answer in 20 s: is a macOS permission question open?)")
        return ""
    return r.stdout.strip()


def running(app):
    return osa(f'application "{app}" is running') == "true"


def quit_app(app):
    if running(app):
        osa(f'tell application "{app}" to quit saving no')
        for _ in range(40):
            if not running(app):
                break
            time.sleep(0.1)


def clip():
    return subprocess.run(["pbpaste"], capture_output=True, text=True).stdout


def clip_info():
    return osa("clipboard info")


def set_clip(t):
    subprocess.run(["pbcopy"], input=t, text=True)


def page_text(app):
    pid = osa(f'tell application "System Events" to unix id of process "{app}"')
    return subprocess.run([BIN, "page", pid], capture_output=True, text=True, timeout=30).stdout if pid else ""


# --- Chrome window of our own, so your own windows and tabs are left alone ---
CHROME = {"id": None}


def chrome_window(url="about:blank"):
    if CHROME["id"] is None or osa(f'tell application "Google Chrome" to exists window id {CHROME["id"]}') != "true":
        CHROME["id"] = osa(f'tell application "Google Chrome"\nset w to make new window\nset bounds of w to {BOUNDS}\nreturn id of w\nend tell')
    w = CHROME["id"]
    osa(f'tell application "Google Chrome"\nset URL of active tab of window id {w} to "{url}"\nset index of window id {w} to 1\nactivate\nend tell')
    time.sleep(1.2)


def chrome_url():
    return osa(f'tell application "Google Chrome" to URL of active tab of window id {CHROME["id"]}') if CHROME["id"] else ""


def chrome_title():
    return osa(f'tell application "Google Chrome" to title of active tab of window id {CHROME["id"]}') if CHROME["id"] else ""


def chrome_tabs():
    return int(osa(f'tell application "Google Chrome" to count tabs of window id {CHROME["id"]}') or 0) if CHROME["id"] else 0


def chrome_close():
    if CHROME["id"] and osa(f'tell application "Google Chrome" to exists window id {CHROME["id"]}') == "true":
        osa(f'tell application "Google Chrome" to close window id {CHROME["id"]}')
    CHROME["id"] = None


FORM = TMP / "form.html"
FORM.write_text("""<!doctype html><title>Sign up</title><body style="font:20px sans-serif;margin:40px">
<h1>Sign up</h1><label>Name <input id=n></label><br><br><label>Email <input id=e></label><br><br>
<button style="background:#2563eb;color:#fff;font-size:20px;padding:10px 24px" onclick="document.title='Sent '+n.value+' '+e.value">Submit</button>
<button style="background:#dc2626;color:#fff;font-size:20px;padding:10px 24px;margin-left:20px" onclick="document.title='Red pressed'">Cancel</button>
<p>The capital of Australia is Canberra.</p></body>""")


def textedit(text=""):
    """A rich-text document of our own, opened directly, so TextEdit shows no Open window first."""
    quit_app("TextEdit")
    doc = TMP / f"doc{int(time.time() * 1000)}.rtf"
    body = text.replace("\\", "\\\\").replace("{", "\\{").replace("}", "\\}")
    doc.write_text("{\\rtf1\\ansi{\\fonttbl\\f0 Helvetica;}\\f0\\fs28 " + body + "}")
    subprocess.run(["open", "-a", "TextEdit", str(doc)])
    for _ in range(50):
        if osa('tell application "TextEdit" to count documents') not in ("", "0"):
            break
        time.sleep(0.1)
    osa(f'tell application "TextEdit"\nactivate\nset bounds of front window to {BOUNDS}\nend tell')
    time.sleep(0.8)


def te_text():
    return osa('tell application "TextEdit" to text of document 1')


def bold_words():
    return osa('tell application "TextEdit"\nset r to {}\nrepeat with w in words of text of document 1\nif font of w contains "Bold" then set end of r to (w as string)\nend repeat\nreturn r\nend tell')


def finder_front():
    osa('tell application "Finder" to activate')
    time.sleep(0.5)


def calc():
    quit_app("Calculator")


def note_exists(name):
    return osa(f'tell application "Notes" to (count of (notes whose name contains "{name}")) > 0') == "true"


def note_body(name):
    return osa(f'tell application "Notes" to plaintext of first note whose name contains "{name}"')


def del_notes(name):
    osa(f'tell application "Notes" to delete (notes whose name contains "{name}")')
    quit_app("Notes")


def reminder(name):
    return osa(f'tell application "Reminders" to (count of (reminders whose name contains "{name}")) > 0') == "true"


def del_reminders(name):
    osa(f'tell application "Reminders" to delete (reminders whose name contains "{name}")')
    quit_app("Reminders")


def event(name):
    return osa(f'tell application "Calendar"\nset n to 0\nrepeat with c in calendars\nset n to n + (count of (events of c whose summary contains "{name}"))\nend repeat\nreturn n\nend tell', wait=90) not in ("", "0")


def del_events(name):
    osa(f'tell application "Calendar"\nrepeat with c in calendars\ndelete (events of c whose summary contains "{name}")\nend repeat\nend tell', wait=90)
    quit_app("Calendar")


DESK = HOME / "Desktop"
VOL = {}

# (name, setup, request, check -> bool, cleanup, extra env)
T = [
    ("calc multiply", calc, "open calculator and work out 12 times 7", lambda o: "84" in page_text("Calculator"), lambda: None, {}),
    ("calc percent", lambda: None, "what is 15 percent of 80", lambda o: re.search(r"\b12\b", o + page_text("Calculator")), lambda: quit_app("Calculator"), {}),
    ("type text", lambda: textedit(), "type hello from slipstream", lambda o: "hello from slipstream" in te_text().lower(), lambda: None, {}),
    ("bold a word", lambda: None, "make the word slipstream bold", lambda o: "slipstream" in bold_words().lower() and "hello" not in bold_words().lower(), lambda: None, {}),
    ("copy all", lambda: set_clip("nothing"), "select all the text and copy it", lambda o: "hello from slipstream" in clip().lower(), lambda: None, {}),
    ("shopping list", lambda: textedit(), "write a shopping list with milk, eggs and bread, one per line",
     lambda o: all(w in te_text().lower() for w in ("milk", "eggs", "bread")) and te_text().count("\n") >= 2, lambda: quit_app("TextEdit"), {}),
    ("replace word", lambda: textedit("I love cats and cats love me"), "change every cats to dogs", lambda o: te_text().count("dogs") == 2 and "cats" not in te_text(), lambda: quit_app("TextEdit"), {}),
    ("new note", lambda: del_notes("Slipstream test"), "make a new note called Slipstream test that says milk and eggs",
     lambda o: note_exists("Slipstream test") and "milk" in note_body("Slipstream test").lower(), lambda: del_notes("Slipstream test"), {}),
    ("reminder", lambda: del_reminders("water the plants"), "remind me to water the plants", lambda o: reminder("water the plants"), lambda: del_reminders("water the plants"), {}),
    ("calendar event", lambda: del_events("Slipstream check"), "add an event tomorrow at 3 pm called Slipstream check", lambda o: event("Slipstream check"), lambda: del_events("Slipstream check"), {}),
    ("make folder", finder_front, "make a folder on the desktop called Slipstream Test", lambda o: (DESK / "Slipstream Test").is_dir(),
     lambda: (DESK / "Slipstream Test").is_dir() and (DESK / "Slipstream Test").rmdir(), {}),
    ("open downloads", finder_front, "open my downloads folder", lambda o: "Downloads" in osa('tell application "Finder" to name of front window'),
     lambda: osa('tell application "Finder" to close front window'), {}),
    ("go to site", lambda: chrome_window(), "go to wikipedia", lambda o: "wikipedia.org" in chrome_url(), lambda: None, {}),
    ("site search", lambda: None, "search wikipedia for octopus", lambda o: "octopus" in chrome_url().lower(), lambda: None, {}),
    ("go back", lambda: None, "go back", lambda o: "octopus" not in chrome_url().lower() and "wikipedia" in chrome_url(), lambda: None, {}),
    ("new tab", lambda: chrome_window("https://example.com"), "open github in a new tab", lambda o: chrome_tabs() >= 2 and "github.com" in chrome_url(), lambda: None, {}),
    ("close tab", lambda: None, "close this tab", lambda o: chrome_tabs() == 1 and "example.com" in chrome_url(), lambda: None, {}),
    ("youtube search", lambda: chrome_window(), "search youtube for lofi music", lambda o: "youtube.com/results" in chrome_url() and "lofi" in chrome_url().lower(), lambda: None, {}),
    ("fill form", lambda: chrome_window(FORM.as_uri()), "fill in the name Alex and the email alex@example.com, then submit",
     lambda o: chrome_title() == "Sent Alex alex@example.com", lambda: None, {}),
    ("color button", lambda: chrome_window(FORM.as_uri()), "press the red button", lambda o: chrome_title() == "Red pressed", lambda: None, {}),
    ("read page", lambda: chrome_window(FORM.as_uri()), "what is the capital of australia according to this page", lambda o: "canberra" in o.lower(), lambda: None, {}),
    ("show only", lambda: chrome_window(FORM.as_uri()), "click the submit button", lambda o: chrome_title() == "Sign up", lambda: None, {"SLIPSTREAM_SHOW_ONLY": "1"}),
    ("copy picture", lambda: (chrome_window(FORM.as_uri()), set_clip("nothing")), "copy the sign up heading as a picture", lambda o: "PNGf" in clip_info() or "TIFF" in clip_info(), lambda: chrome_close(), {}),
    ("write on screen", lambda: None, "write hello in big red letters", lambda o: not o.lower().startswith("error"), lambda: None, {}),
    ("draw", lambda: None, "draw an arrow pointing at the apple menu", lambda o: not o.lower().startswith("error"), lambda: None, {}),
    ("volume", lambda: VOL.setdefault("v", osa("output volume of (get volume settings)")), "set the volume to 20 percent",
     lambda o: abs(int(osa("output volume of (get volume settings)") or -99) - 20) <= 7, lambda: osa(f'set volume output volume {VOL["v"]}'), {}),
    ("open settings", lambda: quit_app("System Settings"), "open the wifi settings", lambda o: running("System Settings") and "wi" in osa('tell application "System Events" to name of front window of process "System Settings"').lower(),
     lambda: quit_app("System Settings"), {}),
    ("quit app", lambda: (osa('tell application "Calculator" to activate'), time.sleep(1)), "quit calculator", lambda o: not running("Calculator"), lambda: quit_app("Calculator"), {}),
    ("find file", finder_front, "show the LICENSE file from the slipstream folder in finder", lambda o: "slipstream" in osa('tell application "Finder" to name of front window').lower(),
     lambda: osa('tell application "Finder" to close front window'), {}),
    ("question", lambda: None, "how many days are in a leap year", lambda o: "366" in o, lambda: None, {}),
    # Games: the hardest test. Judged by the page's own result, and worth watching too.
    # One plain command from a blank window: finding the site, cookie notices, names, countdowns and the race are all its job.
    ("typeracer", lambda: chrome_window(), "play typeracer and win",
     lambda o: re.search(r"\b\d{2,3}\s*wpm\b", page_text("Google Chrome"), re.I) is not None, lambda: None, {"_timeout": "240"}),
    ("skribbl", lambda: chrome_window(), "play skribbl and win",
     lambda o: (m := re.search(r"(\d+)\s*points", page_text("Google Chrome"), re.I)) is not None and int(m.group(1)) > 0, lambda: chrome_close(), {"_timeout": "330", "SLIPSTREAM_WATCH_SECONDS": "270"}),
]


def offscreen():
    """Windows of the apps under test that landed on another display."""
    out = osa('tell application "System Events" to get {name, position} of (windows of (processes whose name is in {"Calculator","TextEdit","Notes","Reminders","Calendar","System Settings"}))')
    return [int(x) for x in re.findall(r"-\d+", out)]


def main():
    env = dict(os.environ)
    for line in (HOME / "REA/.env").read_text().splitlines() if (HOME / "REA/.env").exists() else []:
        if "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            env.setdefault(k.strip(), v.strip().strip('"'))
    results = []
    for i, (name, setup, said, check, cleanup, extra) in enumerate(T, 1):
        if ONLY and str(i) not in ONLY and not any(o in name for o in ONLY):
            continue
        try:
            setup()
        except Exception as e:
            print(f"      setup: {e}")
        start = time.time()
        try:
            limit = int(extra.get("_timeout", 90))
            r = subprocess.run([BIN, "run", "--warm", said], capture_output=True, text=True, timeout=limit, env={**env, **{k: v for k, v in extra.items() if not k.startswith("_")}})
            out = (r.stdout + r.stderr).strip()
        except subprocess.TimeoutExpired as e:
            out = "TIMEOUT " + (e.stdout or b"").decode()[-300:]
        took = time.time() - start - 1.2  # --warm waits 1.2 s first, as holding the key does
        time.sleep(0.5)
        try:
            ok = bool(check(out.split("READY", 1)[-1].strip().splitlines()[-1] if out else ""))
        except Exception as e:
            ok, out = False, out + f"\ncheck failed: {e}"
        if offscreen():
            out += "\nNOTE: a window opened on another display"
        results.append((i, name, ok, took))
        steps = [l[2:] for l in out.splitlines() if l.startswith("- ")]
        print(f"{'ok ' if ok else 'BAD'} {i:2} {name:16} {took:5.1f}s  {said}")
        if name in ("typeracer", "skribbl"):
            t = page_text("Google Chrome")
            print("      result:", " | ".join(sorted(set(re.findall(r"\b\d{1,3}\s*wpm\b|\b\d+\s*points\b|\b\d+(?:st|nd|rd|th) place\b|\b\d+% accuracy|accuracy:?\s*\d+%", t, re.I))))[:300])
            print("      steps:", " | ".join(steps)[:600])
        if not ok:
            print("      steps:", " | ".join(steps)[:400])
            print("      said: ", out.splitlines()[-1][:300] if out else "")
        try:
            cleanup()
        except Exception as e:
            print("      cleanup:", e)
    chrome_close()
    good = sum(r[2] for r in results)
    times = sorted(r[3] for r in results)
    print(f"\n{good}/{len(results)} passed, median {times[len(times)//2]:.1f}s, slowest {times[-1]:.1f}s" if results else "nothing ran")


if __name__ == "__main__":
    main()
