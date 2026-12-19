import AppKit
import AVFoundation
import os
import SlipstreamCore
import Speech

struct Terminal: AgentUI {
    func status(_ s: String) async { print("- \(s)"); fflush(stdout) }
    func acting(_ on: Bool) async {}
    func behind(_ on: Bool) async {}
    func point(_ p: CGPoint, press: Bool) async {}
    func draw(_ marks: [Mark], _ card: String?, waiting: Bool) async {
        for (i, m) in marks.enumerated() { print("  [\(i + 1)] \(m.label)") }
        if let card { print("  \(card)") }
        if waiting { print("  waiting for you"); fflush(stdout) }
    }
    func recolor(_ hex: String) async {}
    func wipe() async {}
    func write(_ name: String, _ text: String?, at: CGPoint?) async { print("  screen[\(name)] \(text ?? "erased")"); fflush(stdout) }
    func place(_ name: String, _ spot: String) async -> Bool { print("  screen[\(name)] moved to \(spot)"); fflush(stdout); return true }
    func resize(_ size: String) async {}
    func move(_ name: String, to: CGPoint) async {}
    func picture(_ name: String, svg: String, at: CGPoint?, width: CGFloat) async -> Bool { print("  draws picture \(name)"); return true }
    func sketch(_ s: Sketch) async { print("  draws \(s.kind.rawValue) \(s.id)"); fflush(stdout) }
    func watching(_ what: String?) async { print("  \(what ?? "stopped watching")"); fflush(stdout) }
    func say(_ s: String) async { print("  says: \(s)"); fflush(stdout) }
    func ask(_ request: String) async { print("  hands over: \(request)"); fflush(stdout) }
    func confirm(_ what: String) async -> Bool {
        guard isatty(0) == 1 else { return false }
        // Keys waiting from before the question (typed ahead, or typed by the agent into this very terminal) are not the answer.
        tcflush(0, TCIFLUSH)
        print("\(what)? [y/N] ", terminator: ""); fflush(stdout)
        return readLine()?.lowercased() == "y"
    }
}

func time(_ n: Int, _ f: () async throws -> Void) async rethrows -> [Double] {
    var out: [Double] = []
    for _ in 0..<n { let t = now(); try await f(); out.append((now() - t) * 1000) }
    return out
}

/// Local costs only. Needs no key and changes nothing on the Mac.
func bench(_ name: String?) async throws {
    var r: [String: [Double]] = [:]
    r["local_command_parse"] = await time(200) { _ = Quick.parse("open Safari and search for flights to Mumbai", frontApp: nil) }
    r["find_app"] = await time(50) { _ = Hands.find("safari") }
    let target = name.map { n in NSWorkspace.shared.runningApplications.first { $0.localizedName?.lowercased() == n.lowercased() } } ?? NSWorkspace.shared.frontmostApplication
    if AXIsProcessTrusted(), let app = target {
        if AX.wake(app) { try await Task.sleep(for: .milliseconds(800)) }
        let d = CGDisplayBounds(CGMainDisplayID())
        var count = 0
        r["read_elements"] = await time(30) { count = AX.snapshot(app, display: d).items.count }
        print("elements found in \(app.localizedName ?? "front app"): \(count)")
    } else { print("skipped element reading: no Accessibility permission") }
    if CGPreflightScreenCaptureAccess() {
        let s = Screen()
        r["capture_start"] = try await time(1) { try await s.start() }
        var bytes = 0
        r["frame_to_jpeg"] = try await time(50) { bytes = try s.jpeg().count }
        print("jpeg size: \(bytes / 1024) KB")
        await s.stop()
    } else { print("skipped screen capture: no Screen Recording permission") }
    print(Stats.table(r))
}

