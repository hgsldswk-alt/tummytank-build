import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private func launch(_ demo: String, language: String = "en", locale: String = "en_US") -> XCUIApplication {
        executionTimeAllowance = 900
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        return app
    }

    private func capture(_ demo: String, ready: String, name: String,
                         language: String = "en", locale: String = "en_US") {
        let app = launch(demo, language: language, locale: locale)
        defer { app.terminate() }
        let element = app.descendants(matching: .any).matching(identifier: ready).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 90), demo)
        sleep(1)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHome() { capture("home", ready: "tank.add", name: "store-01-home") }
    func testMurky() { capture("murky", ready: "tank.add", name: "store-02-murky") }
    func testLog() { capture("log", ready: "log.ready", name: "store-03-log") }
    func testCalendar() { capture("calendar", ready: "calendar.ready", name: "store-04-calendar") }
    func testStats() { capture("stats", ready: "stats.ready", name: "store-05-stats") }
    func testCollection() { capture("collection", ready: "collection.ready", name: "store-06-collection") }
    func testReport() { capture("report", ready: "report.ready", name: "store-07-report") }
    func testPaywall() { capture("paywall", ready: "closePaywall", name: "store-08-paywall") }
    func testEmpty() { capture("empty", ready: "tank.add", name: "store-09-empty") }

    private func localized(_ language: String, _ locale: String, _ tag: String) {
        let screens = [("home", "tank.add", "01-home"), ("log", "log.ready", "03-log"),
                       ("stats", "stats.ready", "05-stats")]
        for (state, ready, page) in screens {
            capture(state, ready: ready, name: "store-\(tag)-\(page)", language: language, locale: locale)
        }
    }

    func testChineseScreens() { localized("zh-Hans", "zh_CN", "zh") }
    func testJapaneseScreens() { localized("ja", "ja_JP", "ja") }

    func testFirstTapUndoAndSaveTwice() {
        let app = launch("empty")
        defer { app.terminate() }
        let add = app.buttons["tank.add"]
        let details = app.descendants(matching: .any).matching(identifier: "log.ready").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 90))
        XCTAssertEqual(add.value as? String, "0")
        for (action, count) in [("log.undo", "0"), ("log.done", "1"), ("log.done", "2")] {
            add.tap()
            let button = app.buttons[action]
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: details)
            let actionable = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"), object: button
            )
            XCTAssertEqual(XCTWaiter.wait(for: [shown, actionable], timeout: 10), .completed)
            button.tap()
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true AND value == %@", count),
                                                   object: add)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
    }
}
