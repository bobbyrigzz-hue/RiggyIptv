import XCTest

/// Uses the app the way a finger does. What it finds is written to a file, a line for each, like the app's own tests.
final class Touch: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.riggyiptv.app")
    private let base = ProcessInfo.processInfo.environment["BASE"] ?? "http://127.0.0.1:8799"
    private let who = ProcessInfo.processInfo.environment["WHO"] ?? ""
    private let out = ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/shots"
    private var n = 0

    override func setUp() { continueAfterFailure = true; executionTimeAllowance = 1500 }

    private func note(_ s: String) {
        let f = out + "/touch.txt", line = Data((s + "\n").utf8)
        if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(line); h.closeFile() } else { FileManager.default.createFile(atPath: f, contents: line) }
    }
    private func picture(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/touch-\(who)\(name).png")) }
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

    /// Over its menu the Simple list has one page over the other, and each goes back to the one before.
    func testListWays() {
        start("list", "movies")
        guard check(button("All movies").waitForExistence(timeout: 90), "simple list: the categories of films") else { return }
        func back() { app.navigationBars.buttons.firstMatch.tap(); sleep(2) }
        button("All movies").tap()
        guard check(button("Northbound").waitForExistence(timeout: 20), "simple list: the films of one") else { return }
        button("Northbound").tap(); let play = app.buttons["Play"].firstMatch
        check(play.waitForExistence(timeout: 20), "simple list: a film's page over them"); picture("ways-film")
        back(); check(!play.exists && button("Northbound").exists, "simple list: back to the films")
        app.navigationBars.buttons["Settings"].tap()
        check(button("VPN").waitForExistence(timeout: 15) && app.staticTexts["Settings"].exists, "simple list: from there to the settings")
        button("VPN").tap(); sleep(2); picture("ways-vpn"); check(!button("Update content").exists, "simple list: a page over those")
        back(); check(button("Update content").waitForExistence(timeout: 10), "simple list: back to the settings")
        back(); check(button("Northbound").waitForExistence(timeout: 10), "simple list: back to the films")
        app.navigationBars.buttons["Order"].tap(); sleep(1)
        let name = app.buttons["A to Z"].firstMatch
        if check(name.waitForExistence(timeout: 10), "simple list: the order of films") { picture("ways-order"); name.tap(); sleep(2); check(button("Echo Valley").isHittable, "simple list: from A to Z") }
        back(); check(button("All movies").waitForExistence(timeout: 10), "simple list: back to the categories")
        app.navigationBars.buttons["Order of the categories"].tap()
        let hide = app.buttons["Hide or lock categories"].firstMatch
        if check(hide.waitForExistence(timeout: 10), "simple list: what belongs to the categories") { hide.tap(); sleep(2); picture("ways-hide"); check(!button("All movies").exists, "simple list: the page where they're hidden"); back() }
        back(); check(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Live TV,'")).firstMatch.waitForExistence(timeout: 10), "simple list: and back to the menu"); picture("ways-menu")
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

    /// From the wall of posters to its page, played, skipped through, dragged through, left. It stands still for most of it: a busy Mac needs
    /// half a minute for some of the touches, and meanwhile a film goes on.
    func testFilm() {
        start("modern", "movies")
        guard check(button("Northbound").waitForExistence(timeout: 90), "film: the posters are there") else { return }
        button("Northbound").tap()
        let play = app.buttons["Play"].firstMatch
        guard check(play.waitForExistence(timeout: 20), "film: a touch opens its page") else { return }
        play.tap(); sleep(8)
        guard let a = position() else { check(false, "film: it opens"); return }
        sleep(4); let b = position()
        check(b.map { $0.now > a.now && $0.of > 60 } == true, "film: it plays (\(a.now) s, \(b?.now ?? -1) s of \(b?.of ?? -1))")
        picture("film")
        let pause = app.buttons["Pause"].firstMatch
        guard check(lit(pause), "film: there's a button to pause") else { return }
        pause.tap(); sleep(2); let x = position()?.now ?? -1; sleep(5); let y = position()?.now ?? -2
        check(x == y && app.buttons["Play"].exists, "film: it stands still (\(x), \(y))")
        // Skipping, three quick touches in a row
        let on = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Forward '")).firstMatch
        if check(lit(on), "film: there's a button to skip") {
            let by = Int(on.label.components(separatedBy: " ")[1]) ?? 0
            on.tap(); on.tap(); on.tap(); sleep(4); let to = position()?.now ?? 0
            check(abs(to - (y + 3 * by)) <= 3, "film: three touches skip three times \(by) s (\(y) to \(to))")
        }
        let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back ' AND label ENDSWITH 'seconds'")).firstMatch
        if check(lit(back), "film: there's a button back") {
            let by = Int(back.label.components(separatedBy: " ")[1]) ?? 0, from = position()?.now ?? 0
            back.tap(); sleep(4); let to = position()?.now ?? 0
            check(abs(to - (from - by)) <= 3, "film: and back \(by) s (\(from) to \(to))")
        }
        // Dragged along the line, and touched somewhere on it
        let bar = app.descendants(matching: .any)["Position"].firstMatch
        if let p = position() {
            bar.coordinate(withNormalizedOffset: CGVector(dx: Double(p.now) / Double(max(1, p.of)), dy: 0.3)).press(forDuration: 0.15, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
            sleep(5); let to = position()
            check(to.map { abs(Double($0.now) / Double(max(1, $0.of)) - 0.6) < 0.06 } == true, "film: dragged to six tenths of it (\(to?.now ?? -1) of \(to?.of ?? -1))")
            bar.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap(); sleep(5); let then = position()
            check(then.map { abs(Double($0.now) / Double(max(1, $0.of)) - 0.3) < 0.06 } == true, "film: a touch at three tenths goes there (\(then?.now ?? -1))")
        }
        picture("film-paused")
        let from = position()?.now ?? 0
        app.buttons["Play"].firstMatch.tap(); sleep(6)
        check((position()?.now ?? 0) > from, "film: and it goes on (\(from), \(position()?.now ?? -1))")
        // Small, and large again
        let small = app.buttons["Shrink the player"].firstMatch
        if check(lit(small), "film: there's a button to make it small") {
            small.tap(); sleep(3); picture("film-small")
            check(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Resume' OR label == 'Play'")).firstMatch.exists, "film: small, and its page is there")
            let large = app.descendants(matching: .any)["Open player"].firstMatch
            if check(large.waitForExistence(timeout: 10), "film: the small one can be touched") { large.tap(); check(small.waitForExistence(timeout: 15), "film: and is large again") }
        }
        if check(lit(app.buttons["Close"].firstMatch), "film: there's a button to close it") { app.buttons["Close"].firstMatch.tap() }
        sleep(2); picture("film-closed")
        check(!app.buttons["Shrink the player"].exists && app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Resume'")).firstMatch.exists, "film: closed, and its page offers to resume")
    }

    // MARK: back

    private func swipe(from x: Double, _ y: Double = 0.55, to: Double = 0.95) {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(2)
    }
    /// As everywhere on the phone a swipe to the right goes back: from the edge of the glass, and from the edge of the page beside the menu.
    func testBack() {
        for (from, what) in [(0.0, "from the edge of the glass"), (0.19, "from the edge of the page"), (0.45, "from its middle")] {
            start("modern", "movies")
            guard check(button("Northbound").waitForExistence(timeout: 90), "back: the posters are there") else { continue }
            button("Northbound").tap()
            guard check(app.buttons["Play"].firstMatch.waitForExistence(timeout: 20), "back: a film's page") else { continue }
            sleep(2); swipe(from: from); picture("back-film-\(Int(from * 100))")
            check(!app.buttons["Play"].exists && button("Northbound").exists, "back: a swipe \(what) leaves a film's page")
            // (In its middle a channel's page has lists of its own.)
            if from > 0.4 { continue }
            start("modern", "schedule")
            guard check(app.buttons["Watch"].firstMatch.waitForExistence(timeout: 90), "back: a channel's page") else { continue }
            sleep(2); swipe(from: from); picture("back-channel-\(Int(from * 100))")
            check(!app.buttons["Watch"].exists, "back: a swipe \(what) leaves a channel's page")
        }
    }

    // MARK: keys, as with a keyboard on an iPad

    private func key(_ k: String, _ with: XCUIElement.KeyModifierFlags = []) { app.typeKey(k, modifierFlags: with); sleep(2) }
    private func key(_ k: XCUIKeyboardKey) { app.typeKey(k, modifierFlags: []); sleep(2) }
    private func texts() -> [String] { app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label) }

    /// Which ways of waiting for a key work at all.
    func testKeyWays() {
        for page in ["keysfree", "keysheld"] {
            start("modern", page)
            guard check(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'a, seen'")).firstMatch.waitForExistence(timeout: 120), "keys: the page \(page)") else { continue }
            sleep(2); for k in ["a", "b", "d", "e", "g", "h"] { key(k) }
            for k in [XCUIKeyboardKey.downArrow, .downArrow, .downArrow, .upArrow, .upArrow, .upArrow, .escape, .escape] { key(k) }
            note("      \(page): " + texts().joined(separator: " | ")); picture(page)
        }
    }
    func testKeys() {
        start("modern", "playerup")
        let pause = app.buttons["Pause"].firstMatch, play = app.buttons["Play"].firstMatch
        guard check(pause.waitForExistence(timeout: 120), "keys: a channel is on") else { return }
        sleep(6); _ = lit(pause); let first = texts()
        key(" "); check(play.waitForExistence(timeout: 8), "keys: space stops it"); picture("keys-stopped")
        key(" "); check(pause.waitForExistence(timeout: 8), "keys: and lets it go on")
        key(.downArrow); sleep(6); _ = lit(pause); let second = texts(); picture("keys-next")
        check(first.contains { $0.hasPrefix("Wild Earth") } && !second.contains { $0.hasPrefix("Wild Earth") }, "keys: the arrow down, and the next channel is on (\(first.joined(separator: " | ")) -> \(second.joined(separator: " | ")))")
        key(.upArrow); sleep(6); _ = lit(pause); check(texts().contains { $0.hasPrefix("Wild Earth") }, "keys: the arrow up, and it's the one before")
        // (Those of its own category.)
        key("c"); check(button("Cosmos Docs").waitForExistence(timeout: 10), "keys: C opens the channels"); picture("keys-channels")
        // (Escape never reaches an app in these simulators, whichever way it waits for it: see testKeyWays.)
        key("c"); sleep(1); check(!button("Cosmos Docs").exists, "keys: and closes them")
        for (k, title) in [("5", "Series"), ("3", "TV Guide"), ("f", "Search"), (",", "Settings")] { key(k, .command); check(app.staticTexts[title].waitForExistence(timeout: 10), "keys: command \(k) opens \(title)") }
        picture("keys-settings")
        start("modern", "filmplayer")
        guard check(pause.waitForExistence(timeout: 120), "keys: a film is on") else { return }
        sleep(6); key(" "); sleep(2)
        guard let a = position() else { check(false, "keys: where it is"); return }
        key(.rightArrow); key(.rightArrow); sleep(5); let b = position()?.now ?? -1
        check(b - a.now >= 20, "keys: the arrow to the right skips (\(a.now), \(b))")
        key(.leftArrow); sleep(5); let c = position()?.now ?? -1
        check(c >= 0 && c < b, "keys: the arrow to the left goes back (\(b), \(c))"); picture("keys-film")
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
