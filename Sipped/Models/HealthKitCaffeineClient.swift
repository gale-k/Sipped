#if os(iOS)
import HealthKit
import UIKit

// Only caffeine sharing is requested. HealthKit permits access to samples the app itself saved
// without broad read permission; both reconciliation and removal are restricted to that source.
@MainActor
final class HealthKitCaffeineClient: CaffeineHealthClient {
    private let store = HKHealthStore()
    private let caffeine = HKQuantityType(.dietaryCaffeine)
    private let sourceKey = "gale-k.sipped.caffeineSource"
    private let milligrams = HKUnit.gramUnit(with: .milli)

    var isAvailable: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && HKHealthStore.isHealthDataAvailable()
    }
    var canWrite: Bool { isAvailable && store.authorizationStatus(for: caffeine) == .sharingAuthorized }

    func requestAuthorization() async throws {
        guard isAvailable else { throw CaffeineHealthError.unavailable }
        try await store.requestAuthorization(toShare: [caffeine], read: [])
        guard canWrite else { throw CaffeineHealthError.permissionDenied }
    }

    func current(drinkID: UUID) async throws -> CaffeineHealthSnapshot? {
        guard isAvailable else { throw CaffeineHealthError.unavailable }
        let samples: [HKQuantitySample] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: caffeine, predicate: predicate(drinkID: drinkID),
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: samples as? [HKQuantitySample] ?? []) }
            }
            store.execute(query)
        }
        guard let sample = samples.max(by: {
            ($0.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.int64Value ?? 0
                < ($1.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.int64Value ?? 0
        }), let version = sample.metadata?[HKMetadataKeySyncVersion] as? NSNumber else { return nil }
        let value = sample.quantity.doubleValue(for: milligrams)
        // Unit conversions can introduce a tiny floating-point remainder around a whole mg.
        guard value.isFinite, value >= 0, value <= 10_000,
              abs(value.rounded() - value) < 0.000_001 else {
            throw CaffeineHealthError.verificationFailed
        }
        return CaffeineHealthSnapshot(drinkID: drinkID, milligrams: Int(value.rounded()),
            consumedAt: sample.startDate,
            timeZoneIdentifier: sample.metadata?[HKMetadataKeyTimeZone] as? String ?? "GMT",
            source: sample.metadata?[sourceKey] as? String ?? "Previously confirmed in Sipped",
            version: version.int64Value)
    }

    func save(_ snapshot: CaffeineHealthSnapshot) async throws {
        guard canWrite else { throw CaffeineHealthError.permissionDenied }
        let sample = HKQuantitySample(type: caffeine,
            quantity: HKQuantity(unit: milligrams, doubleValue: Double(snapshot.milligrams)),
            start: snapshot.consumedAt, end: snapshot.consumedAt,
            metadata: [HKMetadataKeySyncIdentifier: snapshot.syncIdentifier,
                       HKMetadataKeySyncVersion: NSNumber(value: snapshot.version),
                       HKMetadataKeyTimeZone: snapshot.timeZoneIdentifier,
                       sourceKey: snapshot.source, HKMetadataKeyWasUserEntered: true])
        try await store.save(sample)
    }

    func remove(drinkID: UUID, throughVersion: Int64) async throws {
        guard canWrite else { throw CaffeineHealthError.permissionDenied }
        let bounded = NSCompoundPredicate(andPredicateWithSubpredicates: [
            predicate(drinkID: drinkID),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncVersion,
                                       operatorType: .lessThanOrEqualTo, value: NSNumber(value: throughVersion))
        ])
        _ = try await store.deleteObjects(of: caffeine, predicate: bounded)
    }

    private func predicate(drinkID: UUID) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                       allowedValues: [CaffeineHealthSnapshot.syncIdentifier(for: drinkID)])
        ])
    }
}
#endif
