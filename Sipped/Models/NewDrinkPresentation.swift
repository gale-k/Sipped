import Foundation

// A presentation request captures both the initial stable brand and every brand the form may save
// into. The UUID makes repeated taps on the same widget a fresh SwiftUI sheet event.
nonisolated struct NewDrinkPresentationRequest: Identifiable, Equatable, Sendable {
  let id: UUID
  let brandID: BrandID
  let selectableBrandIDs: [BrandID]
  let initialValues: DrinkDraftInitialValues?

  init(
    id: UUID = UUID(),
    brandID: BrandID,
    selectableBrandIDs: [BrandID],
    initialValues: DrinkDraftInitialValues? = nil
  ) {
    self.id = id
    self.brandID = brandID
    self.selectableBrandIDs = selectableBrandIDs
    self.initialValues = initialValues
  }
}

// Both the Fridge action and widget handoff use this deterministic eligibility/order policy. A
// brand-scoped widget is locked to its configured identity; All Enabled exposes the in-form picker.
nonisolated enum NewDrinkBrandPolicy {
  static func eligibleBrands(in preferences: BrandPreferencesDocument) -> [BrandPreference] {
    preferences.orderedBrands.filter { $0.isEnabled && $0.hasUserManagedIdentity }
  }

  static func request(
    for scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> NewDrinkPresentationRequest? {
    let eligible = eligibleBrands(in: preferences)
    switch scope {
    case .brand(let brandID):
      guard eligible.contains(where: { $0.id == brandID }) else { return nil }
      return NewDrinkPresentationRequest(brandID: brandID, selectableBrandIDs: [brandID])
    case .allEnabled:
      guard let first = eligible.first else { return nil }
      return NewDrinkPresentationRequest(
        brandID: first.id,
        selectableBrandIDs: eligible.map(\.id)
      )
    case .allIncludingDisabled:
      return nil
    }
  }

  static func request(
    forFridgeScope scope: BrandScope,
    preferences: BrandPreferencesDocument
  ) -> NewDrinkPresentationRequest? {
    let eligible = eligibleBrands(in: preferences)
    guard let first = eligible.first else { return nil }
    let initialBrandID: BrandID
    if case .brand(let brandID) = scope,
      eligible.contains(where: { $0.id == brandID })
    {
      initialBrandID = brandID
    } else {
      initialBrandID = first.id
    }
    return NewDrinkPresentationRequest(
      brandID: initialBrandID,
      selectableBrandIDs: eligible.map(\.id)
    )
  }
}
