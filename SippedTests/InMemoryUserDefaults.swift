import Foundation

/// A test-only defaults store whose mutations stay in an instance-local volatile domain.
/// Foundation still performs typed reads and conversions, but no setter reaches CFPreferences.
/// Tests that need actual cross-process preference persistence must use a separate disk fixture.
nonisolated final class InMemoryUserDefaults: UserDefaults, @unchecked Sendable {
    let suiteName: String
    private let mutationLock = NSRecursiveLock()

    init() {
        // A unique read domain prevents falling back to the app's saved preferences. Merely
        // opening a suite does not persist it; only the volatile domain below receives writes.
        suiteName = "SippedTests.InMemory.\(UUID().uuidString)"
        super.init(suiteName: suiteName)!
        setVolatileDomain([:], forName: suiteName)
    }

    override func object(forKey defaultName: String) -> Any? {
        // Custom volatile domains are not searched automatically by Foundation. Limit lookup
        // to this fixture's domain so neither the app domain nor global defaults can leak in.
        mutationLock.lock()
        defer { mutationLock.unlock() }
        return volatileDomain(forName: suiteName)[defaultName]
            ?? volatileDomain(forName: registrationSuiteName)[defaultName]
    }

    override func register(defaults registrationDictionary: [String: Any]) {
        // Foundation's shared registration domain would couple fixtures. Keep fallbacks in
        // another unique volatile domain and merge repeated registrations like Foundation.
        mutationLock.lock()
        defer { mutationLock.unlock() }
        let values = volatileDomain(forName: registrationSuiteName)
            .merging(registrationDictionary) { _, new in new }
        setVolatileDomain(values, forName: registrationSuiteName)
    }

    override func dictionaryRepresentation() -> [String: Any] {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        return volatileDomain(forName: registrationSuiteName)
            .merging(volatileDomain(forName: suiteName)) { _, stored in stored }
    }

    private var registrationSuiteName: String { "\(suiteName).registered" }

    deinit {
        // Teardown releases only our volatile dictionaries; it never clears a disk domain.
        removeVolatileDomain(forName: suiteName)
        removeVolatileDomain(forName: registrationSuiteName)
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        // Updating the whole volatile domain preserves Foundation's normal lookup/conversion
        // behaviour. The lock makes the read-modify-write atomic for concurrent test tasks.
        mutationLock.lock()
        defer { mutationLock.unlock() }
        var values = volatileDomain(forName: suiteName)
        values[defaultName] = value
        setVolatileDomain(values, forName: suiteName)
    }

    override func removeObject(forKey defaultName: String) {
        set(nil as Any?, forKey: defaultName)
    }

    // The primitive overloads have their own Foundation implementations, so each must route
    // through our volatile setter even when the fixture is passed as a plain UserDefaults.
    override func set(_ value: Bool, forKey defaultName: String) {
        set(value as Any, forKey: defaultName)
    }

    override func set(_ value: Int, forKey defaultName: String) {
        set(value as Any, forKey: defaultName)
    }

    override func set(_ value: Float, forKey defaultName: String) {
        set(value as Any, forKey: defaultName)
    }

    override func set(_ value: Double, forKey defaultName: String) {
        set(value as Any, forKey: defaultName)
    }

    override func set(_ url: URL?, forKey defaultName: String) {
        // Match Foundation's URL representation while keeping the resulting property-list
        // value in memory. File paths expand through Foundation's inherited url(forKey:).
        if let url, url.isFileURL {
            set((url.path as NSString).abbreviatingWithTildeInPath, forKey: defaultName)
        } else {
            let data = url.map {
                try! NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: false)
            }
            set(data as Any?, forKey: defaultName)
        }
    }

    // A disk-domain operation would defeat this fixture's purpose. Fail explicitly instead
    // of silently changing real preferences or masking a test that needs disk persistence.
    override func setPersistentDomain(_ domain: [String: Any], forName domainName: String) {
        preconditionFailure("InMemoryUserDefaults does not support persistent domains.")
    }

    override func removePersistentDomain(forName domainName: String) {
        preconditionFailure("Release the in-memory fixture instead of removing a persistent domain.")
    }
}
