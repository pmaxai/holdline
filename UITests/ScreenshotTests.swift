import XCTest

/// Smoke test plus App Store screenshots. Screenshots use the app's demo mode
/// (`-HLDemo <screen>`), a mid-game state that is never saved.
///
/// CI passes SCREENSHOT_DIR (via TEST_RUNNER_SCREENSHOT_DIR) to write PNGs.
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testFirstLaunchStartsABattle() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Upgrades"].waitForExistence(timeout: 20), "battle HUD should appear")
        XCTAssertTrue(app.tabBars.buttons.count >= 5 || app.buttons["Workshop"].exists)
        // Let the first wave play for a moment; the app must keep running.
        sleep(6)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testScreenshots() throws {
        let screens: [(String, String, Double)] = [
            ("battle", "01-battle", 7),
            ("workshop", "02-workshop", 3),
            ("lab", "03-lab", 3),
            ("army", "04-army", 3),
            ("missions", "05-missions", 3),
            ("store", "06-store", 4),
        ]
        let environment = ProcessInfo.processInfo.environment
        let language = environment["SCREENSHOT_LANGUAGE"] ?? "en"
        let locale = language == "de" ? "de_DE" : "en_US"
        for (screen, name, wait) in screens {
            let app = XCUIApplication()
            app.launchArguments += ["-HLDemo", screen, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            sleep(UInt32(wait))
            save(name: name, language: language)
            app.terminate()
        }
    }

    private func save(name: String, language: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(language)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)

        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["SCREENSHOT_DIR"], !directory.isEmpty else { return }
        let device = environment["SCREENSHOT_DEVICE"] ?? "device"
        let folder = URL(fileURLWithPath: directory).appendingPathComponent(language).appendingPathComponent(device)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}
