import Testing
@testable import SlipstreamCore

/// Cases from Freefall's app/Tests/FreefallCoreTests/KeyCheckTests.swift (MIT): which server
/// addresses may get the key and screenshots.
@Suite struct FreefallPortKeyCheckTests {
    static let at = "@"
    @Test(arguments: ["https://gw.example/v1", "http://localhost:4000/v1", "http://[::1]:4000", "http://127.0.0.1:4000", "https://gateway.example/v1/"])
    func allowed(_ base: String) { #expect(Providers.problem(with: Providers.normalize(base)) == nil, "\(base)") }

    @Test(arguments: ["http://10.0.0.2:4000", "https://a:b" + at + "gw.example", "https://", "http://gateway.example/v1",
                      "https://user:pw" + at + "gateway.example/v1", "ftp://gateway.example", "not a url", "",
                      "https://gw.example" + at + "evil.example/v1"])
    func refused(_ base: String) { #expect(Providers.problem(with: Providers.normalize(base)) != nil, "\(base)") }

    @Test func chatAddressOnlyForAnAllowedBase() {
        #expect(Providers.chatURL("https://gateway.example/v1/")?.absoluteString == "https://gateway.example/v1/chat/completions")
        #expect(Providers.chatURL("https://gateway.example/v1/chat/completions")?.absoluteString == "https://gateway.example/v1/chat/completions")
        #expect(Providers.chatURL("http://gateway.example/v1") == nil)
    }
}
