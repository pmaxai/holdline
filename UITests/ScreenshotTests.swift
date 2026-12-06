import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest

/// Smoke test plus App Store screenshots. Screenshots use the app's demo mode
/// (`-HLDemo <screen>`), a mid-game state that is never saved.
///
/// CI passes SCREENSHOT_DIR (via TEST_RUNNER_SCREENSHOT_DIR) to write PNGs.
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A fresh install: the first run starts on its own, the tutorial hint
    /// appears, and buying an in-run upgrade works.
    func testFirstLaunchStartsABattle() {
        ensureFullScreenApps()
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        // A freshly booted CI simulator can take a while for the first launch.
        XCTAssertTrue(app.staticTexts["Upgrades"].waitForExistence(timeout: 60), "battle HUD should appear")
        sleep(3)
        save(name: "00-first-launch", language: "smoke")

        // The first drones pay 1 coin each; Troop damage costs 10.
        let troopDamage = app.buttons["upgrade.troopDamage"]
        XCTAssertTrue(troopDamage.waitForExistence(timeout: 10))
        let deadline = Date().addingTimeInterval(90)
        while !troopDamage.isEnabled && Date() < deadline {
            sleep(2)
        }
        XCTAssertTrue(troopDamage.isEnabled, "the player should afford the first upgrade within 90 seconds")
        save(name: "01-tutorial-upgrade", language: "smoke")

        // On a busy CI simulator the HUD redraws every frame and a single tap
        // can get lost. Tap when enabled and wait for the level to change, a
        // few times, before calling the purchase broken.
        var bought = false
        for attempt in 0..<5 where !bought {
            if troopDamage.isEnabled {
                // Every other attempt taps the tile's centre by coordinate,
                // which skips the element lookup at tap time.
                if attempt.isMultiple(of: 2) {
                    troopDamage.tap()
                } else {
                    troopDamage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
            }
            bought = waitForValue(of: troopDamage, containing: "Level 1", timeout: 4)
        }
        if !bought { printState(of: app, tile: troopDamage) }
        XCTAssertTrue(bought, "the upgrade should be bought")
        sleep(8)
        save(name: "02-after-upgrade", language: "smoke")
        XCTAssertEqual(app.state, .runningForeground)

        // For review only: the Battle tab icon shimmers while the run goes on
        // behind another tab.
        let forge = app.tabBars.buttons["Forge"]
        if forge.waitForExistence(timeout: 5) {
            forge.tap()
            sleep(2)
            save(name: "03-battle-in-background", language: "smoke")
        }
    }

    func testScreenshots() throws {
        ensureFullScreenApps()
        let screens: [(String, String, Double)] = [
            ("battle", "01-battle", 6),
            ("workshop", "02-forge", 3),
            ("lab", "03-arcanum", 3),
            ("army", "04-army", 3),
            ("missions", "05-missions", 3),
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

    /// Review screenshots for the in-app purchases (App Store Connect › In-App
    /// Purchases › Review Information). English, with the US prices.
    func testInAppPurchaseReviewScreenshots() throws {
        let screens: [(String, String)] = [
            ("iap-offers", "iap-1-store-offers"),
            ("iap-gems", "iap-2-gem-packs"),
            ("iap-starter", "iap-3-starter-pack"),
            ("iap-charter", "iap-4-commanders-charter"),
            ("iap-bought", "iap-5-offers-bought"),
            ("ascension", "review-ascension"),
        ]
        for (screen, name) in screens {
            let app = XCUIApplication()
            app.launchArguments += ["-HLDemo", screen, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            sleep(4)
            save(name: name, language: "iap")
            app.terminate()
        }
    }

    private func waitForValue(of element: XCUIElement, containing text: String, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate { object, _ in
            ((object as? XCUIElement)?.value as? String ?? "").contains(text)
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Prints the few things that explain a failed purchase. Only targeted
    /// queries: a full tree dump times out on a busy CI simulator.
    private func printState(of app: XCUIApplication, tile: XCUIElement) {
        print("--- purchase state ---")
        print("tile exists=\(tile.exists) enabled=\(tile.isEnabled) hittable=\(tile.isHittable) frame=\(tile.frame)")
        print("tile label=\(tile.label) value=\(tile.value as? String ?? "-")")
        let coins = app.staticTexts.matching(NSPredicate(format: "label == %@", "Coins")).firstMatch
        print("coins exists=\(coins.exists) value=\(coins.value as? String ?? "-")")
        print("alerts: \(app.alerts.count), sheets: \(app.sheets.count)")
        print("--- end ---")
    }

    /// iPadOS 26 can open apps in resizable windows. App Store screenshots
    /// need the app full screen, so switch the simulator to Full Screen Apps.
    private func ensureFullScreenApps() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        defer { settings.terminate() }
        let candidates = ["Multitasking & Gestures", "Multitasking"]
        guard let entry = candidates.lazy.map({ settings.staticTexts[$0] }).first(where: { $0.waitForExistence(timeout: 4) }) else {
            print("Multitasking settings not found; screenshots may be windowed")
            return
        }
        entry.tap()
        let fullScreen = settings.staticTexts["Full Screen Apps"]
        if fullScreen.waitForExistence(timeout: 4) {
            fullScreen.tap()
            sleep(1)
        } else {
            print("Full Screen Apps option not found; screenshots may be windowed")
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
        try? opaquePNG(screenshot.image)?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// App Store Connect rejects screenshots with an alpha channel. Redraw the
    /// screenshot into a bitmap without alpha and write that as PNG, losslessly.
    private func opaquePNG(_ image: UIImage) -> Data? {
        guard let source = image.cgImage else { return nil }
        let width = source.width, height = source.height
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        func context(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
        guard let bitmap = context(source.colorSpace ?? srgb) ?? context(srgb) else { return nil }
        bitmap.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let opaque = bitmap.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, opaque, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