/// Plays a recording into the recogniser at real speed and times the result.
func benchSpeech(_ path: String) async throws {
    try await Listener.install()
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let t = try await Listener.transcriber()
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]),
          let conv = AVAudioConverter(from: file.processingFormat, to: format) else { throw ActionError("No usable audio format") }
    conv.primeMethod = .none
    let a = SpeechAnalyzer(modules: [t])
    let (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
    let start = now(), first = OSAllocatedUnfairLock<Double?>(initialState: nil)
    let reader = Listener.collect(t) { s in first.withLock { if $0 == nil, !s.isEmpty { $0 = now() } } }
    try await a.start(inputSequence: seq)
    let n = AVAudioFrameCount(file.processingFormat.sampleRate * 0.04)
    while file.framePosition < file.length {
        guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: n) else { break }
        try file.read(into: b, frameCount: n)
        if let o = Listener.convert(b, conv, format) { cont.yield(AnalyzerInput(buffer: o)) }
        try await Task.sleep(for: .milliseconds(40))
    }
    cont.finish()
    let end = now()
    try await a.finalizeAndFinishThroughEndOfInput()
    let text = try await reader.value
    print("heard: \(text)")
    print(String(format: "first partial: %.0f ms after audio starts", ((first.withLock { $0 } ?? 0) - start) * 1000))
    print(String(format: "final text: %.0f ms after audio ends (audio %.1f s)", (now() - end) * 1000, end - start))
}

/// Sends one text-only request with the real tools: proves the key and format work without sharing the screen.
func check() async throws {
    guard let key = Settings.apiKey() else { throw ActionError("No \(Settings.provider.name) API key found") }
    let claude = Claude()
    for i in 1...2 {
        let m = MessageAssembler(), t = now()
        var first: Double?
        for try await d in try await claude.stream([["role": "user", "content": "Reply with just: ready"]], key: key) {
            for case .failed(let s) in m.feed(d) { throw ActionError(s) }
            if first == nil, !m.content.isEmpty { first = now() }
        }
        let text = m.content.compactMap { $0["text"] as? String }.joined()
        print(String(format: "%d: %@ \"%@\" first block %.0f ms, total %.0f ms", i, Settings.smartModel, text, ((first ?? t) - t) * 1000, (now() - t) * 1000))
        print("   tokens: new \(m.usage["input_tokens"] ?? 0), cache write \(m.usage["cache_creation_input_tokens"] ?? 0), cache read \(m.usage["cache_read_input_tokens"] ?? 0)")
    }
}

/// Proves the chosen provider through the adapter with the real tools: a text reply, a tool call, a picture sent
/// directly, and a picture that comes back inside a tool result. Four small requests, nothing is acted on.
func providerCheck() async throws {
    guard let key = Settings.apiKey() else { throw ActionError(Settings.needKeyMessage) }
    let claude = Claude()
    // A red square, drawn here so no file is needed.
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    guard let bitmap, let ctx = NSGraphicsContext(bitmapImageRep: bitmap) else { throw ActionError("Could not draw the test picture") }
    NSGraphicsContext.current = ctx
    NSColor.red.setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: 64, height: 64)).fill()
    ctx.flushGraphics()
    guard let picture = bitmap.representation(using: .jpeg, properties: [:]) else { throw ActionError("Could not draw the test picture") }
    func ask(_ label: String, _ messages: [[String: Any]]) async throws -> (text: String, tools: [ToolCall], stop: String) {
        let m = MessageAssembler(), t = now()
        var tools: [ToolCall] = []
        for try await d in try await claude.stream(messages, key: key) {
            for e in m.feed(d) { if case .failed(let s) = e { throw ActionError("\(label): \(s)") }; if case .tool(let c) = e { tools.append(c) } }
        }
        guard m.finished else { throw ActionError("\(label): the answer was cut off") }
        let text = m.content.compactMap { $0["text"] as? String }.joined()
        print(String(format: "%@ (%@ %.0f ms): text \"%@\" tools %@ stop %@", label, Settings.smartModel, (now() - t) * 1000, text, tools.map(\.name).description, m.stopReason ?? "-"))
        return (text, tools, m.stopReason ?? "")
    }
    var bad: [String] = []
    let a = try await ask("text", [["role": "user", "content": "Reply with just: ready"]])
    if !a.text.lowercased().contains("ready") { bad.append("text") }
    let b = try await ask("tool call", [["role": "user", "content": "Open the Notes app. Use the open_app tool now."]])
    guard let call = b.tools.first(where: { $0.name == "open_app" }), b.stop == "tool_use" else { throw ActionError("tool call: no open_app call came back") }
    if (call.input?["name"] as? String)?.lowercased() != "notes" { bad.append("tool arguments \(call.input ?? [:])") }
    let c = try await ask("picture", [["role": "user", "content": [["type": "text", "text": "What color is this picture? Answer with one word, no tools."], Agent.image(picture)]]])
    if !c.text.lowercased().contains("red") { bad.append("picture") }
    let d = try await ask("tool result with picture", [
        ["role": "user", "content": "Zoom into the top left of the screen, then tell me the color you see, in one word."],
        ["role": "assistant", "content": [["type": "tool_use", "id": "toolu_check1", "name": "zoom", "input": ["x1": 0, "y1": 0, "x2": 64, "y2": 64]]]],
        ["role": "user", "content": [["type": "tool_result", "tool_use_id": "toolu_check1", "content": [Agent.image(picture)]]]],
    ])
    let said = d.text + " " + (d.tools.compactMap { $0.input?["reply"] as? String }.joined(separator: " "))
    if !said.lowercased().contains("red") { bad.append("tool result picture: \(said)") }
    print(bad.isEmpty ? "All four worked." : "Problems: \(bad)")
    if !bad.isEmpty { throw ActionError("provider check failed") }
}

