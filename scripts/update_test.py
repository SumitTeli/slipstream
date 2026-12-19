#!/usr/bin/env python3
"""The whole update on two small copies of the real app in a temporary folder, against a stand-in for GitHub on this Mac: look, check, download, swap. Cases from Freefall's tests/test_update.py (MIT License)."""
import hashlib, http.server, json, os, plistlib, shutil, subprocess, sys, tempfile, threading
exe, tmp = os.path.abspath(sys.argv[1]), tempfile.mkdtemp()
files, seen, moved = {}, [], {}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        seen.append((self.path, dict(self.headers)))
        if self.path in moved: self.send_response(302); self.send_header("location", moved[self.path]); self.send_header("set-cookie", "a=b"); self.end_headers(); return
        d = files.get(self.path.split("?")[0])
        self.send_response(200 if d is not None else 404); self.send_header("content-length", str(len(d or b""))); self.send_header("set-cookie", "track=1"); self.end_headers(); self.wfile.write(d or b"")
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start()
other = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H); threading.Thread(target=other.serve_forever, daemon=True).start()
def sh(*a, **k): return subprocess.run(a, capture_output=True, text=True, timeout=90, **k)
def app(at, v):
    os.makedirs(at + "/Contents/MacOS"); shutil.copy("/bin/echo", at + "/Contents/MacOS/Slipstream")
    plistlib.dump({"CFBundleIdentifier": "dev.slipstream.app", "CFBundleShortVersionString": v, "CFBundleExecutable": "Slipstream", "CFBundlePackageType": "APPL"}, open(at + "/Contents/Info.plist", "wb"))
    assert sh("codesign", "--force", "--sign", "-", at).returncode == 0
def version(): return plistlib.load(open(mine + "/Contents/Info.plist", "rb"))["CFBundleShortVersionString"]
mine = tmp + "/Applications/Slipstream.app"; app(mine, "0.2.0"); app(tmp + "/new/Slipstream.app", "0.3.0")
assert sh("ditto", "-c", "-k", "--keepParent", tmp + "/new/Slipstream.app", tmp + "/new.zip").returncode == 0
key, pub = tmp + "/key", sh(exe, "update-key", tmp + "/key").stdout.strip()
bad_pub = sh(exe, "update-key", tmp + "/key2").stdout.strip()
zipped, base = open(tmp + "/new.zip", "rb").read(), "/o/app/releases/download/v0.3.0/"
def publish(zip=zipped, promised=zipped, signer=key, version="0.3.0", tag="v0.3.0", **more):
    files.clear(); moved.clear(); seen.clear()
    m = {"schema": 1, "version": version, "tag": "v" + version, "published": "x", "assets": {"macos-arm64": {"name": "a.zip", "sha256": hashlib.sha256(promised).hexdigest(), "size": len(promised), "team_id": None}}, **more}
    json.dump(m, open(tmp + "/m", "w")); assert sh(exe, "update-sign", signer, tmp + "/m").returncode == 0
    files["/api/repos/o/app/releases"] = json.dumps([{"tag_name": tag, "draft": False, "prerelease": False, "assets": [{"name": "slipstream-update.json"}, {"name": "slipstream-update.json.sig"}]}]).encode()
    files[base + "slipstream-update.json"] = open(tmp + "/m", "rb").read(); files[base + "slipstream-update.json.sig"] = open(tmp + "/m.sig", "rb").read(); files[base + "a.zip"] = zip
def update(k=None, feed=None):
    e = dict(os.environ, SLIPSTREAM_UPDATE_TEST_FEED=feed or f"http://127.0.0.1:{srv.server_port}", SLIPSTREAM_UPDATE_TEST_KEY=pub if k is None else k, SLIPSTREAM_UPDATE_TEST_HOME=tmp + "/home")
    r = sh(exe, "update", mine, env=e); return r.stdout + r.stderr
checks = {}
def refuse(name, words, k=None):
    o = update(k); clean = os.listdir(tmp + "/Applications") == ["Slipstream.app"] and not os.path.exists(tmp + "/home/Updates/update.zip")
    checks[name] = words in o and version() == "0.2.0" and clean
    if not checks[name]: print(name, "->", o)
try:
    checks["a key is never overwritten and only the owner reads it"] = "already there" in "".join([(r := sh(exe, "update-key", key)).stdout, r.stderr]) and os.stat(key).st_mode & 0o777 == 0o600
    publish(signer=tmp + "/key2"); refuse("signed by someone else", "not signed by")
    checks["nothing is downloaded before the signature holds"] = not any("a.zip" in p for p, _ in seen)
    publish(); files[base + "slipstream-update.json"] += b" "; refuse("changed description", "not signed by")
    publish(zip=zipped[:-1] + b"x"); refuse("changed download", "not the file that was signed")
    publish(zip=zipped[:-9]); refuse("cut short", "cut short")
    publish(zip=zipped + b"x" * 99); refuse("larger than promised", "larger than promised")
    publish(version="0.2.0"); refuse("an old signed description under a new name", "does not match")
    publish(extra=1); refuse("unknown field", "not valid")
    publish(zip=b"not a zip", promised=b"not a zip"); refuse("not a zip", "could not be opened")
    publish(); moved[base + "a.zip"] = f"http://127.0.0.1:{other.server_port}/x"; refuse("sent to another site", "another site")
    checks["the other site is never asked"] = not any(p == "/x" for p, _ in seen)
    publish(); refuse("a build without a key", "no update key", k="none"); checks["and then nothing is asked"] = not seen
    publish(tag="v0.2.0"); o = update(); checks["same version is up to date"] = "Up to date (0.2.0)" in o
    files.clear(); refuse("no release yet", "No release was found")
    publish(); moved[base + "a.zip"] = "/moved"; files["/moved"] = zipped; o = update()
    checks["the real thing installs, also through GitHub's own redirect"] = "Installed 0.3.0" in o and version() == "0.3.0" and sh("codesign", "--verify", "--strict", mine).returncode == 0 and os.listdir(tmp + "/Applications") == ["Slipstream.app"]
    checks["the old version is kept"] = plistlib.load(open(tmp + "/home/Slipstream-previous.app/Contents/Info.plist", "rb"))["CFBundleShortVersionString"] == "0.2.0"
    heads = [{k.lower(): v for k, v in h.items()} for _, h in seen]
    checks["requests say nothing about the user"] = all(set(h) <= {"host", "accept", "user-agent", "accept-language", "accept-encoding", "connection"} and h["user-agent"] == "Slipstream" and h["accept-language"] == "en" for h in heads)
    if not checks["the real thing installs, also through GitHub's own redirect"]: print(o)
    if not checks["requests say nothing about the user"]: print(heads)
finally: shutil.rmtree(tmp)
for k, v in checks.items(): print("PASS" if v else "FAIL", k)
sys.exit(0 if all(checks.values()) else 1)
