import XCTest

final class FlowUITests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ flags: [String] = [], lang: String = "en", code: String? = nil) {
        let locales = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"]
        app.launchArguments = ["-seed", "-AppleLanguages", "(\(lang))", "-AppleLocale", locales[lang] ?? "en_US"] + flags
        if let code { app.launchEnvironment["DATESTAMP_TEST_CODE"] = code }
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: id).firstMatch
        assertExists(button, id, file: file, line: line)
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        assertUI(button.isHittable, id, file: file, line: line)
        button.tap()
    }

    private func text(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let result = app.staticTexts.matching(identifier: id).firstMatch
        assertExists(result, id, file: file, line: line)
        return result
    }

    private func waitFor(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        assertExists(element, id, file: file, line: line)
    }

    private func assertExists(_ element: XCUIElement, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        assertUI(element.waitForExistence(timeout: 15), id, file: file, line: line)
    }

    private func assertUI(_ condition: Bool, _ id: String, file: StaticString = #filePath, line: UInt = #line) {
        if !condition { print(app.debugDescription) }
        XCTAssertTrue(condition, id, file: file, line: line)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testFirstOpenCloseAndSaveFourPhotos() {
        launch()
        tap("pay.close")
        tap("home.choose")
        _ = text("preview.title")
        assertExists(app.buttons.matching(identifier: "preview.photo.3").firstMatch, "preview.photo.3")
        tap("preview.missing")
        tap("date.apply")
        tap("preview.save")
        XCTAssertTrue(text("result.saved").label.contains("4"))
        waitFor("result.photo.3")
        tap("result.close")
        XCTAssertTrue(text("home.notice").label.contains("4"))
        tap("home.recent.0")
        XCTAssertTrue(text("details.saved").label.contains("4"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testPremiumStyleIsConsumedAfterSave() {
        launch(["-skip-first-paywall"])
        tap("home.style.fine")
        _ = text("preview.title")
        tap("preview.save")
        XCTAssertTrue(text("result.saved").label.contains("3"))
        XCTAssertTrue(text("result.pending").label.contains("1"))
        tap("result.close")
        XCTAssertTrue(text("home.notice").label.contains("3"))
        tap("home.style.fine")
        assertExists(app.buttons.matching(identifier: "pay.close").firstMatch, "pay.close")
    }

    func testCodeShowsPreviewBeforeApply() throws {
        let settings = ["style": "film", "corner": "topLeft", "size": "large", "format": "numeric", "font": "segments"]
        let code = "DS1:" + (try JSONSerialization.data(withJSONObject: settings)).base64EncodedString()
        launch(["-skip-first-paywall"], code: code)
        tap("home.settings")
        tap("settings.code")
        tap("code.preview")
        _ = text("code.previewed")
        tap("code.apply")
        tap("home.choose")
        let corner = app.buttons.matching(identifier: "preview.corner.topLeft").firstMatch
        assertExists(corner, "preview.corner.topLeft")
        assertUI(corner.isSelected, "preview.corner.topLeft")
    }

    func testStoreScreenshotsEnglish() { capture("en") }
    func testStoreScreenshotsSimplified() { capture("zh-Hans") }
    func testStoreScreenshotsTraditional() { capture("zh-Hant") }
    func testStoreScreenshotsJapanese() { capture("ja") }
    func testPaidReviewScreenshot() {
        launch(["-screenshots"])
        _ = text("pay.price")
        shot("paid-01-paywall")
    }

    private func capture(_ lang: String) {
        launch(["-screenshots", "-skip-first-paywall"], lang: lang)
        let choose = app.buttons.matching(identifier: "home.choose").firstMatch
        assertExists(choose, "home.choose")
        waitFor("home.recent.0")
        let canChoose = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: choose)
        let chooseResult = XCTWaiter.wait(for: [canChoose], timeout: 15)
        if chooseResult != .completed { print(app.debugDescription) }
        XCTAssertEqual(chooseResult, .completed)
        XCTAssertTrue(app.buttons["home.recent.0"].label.contains("4"))
        shot("store-\(lang)-01-home")
        tap("home.choose")
        _ = text("preview.title")
        waitFor("preview.photo.3")
        waitFor("preview.fillAndSave")
        XCTAssertTrue(text("preview.captureDate").label.contains("2026.11.29"))
        waitFor("preview.image")
        XCTAssertTrue(app.buttons["preview.fillAndSave"].label.contains("1"))
        XCTAssertTrue(app.buttons["preview.save"].label.contains("3"))
        shot("store-\(lang)-02-batch")
        tap("preview.compare")
        for style in ["film", "fine", "handwritten", "location"] {
            waitFor("styles.sample." + style)
        }
        shot("store-\(lang)-03-styles")
        tap("sheet.close")
        tap("preview.fillAndSave")
        waitFor("date.photo")
        waitFor("date.picker")
        _ = text("date.why")
        XCTAssertTrue(app.buttons["date.apply"].label.contains("4"))
        shot("store-\(lang)-04-date")
        tap("date.apply")
        XCTAssertTrue(text("result.saved").label.contains("4"))
        for index in 0..<4 { waitFor("result.photo.\(index)") }
        XCTAssertTrue(app.buttons["result.share"].isEnabled)
        waitFor("result.milestone")
        waitFor("result.next")
        shot("store-\(lang)-05-result")
    }
}
