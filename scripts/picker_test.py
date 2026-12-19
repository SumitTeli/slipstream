#!/usr/bin/env python3
"""Switches the site in a dropdown built the way web pages build them, in a hidden window, with the real planner. Needs ANTHROPIC_API_KEY, costs well under a cent. No mouse or keyboard."""
import os, pathlib, subprocess, sys, tempfile, time
tmp = pathlib.Path(tempfile.mkdtemp())
(tmp / "w.swift").write_text('''
import AppKit
// Chrome reports the choices of a home-made dropdown as plain text that can be pressed. So do these.
final class Choice: NSTextField {
  var act: () -> Void = {}
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
  override func accessibilityPerformPress() -> Bool { act(); return true }
}
final class D: NSObject, NSApplicationDelegate {
  let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 520, height: 360), styleMask: [.titled], backing: .buffered, defer: false)
  let s = NSStackView(), title = NSTextField(labelWithString: "Overview of first-shop.test"); var rows: [Choice] = []
  lazy var pick = NSButton(title: "first-shop.test", target: self, action: #selector(toggle))
  @objc func toggle() { rows.forEach { $0.isHidden.toggle() } }
  func applicationDidFinishLaunching(_ n: Notification) {
    s.orientation = .vertical
    for t in ["Overview", "Performance", "Settings"] { s.addArrangedSubview(NSButton(title: t, target: nil, action: nil)) }
    s.addArrangedSubview(pick)
    for n in ["first-shop.test", "blue-garden.test", "green-garden.test", "my-bakery.test"] {
      let c = Choice(labelWithString: n); c.isHidden = true; rows.append(c); s.addArrangedSubview(c)
      c.act = { [self] in toggle(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in pick.title = n; title.stringValue = "Overview of " + n; print("picked " + n); fflush(stdout) } }
    }
    s.addArrangedSubview(title); w.title = "Site console"; w.contentView = s; w.orderBack(nil); print("up"); fflush(stdout)
  }
}
let d = D(); NSApplication.shared.delegate = d; NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
''')
subprocess.run(["swiftc", "-o", tmp / "w", tmp / "w.swift"], check=True)
bad = 0
for said, want in [("switch the website to blue garden dot test", "blue-garden.test"), ("can you change the site to my bakery", "my-bakery.test"), ("go to the green garden site in this", "green-garden.test")]:
    w = subprocess.Popen([tmp / "w"], stdout=subprocess.PIPE, text=True); w.stdout.readline(); time.sleep(1); t = time.time()
    try: o = subprocess.run([sys.argv[1], "run", said], env=dict(os.environ, SLIPSTREAM_ONLY_PID=str(w.pid), SLIPSTREAM_HIDDEN_TEST="1"), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=25).stdout.strip()
    except subprocess.TimeoutExpired as e: o = "TIMED OUT " + (e.stdout or b"").decode()
    finally: took = time.time() - t; w.terminate(); picked = [l.split()[1] for l in w.stdout.read().splitlines() if l.startswith("picked")]
    ok = picked[-1:] == [want]; bad += not ok
    print("PASS" if ok else "FAIL", said, "->", picked, f"{took:.1f} s:", o.splitlines()[-1] if ok else o[-500:])
sys.exit(bad > 0)
