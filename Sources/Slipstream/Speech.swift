import AVFoundation
import os
import Speech
import SlipstreamCore

/// On-device speech to text that runs while the user is still talking.
final class Listener: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "slipstream.mic", qos: .userInteractive)
    private var format: AVAudioFormat?
    private var onLevel: (@Sendable (Double) -> Void)?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var reader: Task<String, Error>?
    /// A second recogniser on the same sound. It makes other mistakes, takes hints, and knows names from the screen.
    private var reader2: Task<String, Error>?
    private let second = OSAllocatedUnfairLock(initialState: "")
    var other: String { second.withLock { $0 } }
    private(set) var micName = ""
    private(set) var heardSound = false
    private(set) var buffers = 0
    private(set) var peak = 0.0
    private var sound = Quiet(now: now())
    private var filled = true
    /// When the last pause was filled up, so its words are due.
    let filledAt = OSAllocatedUnfairLock(initialState: 0.0)
    private let latest = OSAllocatedUnfairLock(initialState: "")

    static func transcriber() async throws -> SpeechTranscriber {
        var locale = await SpeechTranscriber.supportedLocale(equivalentTo: Settings.language.isEmpty ? .current : Locale(identifier: Settings.language))
        if locale == nil { locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) }
        guard SpeechTranscriber.isAvailable, let locale else { throw ActionError("On-device speech is not available on this Mac") }
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }
    /// Another accent than the first one's, where the language has several: two ears that err differently.
    static func secondEar() async -> DictationTranscriber? {
        let main = Settings.language.isEmpty ? Locale.current : Locale(identifier: Settings.language)
        let english = main.language.languageCode?.identifier == "en"
        guard let l = await DictationTranscriber.supportedLocale(equivalentTo: english ? Locale(identifier: "en_IN") : main) else { return nil }
        return DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
    }
    /// Downloads Apple's speech models once.
    static func install() async throws {
        let t = try await transcriber()
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await r.downloadAndInstall() }
        if let d = await secondEar(), let r = try await AssetInventory.assetInstallationRequest(supporting: [d]) { try await r.downloadAndInstall() }
        ready2.withLock { $0 = true }
    }
    private static let ready2 = OSAllocatedUnfairLock(initialState: false)
    static func collect(_ d: DictationTranscriber, _ onPartial: @escaping @Sendable (String) -> Void) -> Task<String, Error> {
        Task {
            var done = ""
            for try await r in d.results {
                let s = String(r.text.characters)
                if r.isFinal { done += s + " "; onPartial(done) } else { onPartial(done + s) }
            }
            return done.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    /// Names worth listening for, such as those on the screen right now.
    func expect(_ names: [String]) async {
        guard reader2 != nil, let analyzer else { return }
        let c = AnalysisContext()
        // Its own name is said often ("type hello from Slipstream") and is no dictionary word.
        c.contextualStrings[.general] = Array((["Slipstream"] + names).prefix(100))
        try? await analyzer.setContext(c)
    }
    static func collect(_ t: SpeechTranscriber, _ onPartial: @escaping @Sendable (String) -> Void) -> Task<String, Error> {
        Task {
            var done = ""
            for try await r in t.results {
                let s = String(r.text.characters)
                if r.isFinal { done += s; onPartial(done) } else { onPartial(done + s) }
            }
            return done.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func start(onLevel: @escaping @Sendable (Double) -> Void, onPartial: @escaping @Sendable (String) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw ActionError("Allow the microphone in System Settings > Privacy & Security") }
        let t = try await Self.transcriber()
        let d = Self.ready2.withLock { $0 } ? await Self.secondEar() : nil
        let modules: [any SpeechModule] = d.map { [t, $0] } ?? [t]
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules) else {
            throw ActionError("The speech model is still downloading. Try again in a minute.")
        }
        let a = SpeechAnalyzer(modules: modules)
        let (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
        if let d { reader2 = Self.collect(d) { [second] p in second.withLock { $0 = p } } }
        reader = Self.collect(t) { [latest] p in latest.withLock { $0 = p }; onPartial(p) }
        guard let mic = Mic.pick(), let device = AVCaptureDevice(uniqueID: mic.id) else { throw ActionError("No microphone found") }
        micName = mic.name
        let source = try AVCaptureDeviceInput(device: device), out = AVCaptureAudioDataOutput()
        // macOS converts to exactly what the recogniser wants, whatever the microphone delivers.
        out.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: format.commonFormat == .pcmFormatInt16 ? 16 : 32, AVLinearPCMIsFloatKey: format.commonFormat == .pcmFormatFloat32,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: !format.isInterleaved,
        ]
        guard session.canAddInput(source), session.canAddOutput(out) else { throw ActionError("\(mic.name) is busy or cannot be used") }
        session.addInput(source); session.addOutput(out)
        self.format = format; self.onLevel = onLevel
        out.setSampleBufferDelegate(self, queue: queue)
        input = cont; analyzer = a
        // Record first: sound waits in line while the recogniser gets ready, so no first word is lost.
        await withCheckedContinuation { c in queue.async { self.session.startRunning(); c.resume() } }
        try await a.start(inputSequence: seq)
        guard session.isRunning else { throw ActionError("\(mic.name) did not start") }
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
        let n = CMSampleBufferGetNumSamples(sb)
        guard let format, n > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return }
        buf.frameLength = AVAudioFrameCount(n)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(n), into: buf.mutableAudioBufferList) == noErr else { return }
        buffers += 1
        let l = Self.loudness(buf)
        if l > 0 { heardSound = true }
        peak = max(peak, l)
        onLevel?(l)
        input?.yield(AnalyzerInput(buffer: buf))
        // The recogniser works in pieces of about a second and says nothing until one is full. At a pause, silence fills the
        // piece at once, so the last words appear right away. (Asking it to finish instead makes it drop words it was still hearing.)
        let t = now()
        sound.heard(l, at: t)
        if sound.sound(at: t) < 0.1 { filled = false } else if !filled, heardSound, sound.sound(at: t) > 0.22 {
            filled = true
            if let z = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 0.96)) {
                z.frameLength = z.frameCapacity
                for b in UnsafeMutableAudioBufferListPointer(z.mutableAudioBufferList) { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } }
                input?.yield(AnalyzerInput(buffer: z))
                filledAt.withLock { $0 = t }
            }
        }
    }
    /// 0 for a quiet room, 1 for a raised voice.
    static func loudness(_ b: AVAudioPCMBuffer) -> Double {
        guard b.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(b.frameLength) {
            let v = b.floatChannelData?[0][i] ?? b.int16ChannelData.map { Float($0[0][i]) / 32768 } ?? 0
            sum += v * v
        }
        let db = 10 * log10(Double(sum) / Double(b.frameLength) + 1e-9)
        return min(1, max(0, (db + 50) / 35))
    }
    static func convert(_ buf: AVAudioPCMBuffer, _ conv: AVAudioConverter, _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let cap = AVAudioFrameCount(Double(buf.frameLength) * format.sampleRate / buf.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cap) else { return nil }
        var used = false
        conv.convert(to: out, error: nil) { _, s in
            if used { s.pointee = .noDataNow; return nil }
            used = true; s.pointee = .haveData
            return buf
        }
        return out.frameLength > 0 ? out : nil
    }
    func finish() async throws -> String {
        stopMic()
        guard let a = analyzer, let r = reader else { return "" }
        analyzer = nil; reader = nil
        // With no audio at all the recogniser never finishes, and it must never hold the app up.
        if buffers == 0 { r.cancel(); Task { await a.cancelAndFinishNow() }; return "" }
        let r2 = reader2
        reader2 = nil
        let done = Task { [second] () -> String in
            try await a.finalizeAndFinishThroughEndOfInput()
            if let x = try? await r2?.value { second.withLock { $0 = x } }
            return try await r.value
        }
        let text: String? = try await withCheckedThrowingContinuation { c in
            let once = OSAllocatedUnfairLock<CheckedContinuation<String?, Error>?>(initialState: c)
            let take = { @Sendable in once.withLock { let c = $0; $0 = nil; return c } }
            Task { do { let t = try await done.value; take()?.resume(returning: t) } catch { take()?.resume(throwing: error) } }
            Task { try? await Task.sleep(for: .seconds(2)); take()?.resume(returning: nil) }
        }
        if let text { return text }
        Metrics.event("speech timed out, using live text")
        done.cancel(); r.cancel(); r2?.cancel()
        Task { await a.cancelAndFinishNow() }
        return latest.withLock { $0 }.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func cancel() async {
        stopMic()
        reader?.cancel(); reader2?.cancel()
        await analyzer?.cancelAndFinishNow()
        analyzer = nil; reader = nil; reader2 = nil
    }
    private func stopMic() {
        // On the same queue as the audio, so the last words are in before the stream closes.
        queue.sync { if session.isRunning { session.stopRunning() } }
        input?.finish(); input = nil
    }
}
