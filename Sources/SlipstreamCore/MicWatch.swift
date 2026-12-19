import Foundation

// The idea and the test shapes come from Freefall (MIT License, Copyright (c) 2026 Freefall contributors):
// MicrophoneAudioWatch in app/Sources/FreefallClient/Audio.swift. See THIRD_PARTY.md.

/// Notices a microphone that gives no sound at all: muted in hardware, the wrong device, or a driver that stopped.
/// Quiet sound still counts, since it still arrives. One warning per stall, and one all-clear when sound comes back.
public struct MicWatch: Sendable {
    public let timeout: Double
    private var startedAt: Double?, lastSound: Double?, warned = false
    public init(timeout: Double = 2.5) { self.timeout = timeout }
    public var isActive: Bool { startedAt != nil }
    public mutating func start(now: Double) { startedAt = now; lastSound = nil; warned = false }
    public mutating func stop() { startedAt = nil; lastSound = nil; warned = false }
    /// Sound arrived. True when it ends a stall that was warned about.
    @discardableResult public mutating func sound(now: Double) -> Bool {
        guard startedAt != nil else { return false }
        lastSound = now
        defer { warned = false }
        return warned
    }
    /// True once per stall, when no sound has come for `timeout` seconds.
    public mutating func check(now: Double) -> Bool {
        guard let s = startedAt, !warned, now - (lastSound ?? s) >= timeout else { return false }
        warned = true
        return true
    }
}
