import XCTest

/// Walks through the app as a finger would. The build records it as a film.
final class SamaUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    private func save(_ name: String, _ text: String? = nil) {
        let folder = URL(fileURLWithPath: "/tmp/sama-ui")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
        if let text { try? text.write(to: folder.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8) }
    }

    func test1Pull() {
        app.launchArguments = ["-shots", "YES", "-still", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Next 24 hours"].waitForExistence(timeout: 60))
        sleep(2)
        at(0.5, 0.45).press(forDuration: 0.05, thenDragTo: at(0.5, 0.60), withVelocity: .slow, thenHoldForDuration: 0.4) // not far enough
        sleep(1)
        at(0.5, 0.40).press(forDuration: 0.05, thenDragTo: at(0.5, 0.92), withVelocity: .slow, thenHoldForDuration: 0.3)
        save("pulled")
        sleep(4)
        XCTAssertFalse(app.staticTexts["cancelled"].exists)
        save("after-pull", app.debugDescription)
        app.swipeUp(velocity: .slow)
        sleep(1)
        app.swipeUp(velocity: .fast)
        sleep(1)
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        sleep(1)
    }

    func test2Days() {
        app.launchArguments = ["-shots", "YES", "-still", "YES", "-shot", "sheet"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Chance of rain"].waitForExistence(timeout: 60))
        sleep(2)
        let days = app.buttons.matching(NSPredicate(format: "label MATCHES '[A-Z][a-z]+day, [A-Z][a-z]+ [0-9]+'"))
        for i in [2, 3, 5, 4, 1] where days.count > i { days.element(boundBy: i).tap(); usleep(1_100_000) }
        at(0.15, 0.48).press(forDuration: 0.05, thenDragTo: at(0.75, 0.48), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        save("days")
    }

    /// Adds widgets to the Home Screen as a person does. The pages of the gallery: small, medium and large of the one, then of the other.
    func test3Widget() {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-shots", "YES", "-still", "YES"]
        app.launch()
        _ = app.staticTexts["Next 24 hours"].waitForExistence(timeout: 90)
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(3)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60)).press(forDuration: 2.5)
        sleep(2)
        add(2, "large", board)
        add(4, "city", board)
        XCUIDevice.shared.press(.home)
        sleep(25)
        save("home", board.debugDescription)
        board.buttons["Refresh"].firstMatch.tap()
        sleep(1)
        save("tapped")
        sleep(10)
        save("refreshed")
    }

    private func add(_ page: Int, _ name: String, _ board: XCUIApplication) {
        let edit = board.buttons["Edit"]
        if edit.waitForExistence(timeout: 5) { edit.tap(); sleep(1) }
        let add = board.buttons["Add Widget"]
        guard add.waitForExistence(timeout: 5) else { save(name + "-no-gallery", board.debugDescription); return }
        add.tap()
        sleep(3)
        let search = board.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) { search.tap(); sleep(1); search.typeText("Sama"); sleep(3) }
        board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Sama' AND NOT (elementType == 49)")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        sleep(3)
        for _ in 0..<page { board.swipeLeft(); sleep(1) }
        sleep(4)
        save(name + "-gallery")
        board.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        sleep(5)
        let allow = board.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        sleep(4)
        save(name + "-added")
    }
}
