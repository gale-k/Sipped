import Foundation
import XCTest

@testable import Sipped

final class InMemoryUserDefaultsTests: XCTestCase {
    func testTypedSettersAndReadsStayVolatileThroughUserDefaultsDependency() throws {
        let fixture = InMemoryUserDefaults()
        // Production controllers receive UserDefaults, so test dispatch through that base type.
        let defaults: UserDefaults = fixture
        let data = Data([0x01, 0x02])
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let fileURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("fixture")
        let webURL = try XCTUnwrap(URL(string: "https://example.com/fixture"))

        defaults.set("violet", forKey: "string")
        defaults.set(true, forKey: "bool")
        defaults.set(3, forKey: "int")
        defaults.set(Float(1.25), forKey: "float")
        defaults.set(2.5, forKey: "double")
        defaults.set(data, forKey: "data")
        defaults.set(date, forKey: "date")
        defaults.set(["one", "two"], forKey: "array")
        defaults.set(["name": "fixture"], forKey: "dictionary")
        defaults.set(fileURL, forKey: "fileURL")
        defaults.set(webURL, forKey: "webURL")
        // Inherited getters must retain Foundation's conversion of stored numeric strings.
        defaults.set("42", forKey: "convertedInt")

        XCTAssertEqual(defaults.string(forKey: "string"), "violet")
        XCTAssertTrue(defaults.bool(forKey: "bool"))
        XCTAssertEqual(defaults.integer(forKey: "int"), 3)
        XCTAssertEqual(defaults.float(forKey: "float"), 1.25)
        XCTAssertEqual(defaults.double(forKey: "double"), 2.5)
        XCTAssertEqual(defaults.data(forKey: "data"), data)
        XCTAssertEqual(defaults.object(forKey: "date") as? Date, date)
        XCTAssertEqual(defaults.stringArray(forKey: "array"), ["one", "two"])
        XCTAssertEqual(defaults.dictionary(forKey: "dictionary") as? [String: String], ["name": "fixture"])
        XCTAssertEqual(defaults.url(forKey: "fileURL"), fileURL)
        XCTAssertEqual(defaults.url(forKey: "webURL"), webURL)
        XCTAssertEqual(defaults.integer(forKey: "convertedInt"), 42)

        defaults.removeObject(forKey: "string")
        defaults.set(nil as Any?, forKey: "data")
        defaults.set(nil as URL?, forKey: "webURL")
        XCTAssertNil(defaults.string(forKey: "string"))
        XCTAssertNil(defaults.data(forKey: "data"))
        XCTAssertNil(defaults.url(forKey: "webURL"))
        XCTAssertTrue(fixture.persistentDomain(forName: fixture.suiteName)?.isEmpty ?? true)
    }

    @MainActor
    func testInstancesAndRegisteredFallbacksAreIsolatedFromProductionPreferences() {
        let key = AppIconSelectionController.storageKey
        let savedAppChoice = UserDefaults.standard.object(forKey: key) as? String
        let first = InMemoryUserDefaults()
        first.register(defaults: [key: "default", "registered": true])
        first.set("violet", forKey: key)

        // Creating and changing another fixture must not reset or expose the first one's values.
        let second = InMemoryUserDefaults()
        XCTAssertNil(second.object(forKey: key))
        XCTAssertNil(second.object(forKey: "registered"))
        XCTAssertEqual(first.string(forKey: key), "violet")
        second.set("berry-pink", forKey: key)
        first.removeObject(forKey: key)
        XCTAssertEqual(first.string(forKey: key), "default")
        XCTAssertEqual(second.string(forKey: key), "berry-pink")
        XCTAssertTrue(first.bool(forKey: "registered"))
        XCTAssertEqual(first.dictionaryRepresentation()[key] as? String, "default")
        XCTAssertEqual(Set(first.dictionaryRepresentation().keys), [key, "registered"])
        XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? String, savedAppChoice)
    }

    func testReleasingFixtureLeavesNoPersistentValuesOrPreferenceFile() throws {
        var fixture: InMemoryUserDefaults? = InMemoryUserDefaults()
        weak var releasedFixture = fixture
        let suiteName = try XCTUnwrap(fixture?.suiteName)
        fixture?.set("test-only", forKey: "value")
        fixture?.set(true, forKey: "bool")
        fixture = nil
        XCTAssertNil(releasedFixture)

        // A fresh real defaults reader must not recover the released fixture's volatile values.
        let reloaded = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertNil(reloaded.object(forKey: "value"))
        XCTAssertNil(reloaded.object(forKey: "bool"))
        XCTAssertTrue(reloaded.persistentDomain(forName: suiteName)?.isEmpty ?? true)
        let library = try XCTUnwrap(
            FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        )
        let plist = library.appendingPathComponent("Preferences").appendingPathComponent("\(suiteName).plist")
        XCTAssertFalse(FileManager.default.fileExists(atPath: plist.path))
    }
}
