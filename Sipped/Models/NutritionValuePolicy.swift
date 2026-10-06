import Foundation

// These generous per-drink storage limits also apply to Edition defaults. They are data bounds,
// not consumption advice; nil still means inherited/missing and zero remains an explicit value.
nonisolated enum NutritionMetric: CaseIterable, Hashable, Sendable {
    case caffeine, taurine, sugar

    var range: ClosedRange<Int> {
        switch self {
        case .caffeine: 0...10_000
        case .taurine: 0...100_000
        case .sugar: 0...1_000
        }
    }

    var inputMessage: String {
        switch self {
        case .caffeine: "Enter caffeine as a whole number from 0 to 10,000mg."
        case .taurine: "Enter taurine as a whole number from 0 to 100,000mg."
        case .sugar: "Enter sugar as a whole number from 0 to 1,000g."
        }
    }

    func isValid(_ value: Int?) -> Bool {
        value.map(range.contains) ?? true
    }

    // Only an optional matching unit suffix is accepted. Unparseable, nonblank input must block
    // saving rather than silently turning a malformed override into an inherited value.
    func parsedInput(_ text: String) -> Int? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let unit = self == .sugar ? "g" : "mg"
        if value.hasSuffix(unit) { value.removeLast(unit.count) }
        return Int(value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func isValidInput(_ text: String) -> Bool {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        guard let value = parsedInput(text) else { return false }
        return isValid(value)
    }

    // Missing values retain the established known-total semantics. Any unsafe saved value makes
    // this metric unavailable, even when other rows are valid; it is never replaced by a default.
    func total(_ values: some Sequence<Int?>) -> Int? {
        var total = 0
        for case let value? in values {
            guard isValid(value), let next = NutritionTotals.add(value, to: total) else { return nil }
            total = next
        }
        return total
    }
}

nonisolated enum NutritionTotals {
    // Reporting arithmetic protects totals independently of input validation and never wraps,
    // saturates, or publishes a partial sum as if it were the complete value.
    static func add(_ value: Int, to total: Int) -> Int? {
        guard value >= 0, total >= 0 else { return nil }
        let result = total.addingReportingOverflow(value)
        return result.overflow ? nil : result.partialValue
    }

    // Unlike missing per-drink inputs, an unavailable brand subtotal poisons the combined total.
    // Aggregate values have no per-drink ceiling, but still must fit in Int without overflow.
    static func combine(_ totals: some Sequence<Int?>) -> Int? {
        var total = 0
        for value in totals {
            guard let value, let next = add(value, to: total) else { return nil }
            total = next
        }
        return total
    }
}
