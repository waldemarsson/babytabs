import XCTest

/// AC1: Fresh launch local onboarding (Name -> Add Baby -> Today) and persistence across relaunch.
@MainActor
final class OnboardingUITests: LocalUITestCase {
    func testFreshLaunchOnboardingAndRelaunchPersistence() {
        let app = launch(locale: "en", mode: .reset)

        // Lands straight on Name step: zero sign-in or unreachable screen.
        let nameField = app.textFields["nameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 15), "no name screen on fresh launch")
        XCTAssertFalse(app.textFields["emailField"].exists)
        XCTAssertFalse(app.staticTexts["unreachableMessage"].exists)
        shot(app, "ac1-name")

        type("Alex", into: nameField)
        app.buttons["continueButton"].tap()

        // Auto-created household skips straight to Add Baby.
        let babyNameField = app.textFields["babyNameField"]
        XCTAssertTrue(babyNameField.waitForExistence(timeout: 15), "no add baby screen")
        type("Freja\n", into: babyNameField)
        app.buttons["swatch-peach"].tap()
        shot(app, "ac1-add-baby")

        app.buttons["addBabyButton"].tap()
        waitForHome(app, baby: "Freja")
        shot(app, "ac1-today")

        // Relaunch without reset: lands straight on Today with Freja persisted.
        app.terminate()
        let relaunched = launch(locale: nil, mode: .keepStore)
        waitForHome(relaunched, baby: "Freja")
    }
}
