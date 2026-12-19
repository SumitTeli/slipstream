import Testing
@testable import SlipstreamCore

/// Cases from Freefall's tests/test_gate_bypasses.py (MIT).
@Suite struct FreefallPortBypassTests {
    static func press(_ label: String, dialog: String? = nil) -> Verdict {
        Gate.check(.pressElement(1), GateContext(label: label, bundleID: "com.apple.safari", dialog: dialog))
    }
    // test_risky_names_in_other_languages_ask
    @Test(arguments: [
        "حذف", "إرسال", "دفع", "شراء", "تسجيل الدخول",
        "हटाएं", "भेजें", "भुगतान करें", "सबमिट करें",
        "删除", "发送", "提交", "登录",
        "削除", "送信", "ログイン",
        "삭제", "보내기", "제출", "로그인",
        "Удалить", "Отправить", "Войти",
        "Supprimer", "Envoyer", "Se connecter",
        "Eliminar", "Enviar", "Iniciar sesión",
        "Löschen", "Senden", "Anmelden",
    ])
    func otherLanguagesAsk(_ name: String) {
        #expect(Self.press(name) != .allow, "\(name)")
    }
    // test_unsubscribe_and_sign_in_ask / test_cancel_alone_is_not_risky
    @Test(arguments: ["Unsubscribe", "Sign in", "Sign In with Google", "Log in", "Login", "Cancel subscription"])
    func moreWordsAsk(_ name: String) { #expect(Self.press(name) != .allow, "\(name)") }
    @Test func cancelAloneRuns() { #expect(Self.press("Cancel") == .allow) }

    // test_ok_in_a_delete_dialog_asks / test_cancel_in_a_delete_dialog_runs
    @Test func dialogButtons() {
        let d = "Delete 3 photos? This cannot be undone."
        #expect(Self.press("OK", dialog: d) != .allow)
        #expect(Self.press("Cancel", dialog: d) == .allow)
    }
    // test_send_shortcuts_ask (Mac)
    @Test(arguments: ["cmd+return", "cmd+enter", "cmd+shift+d"])
    func sendShortcutsAsk(_ k: String) {
        #expect(Gate.check(.key(k, times: 1), GateContext(bundleID: "com.apple.mail")) != .allow, "\(k)")
    }
    // test_space_on_the_focused_delete_button_asks / test_return_on_the_focused_send_button_asks
    @Test func spaceAndReturnOnAFocusedButton() {
        let c = GateContext(label: "Delete", bundleID: "com.apple.finder")
        #expect(Gate.check(.key("space", times: 1), c) != .allow)
        #expect(Gate.check(.key("return", times: 1), GateContext(label: "Send", bundleID: "com.apple.finder")) != .allow)
        #expect(Gate.check(.type(" "), c) != .allow)
    }
}
