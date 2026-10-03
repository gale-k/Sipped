import SwiftUI

// This review mirrors the established backup preview's explicit-cancel/explicit-confirm structure
// while using immutable V4 sync IDs for the actual copy. Duplicate backup IDs are informational and
// can never cause one local can to overwrite a distinct cloud can.
struct SippedAdditionalLocalDataReviewView: View {
  let review: SippedAdditionalLocalDataReview
  let isImporting: Bool
  let cancel: () -> Void
  let confirm: (Bool) -> Void

  @State private var replacesPortablePreferences = false

  init(
    review: SippedAdditionalLocalDataReview,
    isImporting: Bool,
    cancel: @escaping () -> Void,
    confirm: @escaping (Bool) -> Void
  ) {
    self.review = review
    self.isImporting = isImporting
    self.cancel = cancel
    self.confirm = confirm
    // A terminated approved import must resume the exact portable choice the user already made.
    _replacesPortablePreferences = State(
      initialValue: review.replacesPortablePreferencesOnResume
    )
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          VStack(alignment: .leading, spacing: 8) {
            Label("Separate local data found", systemImage: "externaldrive.badge.exclamationmark")
              .font(.title3.weight(.bold))
            Text("Sipped restored the private iCloud copy first. These preserved local records remain held back until you choose whether to add them.")
              .font(.subheadline)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          .padding(SippedPrimaryContentLayout.cardPadding)
          .sippedPrimaryCardStyle()

          LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 12
          ) {
            BackupRestorePreviewMetric(label: "Cans", value: review.canCount)
            BackupRestorePreviewMetric(label: "Tags", value: review.tagCount)
            BackupRestorePreviewMetric(
              label: "Expedition packs",
              value: review.expeditionPackCount
            )
            BackupRestorePreviewMetric(
              label: "Expedition items",
              value: review.expeditionItemCount
            )
            BackupRestorePreviewMetric(label: "Links", value: review.associationCount)
            BackupRestorePreviewMetric(
              label: "Drink families",
              value: review.drinkFamilyCount
            )
            BackupRestorePreviewMetric(
              label: "Packaging variants",
              value: review.packagingVariantCount
            )
            BackupRestorePreviewMetric(
              label: "Variant links",
              value: review.packagingLinkCount
            )
            BackupRestorePreviewMetric(
              label: "Photo attachments",
              value: review.photoAttachmentCount
            )
            BackupRestorePreviewMetric(
              label: "Voice notes",
              value: review.voiceNoteCount
            )
            BackupRestorePreviewMetric(
              label: "Smart Shelf changes",
              value: review.smartShelfCount
            )
            BackupRestorePreviewMetric(
              label: "Portable preferences",
              value: review.portablePreferenceCount
            )
            BackupRestorePreviewMetric(
              label: "Duplicate backup IDs",
              value: review.duplicateBackupIDCount
            )
            BackupRestorePreviewMetric(
              label: "Stable-ID conflicts",
              value: review.overlappingSyncIDCount
            )
          }

          if review.duplicateBackupIDCount > 0 {
            Label(
              "Matching backup IDs remain separate records. Adoption uses immutable sync IDs instead.",
              systemImage: "checkmark.shield.fill"
            )
            .font(.footnote)
            .foregroundStyle(SippedThemeColor.secondaryText)
          }

          if review.overlappingSyncIDCount > 0 {
            Label(
              review.resumesInterruptedImport
                ? "\(review.overlappingSyncIDCount) exact records were already written by the approved import. Sipped can safely resume the remaining work."
                : "\(review.overlappingSyncIDCount) content identities already exist in both copies. Those records will stay in the preserved local copy rather than overwrite iCloud.",
              systemImage:
                review.resumesInterruptedImport
                  ? "arrow.clockwise.circle.fill"
                  : "exclamationmark.triangle.fill"
            )
            .font(.footnote.weight(.semibold))
            .foregroundStyle(
              review.resumesInterruptedImport
                ? SippedThemeColor.secondaryText
                : SippedThemeColor.dangerText
            )
          }

          if review.portablePreferenceCount > 0 {
            Toggle(
              "Replace iCloud portable preferences with this device’s choices",
              isOn: $replacesPortablePreferences
            )
            // The original explicit choice is durable once a reviewed import begins. A retry may
            // complete it, but cannot silently change its scope.
            .disabled(isImporting || review.resumesInterruptedImport)
            Text(
              "\(review.portableConflictCount) preference identities already exist in iCloud. This choice affects themes, fridge layout and other portable settings only; device navigation and notifications stay local."
            )
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
          }

          if review.smartShelfCount > 0 {
            Text("Applying these choices adds the listed Smart Shelf changes using their saved identities. Unavailable tags or brands remain visible for review in the shelf.")
              .font(.footnote)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }

          if let safetyBackupURL = review.safetyBackupURL {
            ShareLink(item: safetyBackupURL) {
              Label("Save Local Safety Backup", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
          }
        }
        .sippedPrimaryContentLayout(topPadding: 24, bottomPadding: 24)
      }
      .sippedScreenBackground()
      .navigationTitle("Review Local Data")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", action: cancel)
            .disabled(isImporting)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(isImporting ? "Applying…" : confirmationTitle) {
            confirm(replacesPortablePreferences)
          }
          .disabled(isImporting)
        }
      }
    }
  }

  private var confirmationTitle: String {
    if review.canAddDistinctContent || review.smartShelfCount > 0 || replacesPortablePreferences {
      return "Apply Reviewed Choices"
    }
    return "Keep iCloud Copy"
  }
}
