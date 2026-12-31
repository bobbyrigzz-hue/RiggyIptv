import XCTest

/// Uses the app the way a finger does. What it finds is written to a file, a line for each, like the app's own tests.
final class Touch: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.riggyiptv.app")
    private let base = ProcessInfo.processInfo.environment["BASE"] ?? "http://127.0.0.1:8799"
    private let out = ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/shots"
    private var n = 0

    override func setUp() { continueAfterFailure = true; executionTimeAllowance = 1500 }

    private func note(_ s: String) {
        let f = out + "/touch.txt", line = Data((s + "\n").utf8)
        if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(line); h.closeFile() } else { FileManager.default.createFile(atPath: f, contents: line) }
    }
    private func picture(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/touch-\(name).png")) }
    @discardableResult private func check(_ ok: Bool, _ what: String) -> Bool {
        note((ok ? "ok    " : "FAIL  ") + what)
        if !ok { n += 1; picture("fail-\(n)"); note("      " + labels().prefix(40).joined(separator: " | ")) }
        return ok
    }
    private func labels() -> [String] { app.buttons.allElementsBoundByIndex.prefix(60).map(\.label) }

    /// The first button whose name begins so (and has this in it).
    private func button(_ begin: String, with more: String? = nil) -> XCUIElement {
        let p = more.map { NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", begin, $0) } ?? NSPredicate(format: "label BEGINSWITH %@", begin)
        return app.buttons.matching(p).firstMatch
    }
    private func start(_ layout: String, _ screen: String, _ more: [String] = []) {
        app.terminate()
        app.launchArguments = ["-demoServer", base, "-demoScreen", screen, "-demoLayout", layout] + more
        app.launch()
    }
    /// A quick flick up in the middle of the list.
    private func fling() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.86)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(2)
    }

    func testSimpleList() {
        start("list", "live")
        guard check(button("Documentaries").waitForExistence(timeout: 90), "simple list: the categories are there") else { return }
        button("Documentaries").tap()
        guard check(button("Cosmos Docs").waitForExistence(timeout: 20), "simple list: a touch opens a category") else { return }
        button("Wild Earth").tap()
        check(button("Wild Earth", with: "Playing").waitForExistence(timeout: 30), "simple list: a touch on a channel plays it")
        picture("list-playing")
        // The three dots
        app.buttons["More for Cosmos Docs"].tap()
        if check(app.buttons["Add to favourites"].waitForExistence(timeout: 10), "simple list: the three dots open a menu") {
            picture("list-dots"); app.buttons["Add to favourites"].tap(); sleep(2)
            app.buttons["More for Cosmos Docs"].tap()
            check(app.buttons["Remove from favourites"].waitForExistence(timeout: 10), "simple list: and what's chosen there is done")
            app.buttons["Remove from favourites"].tap(); sleep(2)
        }
        // Held
        button("Cosmos Docs").press(forDuration: 1.3)
        if check(app.buttons["What's on"].waitForExistence(timeout: 10), "simple list: a channel that's held has the same menu") {
            picture("list-held"); app.buttons["What's on"].tap()
            check(app.staticTexts["Cosmos Docs"].waitForExistence(timeout: 15), "simple list: from there to what's on"); sleep(1)
            app.navigationBars.buttons.firstMatch.tap()
            check(button("Cosmos Docs").waitForExistence(timeout: 15), "simple list: and back")
        }
        // The second touch fills the screen, and turns it
        button("Wild Earth").tap(); sleep(3); picture("list-full")
        check(!button("Cosmos Docs").isHittable, "simple list: a second touch fills the screen")
        // Back again: a swipe from the edge
        start("list", "live"); _ = button("Documentaries").waitForExistence(timeout: 90)
        button("Documentaries").tap(); _ = button("Cosmos Docs").waitForExistence(timeout: 20); sleep(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)))
        check(button("Lifestyle").waitForExistence(timeout: 10), "simple list: a swipe from the edge goes back")
        // Typing
        let field = app.textFields.firstMatch
        field.tap(); field.typeText("sport"); sleep(2); picture("list-typed")
        check(button("Coastline Sports").waitForExistence(timeout: 10) && button("Sports").exists, "simple list: what's typed finds categories and channels")
    }

    /// After a long way through a list, a row still does what it says.
    private func far(_ layout: String, _ name: String, _ screen: String) {
        start(layout, screen)
        let table = app.tables.firstMatch
        guard check(table.waitForExistence(timeout: 150), "\(name): a list of some hundred channels") else { return }
        sleep(8)
        for _ in 0..<6 { fling() }
        picture("\(layout)-far")
        // The channel in the middle of the screen. (All of it is read at once: asked for one by one, the rows take seconds each.)
        let mid = app.frame.midY + 80
        func all(_ s: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] { [s] + s.children.flatMap(all) }
        let rows = ((try? table.snapshot()).map(all) ?? []).filter { $0.elementType == .button && $0.frame.minY < mid && $0.frame.maxY > mid && $0.frame.width > 120 }
        guard let b = rows.first else { check(false, "\(name): there's a row"); return }
        let words = b.label.components(separatedBy: ", ")
        // The Classic box says the number first.
        let called = words.count > 1 && Int(words[0]) != nil ? words[1] : words[0]
        note("      a touch at \(Int(mid)) on \(b.label)")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: b.frame.midX, dy: mid)).tap()
        let t = Date()
        var on = false
        while !on, Date().timeIntervalSince(t) < 60 {
            sleep(2)
            on = ((try? app.snapshot()).map(all) ?? []).contains { $0.elementType == .button && $0.label.contains(called) && ($0.isSelected || $0.label.contains("Playing")) }
        }
        check(on, "\(name): far down in it, a touch on “\(called)” plays that one")
        picture("\(layout)-far-playing")
    }
    func testFarSimple() { far("list", "simple list", "insidedock") }
    func testFarModern() { far("modern", "modern", "group") }
    func testFarClassic() { far("classic", "classic box", "group") }
}
