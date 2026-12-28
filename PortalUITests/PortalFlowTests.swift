import CoreLocation
import XCTest

final class PortalFlowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingGreetingAndDrive() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "design"
        app.launchArguments = ["--fresh-store", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.buttons["Continua"].waitForExistence(timeout: 15))
        capture("01 - Portal", app)
        app.buttons["Continua"].tap()
        let field = app.textFields["Nome da mostrare"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the name step opens the keyboard by itself")
        if let current = field.value as? String, current != "Nome da mostrare" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText("Alex")
        capture("01a - Nome", app)
        field.typeText("\n")
        // The theme applies to Guida and stays selected after a relaunch.
        XCTAssertTrue(app.staticTexts["Chiaro o scuro?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Automatico"].isSelected)
        waitUntilReady(app.buttons["Chiaro"])
        app.buttons["Chiaro"].tap()
        XCTAssertTrue(app.buttons["Chiaro"].isSelected)
        capture("01b - Tema", app)
        app.buttons["Continua"].tap()
        XCTAssertTrue(app.staticTexts["La tua posizione"].waitForExistence(timeout: 5))
        waitUntilReady(app.buttons["Più tardi"])
        app.buttons["Più tardi"].tap()
        XCTAssertTrue(app.staticTexts["Avvisi di tratta"].waitForExistence(timeout: 5))
        // The label follows the simulator's stored notification decision.
        XCTAssertTrue(["Attiva le notifiche", "Continua", "Apri Impostazioni"].contains { app.buttons[$0].exists })
        waitUntilReady(app.buttons["Più tardi"])
        app.buttons["Più tardi"].tap()
        XCTAssertTrue(app.staticTexts["CarPlay"].waitForExistence(timeout: 5))
        // With While Using already granted by another test, the last step offers Always and a skip.
        let finish =
            app.buttons["Consenti posizione Sempre"].waitForExistence(timeout: 2)
            ? app.buttons["Più tardi"] : app.buttons["Entra in Portal"]
        waitUntilReady(finish)
        finish.tap()
        waitUntilReady(app.buttons["Avvia misura"])
        settleIcon()
        capture("02 - Guida", app)
        app.launchArguments = ["-AppleLanguages", "(it)"]
        app.terminate()
        app.launch()
        waitUntilReady(app.buttons["Avvia misura"])
        app.buttons["Impostazioni"].tap()
        reach(
            app.staticTexts["Lingua"].firstMatch.exists ? app.staticTexts["Lingua"].firstMatch : app.buttons["Rivedi l’introduzione"], app)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Chiaro")).firstMatch.exists,
            "the theme chosen in the onboarding is the one in Settings")
        reach(app.buttons["Prova una tratta simulata"], app)
        waitUntilReady(app.buttons["Prova una tratta simulata"])
        app.buttons["Prova una tratta simulata"].tap()
        let reset = app.buttons["Reset"]
        waitUntilReady(reset)
        capture("03 - Guida in tratta simulata", app)
        XCTAssertEqual(app.buttons["Termina"].frame.height, reset.frame.height, accuracy: 1)
        reset.doubleTap()
        let caption = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Media di tratta finora"))
            .firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        capture("06 - Distanza tra anello e tratta", app)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Media cruscotto dal Reset")).firstMatch
                .exists,
            "the demo shows the dashboard scale")
        app.buttons["Termina"].tap()
        app.buttons.matching(identifier: "Termina").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.navigationBars["Riepilogo"].waitForExistence(timeout: 5))
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "closedInterval").count, 1,
            "Due tocchi ravvicinati devono chiudere un solo intervallo")
        app.buttons["Indietro"].tap()
        XCTAssertTrue(app.buttons["Avvia misura"].exists)
    }

    /// The Home Screen icon changes with the theme chosen in Settings.
    @MainActor
    func testIconFollowsTheme() {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "icon"
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        app.launch()
        waitUntilReady(app.buttons["Avvia misura"])
        settleIcon()
        app.buttons["Impostazioni"].tap()
        for theme in ["Scuro", "Chiaro", "Automatico"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Aspetto")).firstMatch
            reach(row, app)
            row.tap()
            waitUntilReady(app.buttons[theme].firstMatch)
            app.buttons[theme].firstMatch.tap()
            XCTAssertTrue(iconAlert.waitForExistence(timeout: 6), "the icon did not change for \(theme)")
            iconAlert.tap()
            XCTAssertTrue(iconAlert.waitForNonExistence(timeout: 5))
            XCUIDevice.shared.press(.home)
            let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            XCTAssertTrue(home.icons["Portal"].firstMatch.waitForExistence(timeout: 5))
            sleep(1)
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "Icona \(theme)"
            picture.lifetime = .keepAlways
            add(picture)
            app.activate()
        }
    }

    @MainActor
    func testManualLocationAndRecovery() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "manual"
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        app.launch()
        let start = app.buttons["Avvia misura"]
        waitUntilReady(start)
        settleIcon()
        app.buttons["Manuale"].tap()
        start.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(
            NSPredicate(
                format: "label MATCHES[cd] %@",
                ".*(quando|mentre|while using|when using).*")
        ).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), springboard.alerts.debugDescription)
        allow.tap()
        let reset = app.buttons["Reset"]
        waitUntilReady(reset)
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 44, longitude: 11))
        defer { XCUIDevice.shared.location = nil }
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "GPS attivo")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Tratta"].exists, "Manual sections are driven by Reset")
        XCTAssertTrue(app.buttons["Segna portale di ingresso"].exists)
        reset.tap()
        app.launchArguments = ["-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        app.terminate()
        app.launch()
        waitUntilReady(reset)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Media GPS dal Reset")).firstMatch.exists)
        app.buttons["Termina"].tap()
        app.buttons.matching(identifier: "Termina").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.navigationBars["Riepilogo"].waitForExistence(timeout: 5))
        app.buttons["Indietro"].tap()
        waitUntilReady(start)
        app.buttons["Storico dei viaggi"].tap()
        XCTAssertTrue(app.navigationBars["Storico"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ancora nessun viaggio"].exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.navigationBars["Storico"].exists)
        // A swipe reveals «Elimina», also on the last drive in full light; the summary leaves the history file too.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Distanza")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.swipeLeft()
        XCTAssertTrue(app.buttons["Elimina"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Elimina"].tap()
        XCTAssertTrue(app.staticTexts["Ancora nessun viaggio"].waitForExistence(timeout: 5))
        app.buttons["Indietro"].tap()
        app.buttons["Automatica Tutor"].tap()
        start.tap()
        waitUntilReady(reset)
        XCTAssertTrue(app.staticTexts["Automatica Tutor"].exists)
        app.buttons["Termina"].tap()
        app.buttons.matching(identifier: "Termina").allElementsBoundByIndex.last?.tap()
        // «Modifica» selects summaries and deletes them after a confirmation.
        XCTAssertTrue(app.navigationBars["Riepilogo"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Indietro"].tap()
        waitUntilReady(start)
        app.buttons["Storico dei viaggi"].tap()
        app.buttons["Modifica"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " km · ")).firstMatch.tap()
        app.buttons["Elimina (1)"].tap()
        app.buttons.matching(identifier: "Elimina").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.staticTexts["Ancora nessun viaggio"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Modifica"].exists)
    }

    @MainActor private var latitude = 44.0
    /// Moves the simulated iPhone north, one fix a second.
    @MainActor
    private func drive(_ metresPerSecond: Double, seconds: Int) {
        for _ in 0..<seconds {
            latitude += metresPerSecond / 111_111
            XCUIDevice.shared.location = XCUILocation(
                location: CLLocation(
                    coordinate: .init(latitude: latitude, longitude: 11), altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                    course: 0, speed: metresPerSecond, timestamp: .now))
            sleep(1)
        }
    }

    /// While a drive is measured the calibration has a speed too, in whole km/h: 25.7 is saved as 25.
    @MainActor
    func testCalibrationWhileDriving() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "calibration"
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        drive(0, seconds: 1)
        defer { XCUIDevice.shared.location = nil }
        app.launch()
        waitUntilReady(app.buttons["Avvia misura"])
        settleIcon()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(
            NSPredicate(format: "label MATCHES[cd] %@", ".*(quando|mentre|while using|when using).*")
        ).firstMatch
        // After a reset iOS sometimes asks before the app does.
        if !allow.waitForExistence(timeout: 2) { app.buttons["Avvia misura"].tap() }
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        allow.tap()
        if !app.buttons["Reset"].waitForExistence(timeout: 3) { app.buttons["Avvia misura"].tap() }
        waitUntilReady(app.buttons["Reset"])
        app.buttons["Impostazioni"].tap()
        let calibration = app.buttons["Calibrazione tachimetro"]
        reach(calibration, app)
        calibration.tap()
        let field = app.textFields["Cruscotto in km/h"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // Typed before any speed arrives, as while waiting for GPS.
        field.typeText("30")
        drive(25.7 / 3.6, seconds: 8)
        app.buttons["Salva punto"].tap()
        XCTAssertTrue(app.staticTexts["GPS 25 → cruscotto 30 km/h"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// CarPlay connects with the car parked: the average waits for 10 km/h, and stopping before then leaves no drive behind.
    @MainActor
    func testCarPlayWaitsForTenKmh() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "carplay"
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-portal.carConnected", "YES", "-AppleLanguages", "(it)"]
        drive(0, seconds: 1)
        defer { XCUIDevice.shared.location = nil }
        app.launch()
        let start = app.buttons["Avvia misura"]
        waitUntilReady(start)
        settleIcon()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(
            NSPredicate(format: "label MATCHES[cd] %@", ".*(quando|mentre|while using|when using).*")
        ).firstMatch
        // After a reset iOS sometimes asks before the app does.
        if !allow.waitForExistence(timeout: 2) { app.buttons["Avvia misura"].tap() }
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        allow.tap()
        let waiting = app.staticTexts["Partiamo sopra i 10 km/h"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), app.debugDescription)
        drive(1.4, seconds: 6)
        XCTAssertTrue(waiting.exists, "5 km/h is not a drive yet")
        XCTAssertFalse(app.buttons["Reset"].isEnabled)
        app.buttons["Termina"].tap()
        app.buttons.matching(identifier: "Termina").allElementsBoundByIndex.last?.tap()
        waitUntilReady(start)
        XCTAssertTrue(start.isHittable)
        app.buttons["Storico dei viaggi"].tap()
        XCTAssertTrue(app.staticTexts["Ancora nessun viaggio"].waitForExistence(timeout: 5))
        app.terminate()

        app.launch()
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), app.debugDescription)
        drive(18, seconds: 10)
        XCTAssertFalse(waiting.exists, "above 10 km/h the average runs")
        XCTAssertTrue(app.buttons["Reset"].isEnabled)
        // Braking again doesn't stop it: the wait is only for the first time.
        drive(0, seconds: 4)
        XCTAssertFalse(waiting.exists)
        app.buttons["Termina"].tap()
        app.buttons.matching(identifier: "Termina").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.navigationBars["Riepilogo"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testVehicleSettingsCalibrationAndReplay() {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "garage"
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        app.launch()
        waitUntilReady(app.buttons["Impostazioni"])
        settleIcon()
        app.buttons["Impostazioni"].tap()
        let vehicles = app.buttons["Veicoli e pneumatici"]
        waitUntilReady(vehicles)
        capture("04 - Impostazioni", app)
        vehicles.tap()
        // A new install has no vehicle details; saving needs make and model.
        for (field, text) in [("Marca", "Fiat"), ("Modello", "Tipo")] {
            app.textFields[field].tap()
            app.textFields[field].typeText(text)
        }
        let tire = app.textFields["Pneumatici"]
        tire.tap()
        tire.typeText("205/55 R16")
        let diameter = app.descendants(matching: .any)["tireDiameter"]
        XCTAssertTrue(diameter.waitForExistence(timeout: 5))
        XCTAssertTrue([diameter.label, diameter.value as? String ?? ""].joined(separator: " ").contains("632"))
        app.swipeUp()
        app.buttons["Salva veicolo"].tap()
        XCTAssertFalse(app.buttons["Salva veicolo"].isEnabled, "saved: nothing left to save")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Calibrazione tachimetro"].tap()
        XCTAssertTrue(app.buttons["Salva punto"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Salva punto"].isEnabled)
        capture("05 - Calibrazione", app)
        app.navigationBars.buttons.firstMatch.tap()
        let coverage = app.buttons["Tratte e copertura"]
        reach(coverage, app)
        coverage.tap()
        let routes = app.staticTexts["recognisedRoutes"]
        XCTAssertTrue(routes.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(Int(routes.label.split(separator: " ").first ?? "") ?? 0, 100)
        let check = app.buttons.matching(NSPredicate(format: "label IN %@", ["Controlla aggiornamenti", "Stiamo controllando", "Riprova"]))
            .firstMatch
        reach(check, app)
        XCTAssertTrue(check.exists)
        capture("06 - Copertura", app)
        app.navigationBars.buttons.firstMatch.tap()
        let replay = app.buttons["Rivedi l’introduzione"]
        reach(replay, app)
        replay.tap()
        waitUntilReady(app.buttons["Continua"])
    }

    /// Words that only appear in the Italian interface.
    private static let italian = [
        "tratta", "tratte", "misura", "Misura", "Impostazioni", "Avvia", "Riepilogo", "Storico", "Veicoli", "Posizione",
        "Notifiche", "Chiudi", "Indietro", "Calibrazione", "cruscotto", "Cerchiamo", "adesso", "Pronti", "censite", "Strade",
        "della", "Permessi", "Lingua", "Fonti",
    ]
    @MainActor
    private func italianWords(_ app: XCUIApplication) -> [String] {
        let labels = (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex).map(\.label)
        return labels.filter { label in Self.italian.contains { label.range(of: "\\b\($0)\\b", options: .regularExpression) != nil } }
    }

    /// Another tyre size asks whether the tyres changed, then moves the calibration with them.
    @MainActor
    func testNewTyresMoveCalibration() {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "tyres"
        app.launchArguments = ["--fresh-store", "--sample-data", "-portal.onboarded", "YES", "-AppleLanguages", "(it)"]
        app.launch()
        waitUntilReady(app.buttons["Impostazioni"])
        settleIcon()
        app.buttons["Impostazioni"].tap()
        let note = app.staticTexts["Hai cambiato gomme: i punti di prima li abbiamo adattati alla misura di adesso."]
        func at130() -> Int {
            app.buttons["Calibrazione tachimetro"].tap()
            let cell = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "A 130 reali")).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout: 5))
            return Int(cell.label.split(separator: " ").last ?? "") ?? 0
        }
        func setTyres(_ size: String, answer: String) {
            app.navigationBars.buttons.firstMatch.tap()
            waitUntilReady(app.buttons["Veicoli e pneumatici"])
            app.buttons["Veicoli e pneumatici"].tap()
            let field = app.textFields["Pneumatici"]
            // At the end of the text, so that every character is deleted.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + size)
            app.swipeUp()
            app.buttons["Salva veicolo"].tap()
            XCTAssertTrue(app.buttons[answer].waitForExistence(timeout: 5))
            app.buttons[answer].tap()
            XCTAssertTrue(app.buttons[answer].waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Salva veicolo"].isEnabled, "saved: nothing left to save")
            app.navigationBars.buttons.firstMatch.tap()
            waitUntilReady(app.buttons["Calibrazione tachimetro"])
        }
        let first = at130()
        XCTAssertGreaterThan(first, 130)
        setTyres("235/60 R16", answer: "Sì, gomme nuove")
        XCTAssertLessThan(at130(), first - 5, "taller tyres read lower")
        reach(note, app)
        XCTAssertTrue(note.exists)
        setTyres("205/55 R16", answer: "Sì, gomme nuove")
        XCTAssertEqual(at130(), first, "back to the first tyres")
        setTyres("235/60 R16", answer: "No, ho corretto la misura")
        XCTAssertEqual(at130(), first, "a corrected size leaves the calibration alone")
        XCTAssertFalse(note.exists)
    }

    @MainActor
    func testEnglishInterface() {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "english"
        // Positive control: the detector finds Italian when the app is in Italian.
        app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
        app.launch()
        waitUntilReady(app.buttons["Avvia misura"])
        settleIcon()
        XCTAssertFalse(italianWords(app).isEmpty, "the Italian detector must see the Italian interface")
        app.terminate()

        app.launchArguments = ["-portal.onboarded", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        var seen: [String] = []
        func look(_ screen: String) { seen += italianWords(app).map { "\(screen): \($0)" } }
        let start = app.buttons["Start Measuring"]
        waitUntilReady(start)
        look("Drive, automatic")
        app.buttons["Manual"].tap()
        look("Drive, manual")
        app.buttons["Trip History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        look("History")
        app.buttons["Back"].tap()
        app.buttons["Settings"].tap()
        let coverage = app.buttons["Sections and Coverage"]
        waitUntilReady(coverage)
        look("Settings")
        for page in ["Sections and Coverage", "Vehicles and Tyres", "Speedometer Calibration", "CarPlay Start"] {
            let row = app.buttons[page]
            reach(row, app)
            row.tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
            look(page)
            app.navigationBars.buttons.firstMatch.tap()
        }
        reach(app.buttons["iPhone Permissions"], app)
        app.buttons["iPhone Permissions"].tap()
        XCTAssertTrue(app.navigationBars["iPhone Permissions"].waitForExistence(timeout: 5))
        look("Permissions")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(seen.isEmpty, "Italian text in the English interface: \(seen)")
        // «Language» opens Portal's page in the Settings app, where iOS keeps the per-app language.
        let language = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Language")).firstMatch
        reach(language, app)
        language.tap()
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 10))
        app.activate()
    }

    /// Portal speaks the iPhone's language when it has it, English otherwise.
    @MainActor
    func testLanguageOfTheDevice() {
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "language"
        for (language, start) in [("pl", "Start Measuring"), ("it", "Avvia misura"), ("ja", "計測を開始"), ("zh-Hans", "开始测量")] {
            app.launchArguments = ["--fresh-store", "-portal.onboarded", "YES", "-AppleLanguages", "(\(language))"]
            app.launch()
            XCTAssertTrue(app.buttons[start].waitForExistence(timeout: 15), language)
            app.terminate()
        }
    }

    /// README screenshots in English on sample data; runs only when TEST_RUNNER_PORTAL_SCREENSHOTS names a folder.
    @MainActor
    func testScreenshots() throws {
        guard let folder = ProcessInfo.processInfo.environment["PORTAL_SCREENSHOTS"] else {
            throw XCTSkip("Set TEST_RUNNER_PORTAL_SCREENSHOTS to a folder to capture README screenshots.")
        }
        let directory = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func shot(_ name: String) throws {
            Thread.sleep(forTimeInterval: 1.2)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: directory.appending(path: name + ".png"))
        }
        let appearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = appearance }
        XCUIDevice.shared.appearance = .dark
        let app = XCUIApplication()
        app.launchEnvironment["PORTAL_TEST_SUITE"] = "screens"
        app.launchArguments = ["--fresh-store", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 2.5)
        try shot("01-welcome")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.textFields.firstMatch.typeText("Alex\n")
        waitUntilReady(app.buttons["Automatic"])
        try shot("01b-theme")
        app.terminate()

        app.launchArguments = [
            "--fresh-store", "--sample-data", "-portal.onboarded", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB",
        ]
        app.launch()
        let start = app.buttons["Start Measuring"]
        waitUntilReady(start)
        settleIcon()
        try shot("02-drive")
        app.buttons["Trip History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        try shot("04-history")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Distance")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Summary"].waitForExistence(timeout: 5))
        try shot("05-summary")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Back"].tap()
        app.buttons["Settings"].tap()
        waitUntilReady(app.buttons["Sections and Coverage"])
        try shot("06-settings")
        app.buttons["Speedometer Calibration"].tap()
        XCTAssertTrue(app.navigationBars["Calibration"].waitForExistence(timeout: 5))
        try shot("07-calibration")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Sections and Coverage"].tap()
        XCTAssertTrue(app.staticTexts["recognisedRoutes"].waitForExistence(timeout: 5))
        try shot("08-coverage")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Vehicles and Tyres"].tap()
        XCTAssertTrue(app.navigationBars["Vehicles and Tyres"].waitForExistence(timeout: 5))
        try shot("11-vehicles")
        app.navigationBars.buttons.firstMatch.tap()
        reach(app.buttons["Try a Simulated Section"], app)
        try shot("06b-settings")
        XCUIDevice.shared.appearance = .light
        try shot("06c-settings-light")
        XCUIDevice.shared.appearance = .dark
        app.buttons["Try a Simulated Section"].tap()
        waitUntilReady(app.buttons["Reset"])
        Thread.sleep(forTimeInterval: 3)
        try shot("09-section")
        app.buttons["Reset"].tap()
        Thread.sleep(forTimeInterval: 4)
        try shot("10-reset")
    }

    /// Scrolls until the control can be tapped, down first and then back up.
    @MainActor
    private func reach(_ control: XCUIElement, _ app: XCUIApplication) {
        for step in 0..<10 where !(control.exists && control.isHittable) {
            if step < 5 { app.swipeUp() } else { app.swipeDown() }
        }
    }

    @MainActor
    private var iconAlert: XCUIElement { XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["OK"].firstMatch }

    /// An earlier run may have left another icon: its change is announced shortly after Guida appears, over any tap.
    @MainActor
    private func settleIcon() {
        guard iconAlert.waitForExistence(timeout: 3) else { return }
        iconAlert.tap()
        XCTAssertTrue(iconAlert.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func waitUntilReady(_ control: XCUIElement) {
        // iOS announces every icon change with an alert of its own.
        let icon = iconAlert
        let condition = NSPredicate { _, _ in
            if icon.exists { icon.tap() }
            return control.exists && control.isEnabled && control.isHittable
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: condition, object: nil)], timeout: 15), .completed)
    }

    @MainActor
    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
