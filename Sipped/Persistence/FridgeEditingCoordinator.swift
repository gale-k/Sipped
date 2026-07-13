import Foundation

nonisolated enum FridgeEditingTransactionError: LocalizedError, Equatable {
  case rollbackFailed(preferencesFailure: String, layoutFailure: String)

  var errorDescription: String? {
    switch self {
    case .rollbackFailed(let preferencesFailure, let layoutFailure):
      "Sipped could not finish saving or restore the previous fridge layout. "
        + "Preferences: \(preferencesFailure) Layout recovery: \(layoutFailure) "
        + "Your previous layout remains on screen; reopen Sipped before editing again."
    }
  }
}

@MainActor
enum FridgeEditingCoordinator {
  static func commit(
    preferencesDraft: BrandPreferencesDocument,
    layoutDraft: FridgeLayoutDocument,
    expectedPreferences: BrandPreferencesDocument,
    expectedLayout: FridgeLayoutDocument,
    preferencesController: BrandPreferencesController,
    layoutController: FridgeLayoutController
  ) throws {
    // Both exact-byte CAS checks happen before either file is changed. This catches another window
    // or external editor at the safest possible boundary.
    try preferencesController.preflightCommit(expectedSource: expectedPreferences)
    try layoutController.preflightCommit(expectedSource: expectedLayout)

    let layoutChanged = layoutDraft != expectedLayout
    if layoutChanged {
      try layoutController.commit(layoutDraft, expectedSource: expectedLayout)
    }
    do {
      try preferencesController.commit(preferencesDraft, expectedSource: expectedPreferences)
    } catch {
      if layoutChanged {
        do {
          try layoutController.commit(expectedLayout, expectedSource: layoutDraft)
        } catch let rollbackError {
          // Surface the uncertain disk state and restore the known-good document in memory. This
          // prevents Home from exposing the provisional draft after Done has reported a failure.
          let transactionError = FridgeEditingTransactionError.rollbackFailed(
            preferencesFailure: error.localizedDescription,
            layoutFailure: rollbackError.localizedDescription
          )
          layoutController.enterTransactionRecoveryState(
            restoring: expectedLayout,
            detail: transactionError.localizedDescription
          )
          throw transactionError
        }
      }
      throw error
    }
  }
}
