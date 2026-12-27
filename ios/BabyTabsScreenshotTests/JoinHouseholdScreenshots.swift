import UIKit
import XCTest

/// SWF-198: joining a household, from setup, on Today and in Settings › Caregivers. The states are made up
/// (`-babytabs-sync-status`, `-babytabs-join`): a simulator has no iCloud.
@MainActor
final class JoinHouseholdScreenshots: LocalUITestCase {
    private func open(
        _ status: String, join: String? = nil, _ locale: String, night: Bool = false, name: Bool = true,
        mode: LaunchMode = .reset
    ) -> XCUIApplication {
        launch(
            locale: locale, mode: mode, sync: true,
            extraArguments: ["-babytabs-sync-status", status, "-babytabs-night-mode", night ? "YES" : "NO"]
                + (join.map { ["-babytabs-join", $0] } ?? [])
                + (name && mode == .reset ? ["-babytabs-caregiver-name", "Alex"] : []))
    }

    private func wait(_ app: XCUIApplication, _ id: String) {
        XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 15), "no \(id)")
    }

    func testChoiceAndJoinEnglish() { choiceAndJoin("en") }
    func testChoiceAndJoinSwedish() { choiceAndJoin("sv") }

    private func choiceAndJoin(_ locale: String) {
        // Empty, it would disable the paste button.
        UIPasteboard.general.string = "https://www.icloud.com/share/0abc#BabyTabs"
        for night in [false, true] {
            let name = night ? "night-\(locale)" : locale
            var app = open("available", locale, night: night)
            wait(app, "chooseJoinButton")
            shot(app, "ac1-choice-\(name)")
            app.buttons["chooseJoinButton"].tap()
            wait(app, "pasteInviteButton")
            shot(app, "ac6-join-\(name)")
            app.terminate()
            guard !night else { continue }
            app = open("noAccount", locale)
            app.buttons["chooseJoinButton"].tap()
            wait(app, "joinUnavailable")
            XCTAssertFalse(app.buttons["pasteInviteButton"].exists, "\(locale): paste without iCloud")
            shot(app, "ac8-join-no-icloud-\(locale)")
            app.terminate()
        }
    }

    /// AC4: the wait ends after 10 seconds.
    func testChecking() {
        let app = open("checking", "sv")
        let start = app.buttons["chooseStartButton"]
        XCTAssertTrue(start.waitForExistence(timeout: 15), "no choice")
        XCTAssertFalse(start.isEnabled, "start doesn't wait for iCloud")
        shot(app, "ac4-choice-checking-sv")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        waitForExpectations(timeout: 12)
    }

    /// AC7: the paste button takes text without asking for permission.
    func testPaste() {
        for (text, id) in [
            ("no link here", "ac12-pasted-not-an-invite"),
            ("Join: https://www.icloud.com/share/0abc#BabyTabs", "ac12-pasted-other"),
        ] {
            UIPasteboard.general.string = text
            let app = open("available", "en")
            app.buttons["chooseJoinButton"].tap()
            wait(app, "pasteInviteButton")
            app.buttons["pasteInviteButton"].firstMatch.tap()
            wait(app, "joinFailureReason")
            XCTAssertEqual(
                app.staticTexts["joinFailureReason"].label,
                text.contains("https") ? "Something went wrong" : "That isn't a BabyTabs invite link.")
            XCTAssertEqual(app.buttons["retryJoinButton"].exists, text.contains("https"), "Try again")
            shot(app, "\(id)-en")
            goBack(app)
            wait(app, "chooseStartButton")
            app.terminate()
        }
    }

    func testJoiningInSetup() {
        for locale in ["en", "sv"] {
            var app = open("available", join: "joining", locale, name: false)
            wait(app, "nameField")
            shot(app, "ac10-name-joining-\(locale)")
            type("Alex", into: app.textFields["nameField"])
            app.buttons["continueButton"].tap()
            wait(app, "joiningHousehold")
            shot(app, "ac9-joining-\(locale)")
            app.terminate()
            for failure in ["connection", "inviteUnusable"] {
                app = open("available", join: failure, locale)
                wait(app, "joinFailureReason")
                XCTAssertEqual(app.buttons["retryJoinButton"].exists, failure == "connection", failure)
                shot(app, "ac12-\(failure)-\(locale)")
                app.terminate()
            }
        }
    }

    func testStripOnToday() {
        for locale in ["en", "sv"] {
            for (state, id) in [
                ("joining", "joiningStrip"), ("connection", "joinFailed"), ("ownInvite", "joinFailed"),
                ("question", "shareSwitch"),
            ] {
                let app = open("otherHousehold", join: state, locale, mode: .seedSample)
                wait(app, id)
                shot(app, "ac11-strip-\(state)-\(locale)")
                if state == "joining" {
                    XCTAssertTrue(app.buttons["accountButton"].isHittable, "\(locale): the strip covers the header")
                    openCaregivers(app)
                    shot(app, "ac11-strip-settings-\(locale)")
                }
                if state == "question" {
                    app.buttons["confirmShareSwitchButton"].tap()
                    waitForHome(app, baby: "Elsa")
                }
                app.terminate()
            }
        }
    }

    /// AC11: joining fails while a sheet is open.
    func testStripOutlivesASheet() {
        let app = open("available", join: "failsSoon", "en", mode: .seedSample)
        wait(app, "joiningStrip")
        app.buttons["quickAction-feed"].tap()
        wait(app, "logSheet")
        XCTAssertFalse(app.descendants(matching: .any)["joinFailed"].exists, "failed before the sheet opened")
        shot(app, "ac11-sheet-step1-open-en")
        // The strip is in the tree under the sheet once it has failed.
        wait(app, "joinFailed")
        XCTAssertTrue(app.descendants(matching: .any)["logSheet"].exists, "the sheet closed")
        dismissSheet(app)
        let strip = app.descendants(matching: .any)["joinFailed"]
        expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: strip)
        waitForExpectations(timeout: 10)
        shot(app, "ac11-sheet-step2-closed-en")
        app.buttons["closeJoinFailed"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: strip)
        waitForExpectations(timeout: 10)
    }

    /// AC5: the last baby removed.
    func testJoinInstead() {
        let app = open("available", "sv", mode: .seedEmptyBaby)
        waitForHome(app)
        openSettings(app)
        app.buttons["babyCard-Freja"].tap()
        let remove = app.buttons["removeBabyButton"]
        scrollTo(remove, in: app)
        remove.tap()
        app.alerts.buttons["confirmRemoveBabyButton"].firstMatch.tap()
        wait(app, "joinInsteadButton")
        shot(app, "ac5-add-baby-join-instead-sv")
        app.buttons["joinInsteadButton"].tap()
        wait(app, "pasteInviteButton")
    }

    /// AC16–AC19: the other household, there and back, and the own one deleted.
    func testCaregivers() {
        for locale in ["en", "sv"] {
            let app = open("otherHousehold", locale, mode: .seedSample)
            waitForHome(app)
            openCaregivers(app)
            shot(app, "ac17-caregivers-own-\(locale)")
            app.buttons["joinHouseholdRow"].tap()
            wait(app, "pasteInviteButton")
            goBack(app)
            app.buttons["otherHouseholdRow"].tap()
            waitForHome(app, baby: "Elsa")
            shot(app, "ac17-today-switched-\(locale)")
            openCaregivers(app)
            XCTAssertFalse(app.buttons["joinHouseholdRow"].exists, "\(locale): Join in someone else's household")
            shot(app, "ac17-caregivers-shared-\(locale)")
            app.buttons["otherHouseholdRow"].tap()
            waitForHome(app, baby: "Freja")
            openCaregivers(app)
            let delete = app.buttons["deleteHouseholdButton"]
            scrollTo(delete, in: app)
            delete.tap()
            app.alerts.buttons["confirmDeleteHouseholdButton"].firstMatch.tap()
            waitForHome(app, baby: "Elsa")
            app.terminate()
        }
    }

    private func openCaregivers(_ app: XCUIApplication) {
        openSettings(app)
        app.buttons["settingsCaregiversRow"].tap()
        wait(app, "syncStatusRow")
    }
}
