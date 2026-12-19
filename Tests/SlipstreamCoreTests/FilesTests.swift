import Testing
@testable import SlipstreamCore

@Suite struct FilesTests {
    let home = "/Users/ana"
    @Test func staysInsideHome() {
        #expect(Files.path("~/Desktop/trip", home: home) == "/Users/ana/Desktop/trip")
        #expect(Files.path("Desktop/trip", home: home) == "/Users/ana/Desktop/trip")
        for bad in ["/etc/hosts", "~/../bob/x", "/Users/anabel/x", "~/Desktop/../../../etc"] { #expect(Files.path(bad, home: home) == nil, "\(bad)") }
    }
    @Test func picksTheObviousFile() {
        #expect(Files.best(["/Users/ana/work/old/trip notes.txt", "/Users/ana/Desktop/trip", "/Users/ana/Library/trip"], name: "Trip") == "/Users/ana/Desktop/trip")
        #expect(Files.best(["/Users/ana/Documents/budget 2025.xlsx", "/Users/ana/Documents/a/budget.xlsx"], name: "budget") == "/Users/ana/Documents/a/budget.xlsx")
        #expect(Files.best(["/Users/ana/Library/x"], name: "x") == nil)
    }
    @Test func asksBeforeRunningAnything() throws {
        #expect(Files.runs("/a/setup.command") && Files.runs("/a/App.app") && !Files.runs("/a/photo.png") && !Files.runs("/a/folder"))
        #expect(Gate.check(.openFile("/a/setup.command", app: nil), .init()) == .confirm("Run setup.command"))
        #expect(Gate.check(.openFile("/a/trip", app: "Visual Studio Code"), .init()) == .allow)
        #expect(try PlanLine.parse("make_folder ~/Desktop/trip") == .action(.makeFolder("~/Desktop/trip")))
        #expect(try PlanLine.parse("open_file ~/Desktop/trip | Visual Studio Code") == .action(.openFile("~/Desktop/trip", app: "Visual Studio Code")))
        #expect(try PlanLine.parse("open_file budget.xlsx") == .action(.openFile("budget.xlsx", app: nil)))
    }
}
