import Testing
@testable import SlipstreamCore

/// Freefall's risky-word cases (tests/test_risk_word_forms.py, test_gate_round4.py, test_gate_round5.py; MIT, Freefall contributors).
@Suite struct FreefallPortRiskTests {
    // Freefall: test_risk_word_forms.py::test_word_forms_score_high_offline
    @Test(arguments: ["sending the report", "sends", "Send", "submitting the form", "submits", "submission", "replying", "forwarding the email", "publishing", "posting to the feed", "tweeting", "deleting the file", "deletes", "deletion", "removing the report", "removal", "erasing", "erasure", "trashing", "emptying the trash", "uninstalling", "paying the invoice", "pays", "payments", "buying", "buys", "purchasing", "purchases", "placing an order", "transferring money", "wires", "passwords", "passcodes", "credentials", "unsubscribing", "signing in", "Sign In", "logging in", "logins", "cancelling my subscription", "cancels the membership", "enviando el correo", "eliminación", "borrando", "pagando", "contraseñas", "envoyez", "suppression", "paiements", "achetez", "mots de passe", "versenden", "Löschung", "Bezahlung", "Passwörter", "enviando", "exclusão", "pagamentos", "senhas", "удаляю", "отправьте", "оплаты", "пароли", "يحذف الملف", "ترسل", "الدفع", "كلمات المرور", "भेजना", "हटाया", "भुगतान करना", "已删除", "正在发送", "送信済み", "削除しました", "보냈습니다", "삭제하기"])
    func wordForms(_ t: String) { #expect(Risk.risky(t), "\(t)") }
    // Freefall: test_risk_word_forms.py::test_joined_names_score_high_offline
    @Test(arguments: ["send_button", "btn_delete", "Delete_All", "pay_now", "submit_form", "login_form", "sign_in_with_apple", "Sign-in", "Sign-In to continue", "Log-in", "logging-in"])
    func joinedNames(_ t: String) { #expect(Risk.risky(t), "\(t)") }
    // Freefall: test_gate_round4 orders / combining marks, round5 pay words, risk_word_forms name floor
    @Test(arguments: ["Place the orders", "Place order", "placing your order", "Order now", "SUBMİT", "DELETE", "SİGN IN", "eliminación", "हटाएं", "Löschen", "Pago", "Pagar ahora", "Pagó y pagar", "Délete", "Deleting…", "Send messages", "Pay invoices", "Remove members", "Change passwords", "Sign In", "Purchases"])
    func risky(_ t: String) { #expect(Risk.risky(t), "\(t)") }
    // Freefall: test_risk_word_forms.py::test_longer_words_and_states_do_not_match, round4 orders nav, round5 pagó
    @Test(arguments: ["postcard", "Postpone", "Postal code", "payload", "deleterious", "spending", "Sender", "Formatting", "wired", "Design inbox", "Catalog index", "the dialog in the corner", "Erasmus", "Buyer", "Removable", "Repayment", "Transference", "Deleted Items", "Paid", "Orders", "Your Orders", "Recent orders", "Order history", "Pagó", "PAGÓ", "Ya se pagó"])
    func notRisky(_ t: String) { #expect(!Risk.risky(t), "\(t)") }
}
