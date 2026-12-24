import XCTest

/// Uses the real app on a simulated iPhone, by looking at the screen and tapping it.
final class PhoneTests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func open(_ extra: String...) { app.launchArguments = ["-uitest"] + extra; app.launch(); XCTAssertTrue(app.buttons["Talk to AURA"].waitForExistence(timeout: 30)) }
    private func see(_ s: String, _ time: Double = 15, line: UInt = #line) { XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: time), "didn't see: \(s)", line: line) }
    private func tap(_ s: String, line: UInt = #line) { let b = app.buttons.matching(NSPredicate(format: "label == %@", s)).allElementsBoundByIndex.last ?? app.buttons[s]; XCTAssertTrue(b.waitForExistence(timeout: 15), "no button: \(s)", line: line); b.tap() }
    private func say(_ s: String) {
        // The home screen's box is still there behind the chat, so take the one a finger can reach.
        let f = app.descendants(matching: .any).matching(identifier: "ask").allElementsBoundByIndex.last { $0.isHittable }!
        f.tap(); f.typeText(s); tap("Send")
    }
    private func shot(_ name: String) { Thread.sleep(forTimeInterval: 0.8); let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    func testTalking() {
        open()
        say("Remind me to study marketing tomorrow at 9 AM"); see("Shall I save it?"); shot("chat-confirm")
        tap("Save"); see("is set for tomorrow at 9 AM")
        say("I have a meeting tomorrow at 5"); see("Is that 5 AM or 5 PM?"); shot("chat-question")
        tap("5 PM"); see("Meeting, tomorrow at 5 PM"); say("no"); see("left everything as it was")
        say("What do I have tomorrow?"); see("You have 1 item tomorrow")
        say("What is the capital of France?"); see("AI backend")
        say("Cancel study marketing"); see("This deletes it"); tap("Delete"); see("is cancelled")
    }

    func testSyncWithAnotherPhone() {
        open(); let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        say("Add typed on iPhone tomorrow"); see("Shall I save it?"); tap("Save"); see("tomorrow"); tap("Back")
        tap("Settings"); see("Morning briefing")
        func down(_ b: XCUIElement) { for _ in 0..<12 where !(b.exists && b.isHittable) { app.swipeUp(velocity: 700) }; XCTAssertTrue(b.isHittable, "can't reach \(b)") }
        down(app.buttons["New account"]); tap("New account")
        let address = app.textFields["Server address"], secret = app.secureTextFields.firstMatch
        down(address); address.tap(); address.typeText("https://localhost:8787\n"); down(secret); secret.tap(); secret.typeText("owner-token\n")
        if board.buttons["Not Now"].waitForExistence(timeout: 3) { board.buttons["Not Now"].tap() }
        down(app.buttons["Connect"]); tap("Connect"); see("TEST-RECOVERY-KEY", 45); tap("I've written it down"); see("In sync"); see("OnePlus"); shot("sync")
        tap("Sync now"); Thread.sleep(forTimeInterval: 3); tap("Back")
        // Made on Android, and renamed on Android.
        app.buttons["tab-Tasks"].tap(); see("Waits on Android"); tap("Tomorrow"); see("Renamed on Android"); shot("sync-tasks")
        // Ticked here, which makes the other phone delete it.
        tap("Today"); tap("Mark Waits on Android as done"); Thread.sleep(forTimeInterval: 6)
        app.buttons["tab-Today"].tap(); tap("Settings"); down(app.buttons["Sync now"]); tap("Sync now"); see("In sync")
        down(app.buttons["Delete the shared account"]); tap("Delete the shared account"); app.buttons["Delete the account"].firstMatch.tap()
        XCTAssertTrue(app.buttons["I have a code"].waitForExistence(timeout: 15), "still signed in")
    }

    func testScreens() {
        open("-demo"); see("Group meeting"); shot("home")
        app.buttons["tab-Tasks"].tap(); see("Sorted by time"); shot("tasks")
        tap("Mark Buy groceries as done"); XCTAssertTrue(app.buttons["Mark Buy groceries as done"].waitForNonExistence(timeout: 5))
        let s = app.textFields["search"]; s.tap(); s.typeText("library"); see("Return library books"); tap("Clear search")
        app.buttons["tab-Calendar"].tap(); see("Wed"); shot("calendar-month"); tap("Week"); shot("calendar-week"); tap("Day"); shot("calendar-day")
        app.buttons["tab-Insights"].tap(); see("Finished in the last 7 days"); shot("insights")
        app.buttons["tab-Today"].tap(); tap("Add a task"); see("New item")
        let n = app.descendants(matching: .any).matching(identifier: "name").firstMatch; n.tap(); n.typeText("Made by hand"); tap("Add start time"); shot("editor"); tap("Save")
        app.buttons["tab-Tasks"].tap(); see("Made by hand"); app.buttons["tab-Today"].tap()
        tap("Settings"); see("Morning briefing"); shot("settings"); tap("Classic"); tap("Back"); see("Next, in"); shot("home-classic")
        say("Suggest a reschedule for my overdue tasks"); see("Shall I move it?"); shot("chat-reschedule"); tap("Confirm"); see("is updated")
    }

    func testReminderRingsWithTheAppClosed() {
        open(); let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        tap("Settings"); see("Notifications")
        if app.buttons["Fix"].exists { app.buttons["Fix"].tap(); let ok = board.buttons["Allow"]; XCTAssertTrue(ok.waitForExistence(timeout: 10)); ok.tap() }
        see("lined up on this iPhone"); tap("Back")
        say("Remind me to drink water in 2 minutes"); see("Shall I save it?"); tap("Save"); see("is set for today")
        Thread.sleep(forTimeInterval: 2)
        // Closed for good: only iOS itself can show it now.
        app.terminate(); XCTAssertEqual(app.state, .notRunning)
        let note = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Drink water'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 150), "the reminder never appeared")
        let a = XCTAttachment(screenshot: board.screenshot()); a.name = "reminder"; a.lifetime = .keepAlways; add(a)
    }
}