/// Plays a recording at real speed and prints what would run, and when. Nothing is executed.
func benchTalk(_ path: String) async throws {
    try await Listener.install()
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path)), t = try await Listener.transcriber()
    let d = await Listener.secondEar(), both: [any SpeechModule] = d.map { [t, $0] } ?? [t]
    let other = OSAllocatedUnfairLock(initialState: ""), reader2 = d.map { Listener.collect($0) { s in other.withLock { $0 = s } } }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: both),
          let conv = AVAudioConverter(from: file.processingFormat, to: format) else { throw ActionError("No usable audio format") }
    conv.primeMethod = .none
    let a = SpeechAnalyzer(modules: both), (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
    let heard = OSAllocatedUnfairLock<(String, Double)>(initialState: ("", now()))
    let reader = Listener.collect(t) { s in heard.withLock { if $0.0 != s { $0 = (s, now()) } } }
    let began = now()
    if CommandLine.arguments.contains("-r") { await a.setVolatileRangeChangedHandler { r, _, _ in print(String(format: "      %.2f  range %.2f - %.2f", now() - began, r.start.seconds, r.end.seconds)) } }
    if let i = CommandLine.arguments.firstIndex(of: "-names"), i + 1 < CommandLine.arguments.count { let c = AnalysisContext(); c.contextualStrings[.general] = CommandLine.arguments[i + 1].split(separator: ";").map(String.init); try await a.setContext(c) }
    var ear = SecondEar()
    try await a.start(inputSequence: seq)
    let start = now(), n = AVAudioFrameCount(file.processingFormat.sampleRate * 0.04)
    var talk = Talk(), quiet = Quiet(now: start), words = "", settled = false
    var loudAt = now(), padded = true
    func at() -> String { String(format: "%5.2f s", now() - start) }
    while file.framePosition < file.length {
        guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: n) else { break }
        try file.read(into: b, frameCount: n)
        quiet.heard(Listener.loudness(b), at: now())
        if let o = Listener.convert(b, conv, format) { cont.yield(AnalyzerInput(buffer: o)) }
        try await Task.sleep(for: .milliseconds(40))
        let s = heard.withLock { $0.0 }
        if s != words { words = s; quiet.words(at: now()); if CommandLine.arguments.contains("-v") { print("\(at())     \(s.suffix(70))   [\(String(format: "%.2f", file.processingFormat.sampleRate > 0 ? Double(file.framePosition) / file.processingFormat.sampleRate : 0)) s of sound]") } }
        if !CommandLine.arguments.contains("-plain") {
            let l = Listener.loudness(b)
            if l > 0.12 { loudAt = now(); padded = false } else if now() - loudAt > 0.22, !padded {
                padded = true; quiet.caughtUp(at: now() + 0.33)
                if let z = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 0.96)) { z.frameLength = z.frameCapacity; for i in 0..<Int(z.frameLength) { z.int16ChannelData?[0][i] = 0; z.floatChannelData?[0][i] = 0 }; cont.yield(AnalyzerInput(buffer: z)) }
            }
        }
        let still = quiet.length(at: now())
        if still < 0.2 { settled = false } else if still > 0.4, !settled, CommandLine.arguments.contains("-settle") { settled = true; let upTo = CommandLine.arguments.contains("-timed") ? CMTime(seconds: Double(file.framePosition) / file.processingFormat.sampleRate - 0.1, preferredTimescale: 16000) : nil; Task { try? await a.finalize(through: upTo) } }
        if let p = talk.ready(s, quiet: quiet.length(at: now()), frontApp: nil, page: nil) { print("\(at())  while talking: \(p)"); if let x = SecondEar.useful(ear.take(other.withLock { $0 }, rest: talk.fresh(s)), besides: p) { print("             second ear: \(x)") } }
    }
    print("\(at())  key released")
    cont.finish()
    try await a.finalizeAndFinishThroughEndOfInput()
    _ = try? await reader2?.value
    for p in talk.finish(try await reader.value, frontApp: nil, page: nil) { print("\(at())  after release: \(p)") }
    if let x = SecondEar.useful(ear.take(other.withLock { $0 }, rest: ""), besides: "") { print("             second ear: \(x)") }
}

