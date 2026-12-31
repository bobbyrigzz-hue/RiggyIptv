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

    // MARK: a film

    /// Where the film is, in seconds. (The buttons over the picture come with a touch and go by themselves.)
    private func position() -> (now: Int, of: Int)? {
        let p = app.descendants(matching: .any)["Position"].firstMatch
        for _ in 0..<3 where !p.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap(); _ = p.waitForExistence(timeout: 4) }
        guard p.exists, let v = p.value as? String else { return nil }
        let t = v.components(separatedBy: " of ").map { $0.components(separatedBy: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
        return t.count == 2 ? (t[0], t[1]) : nil
    }
    private func lit(_ b: XCUIElement) -> Bool {
        for _ in 0..<3 where !b.exists || !b.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap(); _ = b.waitForExistence(timeout: 4) }
        return b.exists
    }

    func testFilm() {
        // (The other one has been watched for longer than the pretend provider's films are.)
        start("modern", "movie")
        // (Home, which stands behind it, has one with the film's name.)
        let play = app.buttons.matching(NSPredicate(format: "label == 'Play' OR label BEGINSWITH 'Play,' OR label BEGINSWITH 'Resume,'")).firstMatch
        guard check(play.waitForExistence(timeout: 90), "film: its page") else { return }
        play.tap(); sleep(8)
        guard let a = position() else { check(false, "film: it opens"); return }
        sleep(4); let b = position()
        check(b.map { $0.now > a.now && $0.of > 60 } == true, "film: it plays (\(a.now) s, \(b?.now ?? -1) s of \(b?.of ?? -1))")
        picture("film")
        // Skipping, three quick touches in a row
        let on = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Forward '")).firstMatch
        if check(lit(on), "film: there's a button to skip") {
            let by = Int(on.label.components(separatedBy: " ")[1]) ?? 0, from = position()?.now ?? 0
            on.tap(); on.tap(); on.tap(); sleep(3)
            let to = position()?.now ?? 0
            check(to >= from + 3 * by - 2 && to <= from + 3 * by + 60, "film: three touches skip three times \(by) s (\(from) to \(to))")
        }
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back ' AND label ENDSWITH 'seconds'")).firstMatch
        if lit(back) {
            let by = Int(back.label.components(separatedBy: " ")[1]) ?? 0, from = position()?.now ?? 0
            back.tap(); sleep(3); let to = position()?.now ?? 0
            check(to >= from - by - 2 && to < from + 12, "film: and back \(by) s (\(from) to \(to))")
        } else { check(false, "film: there's a button back") }
        // Dragged along the line
        if let p = position() {
            let bar = app.descendants(matching: .any)["Position"].firstMatch
            bar.coordinate(withNormalizedOffset: CGVector(dx: Double(p.now) / Double(max(1, p.of)), dy: 0.3)).press(forDuration: 0.15, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
            sleep(4); let to = position()
            check(to.map { abs(Double($0.now) / Double(max(1, $0.of)) - 0.6) < 0.09 } == true, "film: dragged to six tenths of it (\(to?.now ?? -1) of \(to?.of ?? -1))")
        }
        let pause = app.buttons["Pause"]
        if check(lit(pause), "film: there's a button to pause") {
            pause.tap(); sleep(2); let x = position()?.now; sleep(4); let y = position()?.now
            check(x != nil && x == y && app.buttons["Play"].exists, "film: it stands still (\(x ?? -1), \(y ?? -1))")
        }
        picture("film-paused")
        if check(lit(app.buttons["Close"]), "film: there's a button to close it") { app.buttons["Close"].tap() }
        check(play.waitForExistence(timeout: 20) && play.isHittable, "film: closed, its page is there again")
    }

    /// Every part of the app from the menu at the side, and the row of pictures of the Classic box.
    func testMenu() {
        start("modern", "home")
        guard check(app.buttons["Live"].waitForExistence(timeout: 90) || app.buttons["Live TV"].exists, "modern: the menu is there") else { return }
        for (b, title) in [("Movies", "Movies"), ("Series", "Series"), ("Guide", "TV Guide"), ("Catch-up", "Catch-up"), ("Favourites", "Favourites"), ("Downloads", "Downloads"), ("Search", "Search"), ("Settings", "Settings"), ("Live", "Live TV")] {
            let e = app.buttons[b].exists ? app.buttons[b] : app.buttons[title]
            guard check(e.exists, "modern: “\(b)” is in the menu") else { continue }
            e.firstMatch.tap()
            check(app.staticTexts[title].waitForExistence(timeout: 15), "modern: it opens \(title)")
        }
        // A look is chosen in Settings
        (app.buttons["Settings"].firstMatch).tap(); sleep(1)
        let list = app.buttons["Simple list"].firstMatch
        if check(list.waitForExistence(timeout: 10), "settings: the looks are there") {
            list.tap(); sleep(3); picture("chosen")
            // (The menu at the side has a button that's called just that.)
            let big = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Live TV,'")).firstMatch
            check(big.waitForExistence(timeout: 10) && !app.buttons["Live TV"].exists, "settings: a touch on the Simple list, and its menu is there")
            big.tap()
            check(button("Documentaries").waitForExistence(timeout: 15) && app.textFields.firstMatch.exists, "simple list: from its menu to the categories")
            picture("chosen-live")
        }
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
            let seen = (try? app.snapshot()).map(all) ?? []
            // Beside the list or over it the row says so itself; where it fills the screen, the name stands under the picture.
            on = seen.contains { $0.elementType == .button && $0.label.contains(called) && ($0.isSelected || $0.label.contains("Playing")) }
                || seen.contains { $0.label == "Channels" } && seen.contains { $0.elementType == .staticText && $0.label.count > 4 && called.contains($0.label) }
        }
        check(on, "\(name): far down in it, a touch on “\(called)” plays that one")
        picture("\(layout)-far-playing")
    }
    func testFarSimple() { far("list", "simple list", "insidedock") }
    func testFarModern() { far("modern", "modern", "group") }
    func testFarClassic() { far("classic", "classic box", "group") }
}
