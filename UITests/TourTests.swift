import XCTest

/// Walks through the app with the remote, and takes a picture at each stop.
@MainActor
final class TourTests: XCTestCase {
    private let app = XCUIApplication()
    private var remote: XCUIRemote { .shared }
    private var step = 0

    private func shot(_ name: String, after seconds: Double = 1.5) {
        Thread.sleep(forTimeInterval: seconds)
        step += 1
        let file = String(format: "/tmp/shots/tour-%02d-%@.png", step, name)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: file))
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
        print("TOUR \(step) \(name) focus:", focused.map(\.label).joined(separator: " | "))
    }

    private func press(_ button: XCUIRemote.Button, _ times: Int = 1) {
        for _ in 0..<times {
            remote.press(button)
            Thread.sleep(forTimeInterval: 0.7)
        }
    }

    func testTour() {
        continueAfterFailure = true
        app.launchEnvironment = ["PATRONTV_API": "http://127.0.0.1:9123", "PATREON_SESSION_ID": "mock-session-0123456789", "PATRONTV_TREE_FILE": "/tmp/tree.txt"]
        app.launch()
        app.launchArguments = ["-AppleLocale", "en_GB"]; app.launch()
        Thread.sleep(forTimeInterval: 14)
        // Straight down as fast as someone holding the remote, looking out for the button.
        press(.down, 2); shot("home-top", after: 1)
        for part in 1...5 { press(.down, 6); shot("home-down-\(part)", after: 0.5); print("TOUR button:", app.buttons["Show More"].exists) }
        press(.menu); press(.menu); Thread.sleep(forTimeInterval: 2)

        app.terminate(); app.launch(); Thread.sleep(forTimeInterval: 14)
        // Only videos over an hour, which leaves whole pages with nothing to show.
        press(.down); press(.right, 4); press(.select); Thread.sleep(forTimeInterval: 1); press(.down); press(.select); Thread.sleep(forTimeInterval: 1)
        press(.down, 5); press(.select); shot("over-an-hour", after: 4)
        press(.down, 5); shot("over-an-hour-down", after: 6)
        press(.down, 8); shot("over-an-hour-end", after: 6)
        print("TOUR button:", app.buttons["Show More"].exists)
    }
}
