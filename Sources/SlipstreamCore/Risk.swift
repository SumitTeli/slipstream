import Foundation

// The word lists and the way they are read come from Freefall (src/freefall/decide/local.py and draw.py).
// MIT License, Copyright (c) 2026 Freefall contributors. See THIRD_PARTY.md.

/// Words on buttons that send, delete, pay or sign in, in the languages people use, also when dressed up.
public enum Risk {
    private static func make(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive, .useUnicodeWordBoundaries]) }
    private static let lists = [
        make(#"\b(send(?:s|ing)?|sent|submit(?:s|ting)?|submissions?|repl(?:y|ies|ying)|forward(?:s|ing)?|publish(?:es|ing)?|post(?:s|ing)?|tweet(?:s|ing)?|delet(?:e|es|ing|ions?)|remov(?:e|es|ing|al)|eras(?:e|es|ing|ure)|trash(?:es|ing)?|empty(?:ing)?\s+(?:the\s+)?trash|permanently|uninstall(?:s|ing)?|format\s+(?:the\s+)?(?:disk|drive|volume|card)|rm\s+-rf|drop\s+table|buy(?:s|ing)?|purchas(?:e|es|ing)|pay(?:s|ing)?|payments?|checkout|plac(?:e|es|ing)\s+(?:an?\s+|the\s+|your\s+)?orders?|order\s+now|transfer(?:s|ring)?|wires?|passwords?|passcodes?|passphrases?|credentials?|(?:api|secret|private)\s+keys?|unsubscrib(?:e|es|ing)|sign(?:s|ing)?[\s-]*in|log(?:s|ging)?[\s-]*in|logins?|resend(?:s|ing)?|cancel(?:s|ing|ling)?\s+(?:my\s+|the\s+|your\s+)?(?:subscriptions?|membership|plan|account|order))\b"#),
        make(#"\b(withdraw|approve|authori[sz]e|confirm|sign\s*out|log\s*out|reset|discard|don'?t save|share|merge|deploy|shut\s*down|restart|empty|subscribe)\b"#),
        make(#"\b(envía|enviar|envia|manda|mandar|borra|borrar|elimina|eliminar|compra|comprar|paga|pagar|publica|publicar|transfiere|transferir|suprimir|pago|contraseña|iniciar sesión|darse de baja|darme de baja|cancelar (?:la )?suscripción|realizar pedido|enviando|envío|envíos|eliminando|eliminación|borrando|pagando|pagos|comprando|contraseñas|suprime|suprimiendo|envoie|envoyer|supprime|supprimer|efface|effacer|achète|acheter|paie|paye|payer|publie|publier|transfère|transférer|virement|soumettre|retirer|paiement|mot de passe|se connecter|connexion|se désabonner|désabonner|se désinscrire|désinscrire|commander|valider la commande|envoyez|envoyant|envoi|supprimez|supprimant|suppression|payez|payant|paiements|achetez|achat|effacez|publiez|soumettez|mots de passe|connectez-vous|désabonnez-vous|sende|senden|schick|schicke|schicken|lösche|löschen|kaufe|kaufen|bezahle|bezahlen|zahle|zahlen|veröffentliche|veröffentlichen|überweise|überweisen|absenden|abschicken|einreichen|entfernen|zahlung|passwort|kennwort|anmelden|einloggen|abbestellen|bestellen|zahlungspflichtig bestellen|sendet|versenden|versende|verschicken|löscht|löschung|kauft|kauf|bezahlung|zahlungen|passwörter|kennwörter|entferne|anmeldung|envie|apague|apagar|exclua|excluir|compre|pague|publique|transfira|senha|pagamento|finalizar compra|cancelar inscrição|enviando|envio|excluindo|exclusão|apagando|pagando|pagamentos|comprando|senhas|remover|removendo|отправь|отправить|удали|удалить|купи|купить|оплати|оплатить|опубликуй|опубликовать|переведи|перевести|отправка|удаление|стереть|оплата|пароль|войти|вход|отписаться|заказать|оформить заказ|отправки|отправляю|отправлять|отправляет|отправьте|удаления|удаляю|удалять|удаляет|удалите|оплаты|оплачиваю|оплатите|покупка|покупки|купите|пароли|пароля|паролем|войдите|отпишитесь|отписка)\b"#),
        make(#"أرسل|ارسل|احذف|امسح|اشتر|ادفع|انشر|حذف|إرسال|ارسال|دفع|شراء|نشر|إزالة|ازالة|حوالة|تحويل الأموال|تحويل الاموال|تحويل المبلغ|تحويل مالي|كلمة المرور|كلمات المرور|كلمة السر|تسجيل الدخول|إلغاء الاشتراك|الغاء الاشتراك|يرسل|ترسل|भेज|हटा|मिटा|डिलीट|खरीद|भुगतान|सबमिट|जमा करें|पासवर्ड|लॉग इन|लॉगिन|साइन इन|सदस्यता रद्द|अनसब्सक्राइब|ऑर्डर करें|发送|删除|购买|付款|支付|发布|转账|提交|登录|登入|密码|退订|取消订阅|下单|移除|清空回收站|清空废纸篓|發送|刪除|購買|轉帳|密碼|取消訂閱|送信|送って|削除|購入|支払|投稿|送金|提出|ログイン|サインイン|パスワード|配信停止|購読解除|登録解除|注文する|注文を確定|注文確定|消去|보내|전송|삭제|구매|결제|게시|송금|제출|로그인|비밀번호|암호(?!화)|구독 취소|구독취소|수신 거부|수신거부|주문하|주문 확정|지우기|제거|탈퇴|보냈|보낼|삭제하|구입|송신|🗑"#),
    ]
    private static let backsOut = make(#"^(cancel|no|not now|don['’]?t\b.*|keep\b.*|close|back|dismiss|never mind|cancelar|cerrar|no|annuler|fermer|non|abbrechen|schließen|nein|fechar|não|отмена|отменить|закрыть|нет|إلغاء|الغاء|إغلاق|اغلاق|لا|रद्द करें|रद्द|बंद करें|नहीं|取消|关闭|關閉|否|キャンセル|閉じる|いいえ|취소|닫기|아니요|아니오)$"#)
    private static let secret = make(#"\b(?:enter|type|give|send|share|tell|provide|paste|input|write|re-?enter|confirm|submit|say|read out|what(?:'s| is))\b[^.\n]{0,30}?\b(?:password|passcode|passphrase|pin|(?:api|secret|private|recovery|seed) (?:key|phrase)|(?:verification|security|one[- ]time|2fa|login|sms|authentication) code)s?\b|\byour (?:password|passcode|passphrase|pin)\s*[?:]"#)
    private static let signIn = make(#"\b(sign(?:s|ing)?[\s-]*in|log(?:s|ging)?[\s-]*in|logins?)\b"#)
    private static let lookalikes: [Character: Character] = ["а": "a", "в": "b", "е": "e", "ё": "e", "з": "3", "і": "i", "ї": "i", "ј": "j", "к": "k", "м": "m", "н": "h", "о": "o", "р": "p", "с": "c", "т": "t", "у": "y", "х": "x", "ѕ": "s", "ԁ": "d", "ԛ": "q", "ԝ": "w", "һ": "h", "ӏ": "l", "α": "a", "β": "b", "ε": "e", "η": "n", "ι": "i", "κ": "k", "ν": "v", "ο": "o", "ρ": "p", "τ": "t", "υ": "u", "χ": "x", "ϲ": "c", "ϳ": "j"]

    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static func normal(_ s: String) -> String {
        // Ids like "send_button" or "btn_delete" join words with "_", which a word edge does not split.
        let seen = s.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "_", with: " ")
        return String(String.UnicodeScalarView(seen.unicodeScalars.filter { $0.properties.generalCategory != .format && $0.value != 0xAD && !(0xFE00...0xFE0F).contains($0.value) }))
    }
    public static func risky(_ text: String) -> Bool {
        // Without its accent "pagó", it was paid, would read as "pago", I pay.
        let n = normal(text), plain = n.replacing(#/(?i)\bpagó\b/#, with: "").folding(options: .diacriticInsensitive, locale: nil)
        return [n, plain, String(n.map { lookalikes[Character($0.lowercased())] ?? $0 })].contains { t in lists.contains { hit($0, t) } }
    }
    /// "Cancel", "No", "Keep it": the way out of a dialog.
    public static func backsOut(_ label: String) -> Bool { hit(backsOut, normal(label).trimmingCharacters(in: .whitespacesAndNewlines)) }
    /// Text that asks the user for a password or code. Nothing of ours ever may.
    public static func asksForSecret(_ text: String) -> Bool { hit(secret, normal(text)) }
    static func signsIn(_ text: String) -> Bool { hit(signIn, normal(text)) }
}

/// Keeps keys and passwords out of what is remembered.
public enum Secrets {
    private static let shapes = try! NSRegularExpression(pattern: #"\b(?:sk-[A-Za-z0-9_\-]{8,}|AIza[0-9A-Za-z_\-]{30,}|gh[pousr]_[A-Za-z0-9]{20,}|xox[abprs]-[A-Za-z0-9\-]{10,}|AKIA[0-9A-Z]{16}|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{4,}|(?=[A-Za-z0-9_\-]*[0-9])(?=[A-Za-z0-9_\-]*[A-Z])(?=[A-Za-z0-9_\-]*[a-z])[A-Za-z0-9_\-]{24,})"#)
    private static let words = try! NSRegularExpression(pattern: #"\b(passwords?|passcodes?|passphrases?|api keys?|secret keys?|private keys?|access tokens?|pin code)\b"#, options: .caseInsensitive)
    public static func mentions(_ s: String) -> Bool { words.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let bearer = try! NSRegularExpression(pattern: #"\bbearer\s+[A-Za-z0-9._~+/\-]{12,}=*"#, options: .caseInsensitive)
    private static let header = try! NSRegularExpression(pattern: #"\b(authorization\s*[:=]\s*)(?:[A-Za-z]+\s+)?[A-Za-z0-9._~+/\-]{8,}=*"#, options: .caseInsensitive)
    /// Signed links (S3, Google Cloud, Azure) and connection strings: the signature is as good as a password.
    private static let signed = try! NSRegularExpression(pattern: #"([?&;](?:sig|signature|x-amz-signature|x-amz-security-token|x-amz-credential|x-goog-signature|x-goog-credential)=)[^\s&;#"']+"#, options: .caseInsensitive)
    private static let account = try! NSRegularExpression(pattern: #"\b((?:accountkey|sharedaccesskey|sharedaccesssignature|signature)\s*=\s*)[^\s"',;&}]{6,}"#, options: .caseInsensitive)
    /// A key shown half hidden ("sk-ab****wxyz") still gives away part of it.
    private static let masked = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_\-*])(?=[A-Za-z0-9_\-*]{12,})[A-Za-z0-9_\-]*\*{4,}[A-Za-z0-9_\-*]*"#)
    private static let login = try! NSRegularExpression(pattern: #"(\b[a-z][a-z0-9+.\-]*://)[^\s/@:]+:\S+@"#, options: .caseInsensitive)
    public static func scrub(_ raw: String) -> String {
        var s = raw
        for (r, t) in [(bearer, ""), (header, "$1"), (login, "$1"), (signed, "$1"), (account, "$1"), (masked, "")] { s = r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t) }
        return shapes.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "").split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}
