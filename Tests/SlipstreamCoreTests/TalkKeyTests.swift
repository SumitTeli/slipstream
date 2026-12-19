import Foundation
import Testing
@testable import SlipstreamCore

// Test data and shapes from Freefall's SystemShortcutsTests and ShortcutRules (MIT License, Copyright (c) 2026 Freefall contributors). See THIRD_PARTY.md.
@Suite struct TalkKeyTests {
    let controlSpace = Chord(keyCode: 49, modifiers: [.control])
    let layouts: [[String: Any]] = [
        ["InputSourceKind": "Keyboard Layout", "KeyboardLayout Name": "U.S."],
        ["InputSourceKind": "Keyboard Layout", "KeyboardLayout Name": "Arabic"],
        ["InputSourceKind": "Non Keyboard Input Method", "Bundle ID": "com.apple.CharacterPaletteIM"],
    ]
    func hotKey(enabled: Bool, key: Int, flags: Int) -> [String: Any] { ["enabled": enabled, "value": ["parameters": [32, key, flags], "type": "standard"]] }

    @Test func theDefaultIsWhatTheAppAlwaysDid() {
        #expect(TalkKey.standard == .anyRight && TalkKey(stored: nil) == .anyRight)
        #expect(TalkKey.anyRight.hint == "Hold right Alt to talk, or double-tap it")
        #expect(TalkKey.anyRight.keyCodes == [61, 54, 62])  // right Option, right Command, right Control
        #expect(BackupKey.parse(nil) == Chord(keyCode: 49, modifiers: [.control, .option]) && Chord.defaultBackup.carbonModifiers == 0x1800)
        #expect(TalkKey.anyRight.canDoubleTap)
    }
    @Test func eachChoiceNamesItsKeyAndMatchesOnlyIt() {
        #expect(TalkKey.rightCommand.hint == "Hold right Command to talk, or double-tap it" && TalkKey.rightCommand.keyCodes == [54])
        #expect(TalkKey.rightControl.hint.contains("right Control") && TalkKey.rightOption.hint.contains("right Option"))
        #expect(TalkKey.fn.hint == "Hold Fn to talk, or double-tap it" && TalkKey.fn.flagBit(for: 63) == 0x0080_0000)
        #expect(TalkKey.rightCommand.flagBit(for: 61) == nil && TalkKey.rightOption.flagBit(for: 61) == 0x0008_0000)
        #expect(TalkKey.anyRight.flagBit(for: 54) == 0x0010_0000 && TalkKey.anyRight.flagBit(for: 58) == nil)  // left Option is not a talk key
        let combo = TalkKey.chord(Chord(keyCode: 40, modifiers: [.option, .cmd]))
        #expect(combo.hint == "Hold \u{2325}\u{2318}K to talk" && combo.keyCodes.isEmpty && !combo.canDoubleTap)
    }
    @Test func savedChoicesComeBackAndGarbageMeansTheDefault() {
        for k in TalkKey.all + [.chord(Chord(keyCode: 40, modifiers: [.option, .cmd]))] { #expect(TalkKey(stored: k.stored) == k) }
        #expect(TalkKey(stored: "banana") == .anyRight && TalkKey(stored: "chord:") == .anyRight && TalkKey(stored: "chord:x:control") == .anyRight)
        // A saved combination that is no longer allowed (Cmd-Q) never takes the key over.
        #expect(TalkKey(stored: "chord:12:cmd") == .anyRight)
        #expect(BackupKey.parse("none") == nil && BackupKey.parse("zzz") == .defaultBackup && BackupKey.stored(nil) == "none")
        #expect(BackupKey.parse(BackupKey.stored(Chord(keyCode: 40, modifiers: [.cmd, .shift]))) == Chord(keyCode: 40, modifiers: [.cmd, .shift]))
    }
    @Test func reservedCombinationsAreRefusedWithTheReason() {
        let q = ShortcutRules.conflict(Chord(keyCode: 12, modifiers: [.cmd]))!
        #expect(q.blocking && q.message == "\u{2318}Q is used by macOS for Quit.")
        #expect(ShortcutRules.conflict(Chord(keyCode: 49, modifiers: [.cmd]))?.message.contains("Spotlight") == true)
        #expect(ShortcutRules.conflict(Chord(keyCode: 53, modifiers: []))?.blocking == true)  // Esc
        #expect(ShortcutRules.conflict(Chord(keyCode: 40, modifiers: []))?.message.contains("normal typing") == true)
        #expect(ShortcutRules.conflict(Chord(keyCode: 40, modifiers: [.shift]))?.blocking == true)
        #expect(ShortcutRules.conflict(Chord(keyCode: 122, modifiers: [])) == nil)  // F1 alone is fine
        #expect(ShortcutRules.conflict(Chord(keyCode: 40, modifiers: [.option, .cmd])) == nil)
    }
    @Test func twoShortcutsNeedDifferentKeys() {
        let c = Chord(keyCode: 40, modifiers: [.option, .cmd])
        #expect(ShortcutRules.conflict(c, others: [c])?.blocking == true)
        #expect(TalkKey.chord(c).conflict(backup: c)?.blocking == true && TalkKey.chord(c).conflict(backup: .defaultBackup) == nil)
    }
    @Test func theBackupKeyIsOnlyWarnedAboutWhereMacOSHoldsIt() {
        #expect(ShortcutRules.conflict(.defaultBackup, inputSourceHeld: false) == nil)
        let w = ShortcutRules.conflict(.defaultBackup, inputSourceHeld: true)!
        #expect(!w.blocking && w.message.contains("keyboard input source"))
        #expect(TalkKey.fn.conflict(backup: nil)?.blocking == false && TalkKey.anyRight.conflict(backup: nil) == nil)
    }
    @Test func displaysTheWayMacOSWritesShortcuts() {
        #expect(Chord(keyCode: 49, modifiers: [.cmd, .control]).display == "\u{2303}\u{2318}Space")
        #expect(Chord.defaultBackup.display == "\u{2303}\u{2325}Space" && Chord.defaultBackup.words == "Control, Option and Space")
        #expect(Chord(keyCode: 40, modifiers: [.shift]).words == "Shift and K" && Chord(keyCode: 999, modifiers: []).display == "Key 999")
    }
    // The macOS input-source shortcuts, as Freefall reads them.
    @Test func readsTheInputSourceShortcutsMacOSHolds() {
        let table: [String: Any] = ["60": hotKey(enabled: true, key: 49, flags: 262_144), "61": hotKey(enabled: true, key: 49, flags: 786_432)]
        #expect(SystemShortcuts.inputSourceShortcuts(symbolicHotKeys: table) == [controlSpace, .defaultBackup])
        #expect(SystemShortcuts.inputSourceShortcuts(symbolicHotKeys: nil).contains(controlSpace))
        let off: [String: Any] = ["60": hotKey(enabled: false, key: 49, flags: 262_144)]
        #expect(!SystemShortcuts.holds(controlSpace, symbolicHotKeys: off, keyboardSources: 3))
        let moved: [String: Any] = ["60": hotKey(enabled: true, key: 49, flags: 1_048_576)]
        #expect(!SystemShortcuts.holds(controlSpace, symbolicHotKeys: moved, keyboardSources: 3))
        #expect(SystemShortcuts.keyboardSources(layouts) == 2 && SystemShortcuts.keyboardSources(nil) == 0)
        #expect(!SystemShortcuts.holds(controlSpace, symbolicHotKeys: nil, keyboardSources: 1))
        #expect(SystemShortcuts.holds(.defaultBackup, symbolicHotKeys: nil, keyboardSources: 2))
    }
}