Quick.browserIDs = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!).compactMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() })
/// Moves a picture around a busy background and checks that the follower stays with it. Needs no screen.
func benchFollow(_ path: String) throws {
    guard let thing = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw ActionError("Cannot open the picture") }
    let w = 1280, h = 720, size = 150.0
    func frame(_ c: CGPoint) -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        let g = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        for i in 0..<40 { g.setFillColor(red: Double(i % 5) / 6, green: Double(i % 7) / 8, blue: 0.4, alpha: 1); g.fill(CGRect(x: (i % 8) * 160, y: i / 8 * 144, width: 160, height: 144)) }
        g.draw(thing, in: CGRect(x: c.x - size / 2, y: Double(h) - c.y - size / 2, width: size, height: size))
        CVPixelBufferUnlockBaseAddress(pb!, [])
        return pb!
    }
    func spot(_ i: Int) -> CGPoint { CGPoint(x: 640 + 380 * sin(Double(i) / 28), y: 360 + 150 * sin(Double(i) / 17)) }
    let s = spot(0), f = Follower(name: "a", thing: CGRect(x: s.x - 75, y: s.y - 75, width: 150, height: 150), label: CGPoint(x: s.x, y: s.y - 100), picture: CGSize(width: w, height: h))
    var off: [Double] = [], ms: [Double] = [], lost = 0
    for i in 1...240 {
        let pb = frame(spot(i)), t = now(), p = f.next(pb)
        ms.append((now() - t) * 1000)
        if let p { off.append(hypot(p.x - spot(i).x, p.y - (spot(i).y - 100))) } else { lost += 1 }
    }
    print(String(format: "label off by %.0f px (median), %.0f px (p95); lost %d of 240 frames; %.1f ms a frame", Stats.percentile(off, 50) ?? -1, Stats.percentile(off, 95) ?? -1, lost, Stats.percentile(ms, 50) ?? -1))
}

