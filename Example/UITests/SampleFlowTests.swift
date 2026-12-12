import XCTest

final class SampleFlowTests: XCTestCase {
    func testConsentAndDeliveryRequireBothAcknowledgments() {
        let app = XCUIApplication()
        app.launchArguments = ["-offline-demo"]
        app.launch()
        let next = app.buttons["Continuar"]
        XCTAssertTrue(next.waitForExistence(timeout: 8))
        XCTAssertFalse(next.isEnabled)
        app.switches.element(boundBy: 0).switches.firstMatch.tap()
        XCTAssertFalse(next.isEnabled)
        app.switches.element(boundBy: 1).switches.firstMatch.tap()
        next.tap()
        let save = app.buttons["Guardar en Archivos"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(app.staticTexts["Con la tecnología de Datil"].exists)
        app.switches.element(boundBy: 0).switches.firstMatch.tap()
        app.switches.element(boundBy: 1).switches.firstMatch.tap()
        save.tap()

        let filename = "Datil-MUESTRA-" + UUID().uuidString.prefix(8)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.press(forDuration: 1.2)
        for title in ["Select All", "Seleccionar todo"] where app.menuItems[title].exists { app.menuItems[title].tap() }
        field.typeText(String(filename))
        // Files names its confirm button in the simulator's language.
        let confirm = ["Save", "Move", "Guardar", "Transferir", "Mover"].map { app.buttons[$0].firstMatch }
            .first { $0.exists }
        XCTAssertNotNil(confirm)
        confirm?.tap()
        let check = app.buttons["Comprobar la copia guardada"]
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.tap()
        let file = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", String(filename))
        ).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.tap()
        XCTAssertTrue(app.staticTexts["Copia comprobada"].waitForExistence(timeout: 10))
    }
}
