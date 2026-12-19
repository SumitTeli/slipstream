import Testing
@testable import SlipstreamCore

/// Cases from Freefall's tests/test_instant_shortcuts.py (MIT), Mac keys only.
@Suite struct FreefallPortShortcutTests {
    static func key(_ text: String) -> String? {
        if let k = Instant.browserPhrase(Instant.said(text)) { return k }
        if case .key(let k, _)? = Instant.parse(text) { return k }
        return nil
    }
    // test_shortcut_phrases_map_to_one_chord_per_platform
    @Test(arguments: [
        ("Open the find bar.", "cmd+f"), ("find", "cmd+f"), ("Find on this page", "cmd+f"), ("search this page", "cmd+f"), ("show find", "cmd+f"),
        ("Abre la barra de búsqueda", "cmd+f"), ("abre la barra de busqueda", "cmd+f"), ("buscar en esta página", "cmd+f"),
        ("Go back", "cmd+["), ("back", "cmd+["), ("Atrás", "cmd+["), ("atras", "cmd+["), ("volver atrás", "cmd+["),
        ("go forward", "cmd+]"), ("adelante", "cmd+]"),
        ("Reload the page", "cmd+r"), ("refresh", "cmd+r"), ("Recarga la página", "cmd+r"), ("actualizar", "cmd+r"),
        ("New tab", "cmd+t"), ("open a new tab", "cmd+t"), ("Nueva pestaña", "cmd+t"), ("abre una nueva pestana", "cmd+t"),
        ("undo", "cmd+z"), ("Undo that, please", "cmd+z"), ("Deshacer", "cmd+z"),
    ])
    func phrasesMapToOneChord(_ text: String, _ k: String) {
        #expect(Self.key(text) == k, "\(text)")
    }
    // Imperative "deshaz" is not in the list: the model decides.
    @Test func deshazGoesToTheModel() { #expect(Self.key("¡Deshaz eso!") == nil) }

    // test_ambiguous_quoted_or_longer_requests_go_to_the_model
    @Test(arguments: [
        "find Jev on this page", "find the cheapest flight to Lisbon", "go back to the inbox", "go back and close it",
        "undo the last three edits", "forward", "forward this to Anna", "reload the app", "new tab with gmail",
        "\"undo\"", "search 'this page'", "\u{201C}go back\u{201D}", "¿Puedes volver atrás?", "busca Jev en esta página",
    ])
    func ambiguousGoesToTheModel(_ text: String) {
        #expect(Self.key(text) == nil || Instant.parse(text) == nil && Instant.browserPhrase(Instant.said(text)) == nil, "\(text)")
        #expect(Instant.parse(text) == nil, "\(text)")
    }

    // test_decomposed_accent_forms_match_too
    @Test(arguments: [("Atrás", "cmd+["), ("Nueva pestaña", "cmd+t"), ("buscar en esta página", "cmd+f"), ("Recarga la página", "cmd+r")])
    func decomposedAccentsMatch(_ text: String, _ k: String) {
        let nfd = text.decomposedStringWithCanonicalMapping
        #expect(Array(nfd.unicodeScalars) != Array(text.unicodeScalars))
        #expect(Self.key(nfd) == k, "\(text)")
    }

    // test_every_shortcut_line_gets_the_gate_verdict_a_model_line_gets
    @Test(arguments: ["find", "go back", "go forward", "reload", "new tab", "undo"])
    func shortcutsPassTheGate(_ text: String) {
        let k = Self.key(text)
        #expect(k != nil)
        #expect(Gate.check(.key(k ?? "", times: 1), GateContext(bundleID: "com.google.chrome")) == .allow)
    }
}

/// test_typed_text_is_not_normalised: only the copy matched against phrases is normalised.
@Suite struct FreefallPortTypedTextTests {
    @Test(arguments: ["\u{2126}", "R = 4.7 k\u{2126}", "atra\u{301}s", "Hello World"])
    func typedTextStaysAsSent(_ body: String) {
        for text in ["type \(body)", "type \"\(body)\""] {
            guard case .actions(let a)? = Quick.parse(text, frontApp: "com.apple.textedit"), case .type(let t)? = a.first else { Issue.record("\(text) did not match"); continue }
            #expect(Array(t.unicodeScalars) == Array(body.unicodeScalars), "\(text) → \(t)")
        }
    }
}

/// Phrases heard in a live test that went to the model.
@Suite struct HeardShortcutTests {
    @Test(arguments: [("Reload the tab", "cmd+r"), ("refresh this tab", "cmd+r"), ("Create a new tab", "cmd+t"), ("make a new tab", "cmd+t")])
    func browserPhrases(_ text: String, _ k: String) { #expect(Instant.browserPhrase(Instant.said(text)) == k, "\(text)") }
    @Test func aLittleMore() {
        Instant.lastScroll = nil
        guard case .scroll(.down, let n, _, _)? = Instant.parse("Scroll down a little more") else { Issue.record("no scroll"); return }
        #expect(n == 2)
        #expect(Instant.parse("scroll down a bit more") != nil)
    }
}
