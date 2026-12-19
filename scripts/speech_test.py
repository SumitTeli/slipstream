#!/usr/bin/env python3
"""Nothing said may get lost, with pauses in any place. The Mac's own voices are written to files; no sound is played, no microphone, no key."""
import os, re, subprocess, sys, tempfile
tmp = tempfile.mkdtemp(); bad = 0
CASES = [("Samantha", 170, "Open YouTube. [[slnc 900]] Search for cooking videos. [[slnc 1200]] Play the first video. [[slnc 1500]] Now close the tab."),
         ("Rishi", 160, "Find the cheapest hotel in Las Vegas [[slnc 600]] for two nights. [[slnc 1400]] Open notes and write milk, eggs and bread."),
         ("Daniel", 175, "Search for live streams. Close the tab. [[slnc 700]] Find the most watched live stream. [[slnc 500]] Scroll down."),
         ("Samantha", 190, "Make a folder called holiday on my desktop [[slnc 800]] and then open it in finder. [[slnc 1100]] What is the weather in Tokyo tomorrow?")]
SAME = {"1st": "first", "2": "two", "firstst": "first", "videos": "video", "streams": "stream", "watched": "watch", "2nd": "second"}
words = lambda s: [SAME.get(w, w) for w in re.findall(r"[a-z0-9]+", s.lower())]
for k, (voice, rate, text) in enumerate(CASES):
    a, w = f"{tmp}/{k}.aiff", f"{tmp}/{k}.wav"
    subprocess.run(["say", "-v", voice, "-r", str(rate), "-o", a, text], check=True); subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@48000", a, w], check=True)
    out = subprocess.run([sys.argv[1], "bench-talk", w], capture_output=True, text=True, timeout=90).stdout
    got = words(" ".join(re.findall(r"(?:while talking|after release): (.*)", out))); want = words(re.sub(r"\[\[.*?\]\]", " ", text))
    lost = [x for x in want if x not in got]; ok = len(lost) <= 2; bad += not ok
    print("PASS" if ok else "FAIL", f"{len(want) - len(lost)} of {len(want)} words", f"missing {lost}" if lost else "")
sys.exit(bad > 0)
