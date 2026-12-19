import Foundation
import Testing
@testable import SlipstreamCore

/// Cases from Freefall's tests/test_redact.py (MIT). Tokens are built at run time, as there.
@Suite struct FreefallPortRedactTests {
    static let token = "abcdef" + "1234567890" + "secret"

    // test_authorization_other_schemes_scrub_the_token_not_the_scheme / test_unknown_authorization_scheme_never_leaves_its_token
    @Test(arguments: ["ApiKey", "Token", "OAuth", "Digest", "Bearer", "Basic", "CustomScheme", "Foo", "x"])
    func authorizationTokenGoes(_ scheme: String) {
        let out = Secrets.scrub("upstream said Authorization: \(scheme) \(Self.token) (401)")
        #expect(!out.contains(Self.token), "\(out)")
        #expect(out.contains("upstream said") && out.contains("(401)"))
    }

    @Test func jwtGoes() {
        let jwt = ["eyJ" + "hbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9", "eyJ" + "zdWIiOiJ0ZXN0LXN1YmplY3QifQ", "dGVzdHNpZ25hdHVyZWR1bW15"].joined(separator: ".")
        let out = Secrets.scrub("token rejected: \(jwt) retry later")
        #expect(!out.contains(jwt) && out.contains("token rejected:") && out.contains("retry later"))
    }

    static let pass = ["synthetic", "proxy", "pass"].joined(separator: "-")
    // test_url_credentials_are_scrubbed_whatever_the_password_holds
    @Test(arguments: [
        ("InvalidProxy: socks5h://user:ab/\(pass)@127.0.0.1:9", "127.0.0.1:9"),
        ("cannot connect to http://u:p@ss/\(pass)@proxy.example:3128 now", "proxy.example:3128 now"),
        ("https://api.example/v1/models is fine", "https://api.example/v1/models is fine"),
    ])
    func urlCredentialsGo(_ text: String, _ kept: String) {
        let out = Secrets.scrub(text)
        #expect(out.contains(kept) && !out.contains(Self.pass), "\(out)")
    }

    @Test func plainErrorsStay() {
        #expect(Secrets.scrub("model not found (404), retry later") == "model not found (404), retry later")
        #expect(Secrets.scrub("Bearer") == "Bearer")
    }

    // test_redact_stays_fast_on_long_text_without_spaces
    @Test(arguments: ["http://a/", "://", "a@", "http://u:p@h/", "Authorization: x ", "a*"])
    func fastOnLongText(_ unit: String) {
        let text = String(repeating: unit, count: 200_000 / unit.count)
        let t = Date()
        let out = Secrets.scrub(text)
        #expect(Date().timeIntervalSince(t) < 0.5, "\(unit)")
        #expect(out.count <= text.count)
    }
}