let args = Array(CommandLine.arguments.dropFirst())
func command(_ f: @escaping () async throws -> Void) -> Never {
    Task {
        do { try await f(); Metrics.flush(); exit(0) } catch { print("error: \(error)"); exit(1) }
    }
    RunLoop.main.run()
    exit(0)
}
switch args.first {
case "ink-gallery": MainActor.assumeIsolated { _ = NSApplication.shared; inkGallery(args.count > 1 ? args[1] : nil) }
case "gallery": MainActor.assumeIsolated { _ = NSApplication.shared; gallery() }
case "shots" where args.count == 2: MainActor.assumeIsolated { shots(args[1]) }
case "mic":
    if args.count > 1 {
        guard let m = Mic.all().first(where: { $0.name.lowercased().contains(args[1].lowercased()) }) else { print("No microphone named \(args[1])"); exit(1) }
        Settings.store.set(m.id, forKey: "mic")
    }
    let used = Mic.pick()
    for m in Mic.all() { print(m == used ? "*" : " ", m.name) }
case "save-key":
    // Reads the key from the environment so it never appears in a command line.
    guard let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty else { print("Set ANTHROPIC_API_KEY first"); exit(1) }
    print(Settings.saveKey(k) ? "Saved in your Keychain." : "Could not save the key.")
case "check": command { try await check() }
case "version": print(Updater.mine); exit(0)
case "update": command { try await Updater.run(args.count > 1 ? URL(fileURLWithPath: args[1]) : Bundle.main.bundleURL) }
case "update-key" where args.count == 2: command { print(try Updater.newKey(args[1])) }
case "update-sign" where args.count == 3: command { try Updater.sign(args[2], with: args[1]) }
case "provider-check": command { try await providerCheck() }
case "stats": print(Stats.table(Metrics.load()))
case "bench": command { try await bench(args.count > 1 ? args[1] : nil) }
case "bench-speech" where args.count == 2: command { try await benchSpeech(args[1]) }
case "bench-follow" where args.count == 2: do { try benchFollow(args[1]) } catch { print(error) }
case "bench-talk" where args.count >= 2: command { try await benchTalk(args[1]) }
case "replay":
    // The watch's kept moments, judged again with the current prompts: replay [folder]
    command { try await Replay.run(args.count > 1 ? args[1] : nil) }
case "page":
    // What read_page would give for an app already running: page <pid> [words to find]
    guard args.count > 1, let pid = pid_t(args[1]), let app = NSRunningApplication(processIdentifier: pid) else { print("page <pid> [find]"); exit(1) }
    let began = now(), lines = AX.text(app)
    FileHandle.standardError.write(Data("\(lines.count) lines in \(Int((now() - began) * 1000)) ms\n".utf8))
    print(Page.excerpt(lines, find: args.count > 2 ? args.dropFirst(2).joined(separator: " ") : nil)); exit(0)
case "prompts":
    // What the screen step is told, for trying it on pages in a separate browser.
    print(String(decoding: try! JSONSerialization.data(withJSONObject: ["system": Claude.system, "tools": Claude.tools(), "planner": Planner.system] as [String: Any], options: [.sortedKeys]), as: UTF8.self)); exit(0)
case "run" where args.count >= 2:
    let dry = args.contains("--dry-run"), text = args.dropFirst().filter { !["--dry-run", "--warm", "--spoken"].contains($0) }.joined(separator: " ")
    let layout = MainActor.assumeIsolated { Hands.currentLayout() }
    // --warm does what holding the talk key does, so timings match the app rather than a cold start.
    let warm = args.contains("--warm")
    command {
        let agent = Agent(ui: Terminal(), layout: layout, dryRun: dry)
        if warm { await agent.prepare(); try await Task.sleep(for: .seconds(1.2)) }
        // --spoken starts thinking early, as happens during the last words of a spoken request.
        if args.contains("--spoken") { await agent.speculate(text); try await Task.sleep(for: .milliseconds(300)) }
        print("READY"); fflush(stdout)
        print(try await agent.run(text, from: now()))
        // A standing instruction keeps the command alive, for two minutes at most unless a test asks for more (up to ten).
        let end = now() + (ProcessInfo.processInfo.environment["SLIPSTREAM_WATCH_SECONDS"].flatMap(Double.init).map { min(max($0, 10), 600) } ?? 120)
        while await agent.isWatching, now() < end { try await Task.sleep(for: .milliseconds(100)) }
    }
case let a? where !a.hasPrefix("-"):
    print("usage: Slipstream [run [--dry-run] \"request\" | check | stats | bench [app] | bench-speech file]")
    exit(2)
default:
    MainActor.assumeIsolated {
        let d = AppDelegate()
        NSApplication.shared.delegate = d
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { NSApplication.shared.run() }
    }
}
