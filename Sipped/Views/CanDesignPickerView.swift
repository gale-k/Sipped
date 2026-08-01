import SwiftUI

// This value-only contract keeps compact column decisions testable without rendering the picker.
enum CanDesignPickerLayout {
  static func compactColumnCount(isAccessibilitySize: Bool) -> Int {
    // Two accessibility columns leave room for larger labels; normal compact widths keep the
    // requested three-card rhythm that prevents short preset names being split mid-word.
    isAccessibilitySize ? 2 : 3
  }
}

// The picker owns a temporary selection so Cancel never changes the parent brand-management draft.
// Its previews use the exact same CanDesignView as Home, preventing Settings and fridge artwork from
// drifting apart as more built-in presets are added later.
struct CanDesignPickerView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  let brandName: String
  let accent: Color
  let monogram: String
  let onSave: (String, String) -> Void

  @State private var selectedRawID: String
  @State private var selectedSecondaryColourRawID: String

  init(
    brandName: String,
    accent: Color,
    monogram: String,
    selectedRawID: String?,
    selectedSecondaryColourRawID: String?,
    onSave: @escaping (String, String) -> Void
  ) {
    self.brandName = brandName
    self.accent = accent
    self.monogram = monogram
    self.onSave = onSave
    // Preserve unknown non-empty identifiers until the person explicitly chooses a replacement.
    let initialDesignRawID = if let selectedRawID, !selectedRawID.isEmpty {
      selectedRawID
    } else {
      CanDesignPreset.defaultValue.rawValue
    }
    let initialSecondaryRawID =
      if let selectedSecondaryColourRawID, !selectedSecondaryColourRawID.isEmpty {
        selectedSecondaryColourRawID
      } else {
        CanDesignSecondaryColour.defaultValue.rawValue
      }
    _selectedRawID = State(initialValue: initialDesignRawID)
    _selectedSecondaryColourRawID = State(initialValue: initialSecondaryRawID)
  }

  private var selectedPreset: CanDesignPreset {
    CanDesignPreset.resolve(selectedRawID)
  }

  private var hasUnavailableSelection: Bool {
    CanDesignPreset(rawValue: selectedRawID) == nil
  }

  private var selectedSecondaryColour: CanDesignSecondaryColour {
    CanDesignSecondaryColour.resolve(selectedSecondaryColourRawID)
  }

  private var hasUnavailableSecondaryColour: Bool {
    CanDesignSecondaryColour(rawValue: selectedSecondaryColourRawID) == nil
  }

  private var secondaryColourBinding: Binding<CanDesignSecondaryColour> {
    Binding(
      get: { selectedSecondaryColour },
      set: { selectedSecondaryColourRawID = $0.rawValue }
    )
  }

  private var columns: [GridItem] {
    if horizontalSizeClass == .compact {
      // Compact phones use a deterministic grid: three readable cards normally and two wider
      // cards when accessibility text needs room for a controlled second label line.
      let count = CanDesignPickerLayout.compactColumnCount(
        isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
      )
      return Array(repeating: GridItem(.flexible(minimum: 88), spacing: 10), count: count)
    }

    // iPad and macOS can continue expanding naturally because their content lane has enough room
    // for additional cards without forcing preset names to split in the middle of a word.
    return [GridItem(.adaptive(minimum: 110, maximum: 150), spacing: 10)]
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Live shelf preview")
              .font(.headline)
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(
              "The brand colour for \(brandName) and selected second colour update every design immediately."
            )
              .font(.subheadline)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }

          liveShelfPreview

          VStack(alignment: .leading, spacing: 8) {
            Text("Second colour")
              .font(.headline)
              .foregroundStyle(SippedThemeColor.primaryText)
            Picker("Second colour", selection: secondaryColourBinding) {
              ForEach(CanDesignSecondaryColour.allCases) { option in
                Text(option.title).tag(option)
              }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("can-design.secondary-colour")
            Text(selectedSecondaryColour.explanation)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }

          if hasUnavailableSelection {
            Label(
              "The saved design “\(selectedRawID)” is unavailable in this version. Classic is shown safely until you choose another design.",
              systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
          }

          if hasUnavailableSecondaryColour {
            Label(
              "The saved second colour “\(selectedSecondaryColourRawID)” is unavailable. White / Black is shown safely until you choose another option.",
              systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(SippedThemeColor.secondaryText)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
          }

          VStack(alignment: .leading, spacing: 4) {
            Text("Designs")
              .font(.headline)
              .foregroundStyle(SippedThemeColor.primaryText)
            Text(selectedPreset.explanation)
              .font(.caption)
              .foregroundStyle(SippedThemeColor.secondaryText)
          }

          LazyVGrid(columns: columns, spacing: 10) {
            ForEach(CanDesignPreset.allCases) { preset in
              designButton(preset)
            }
          }
        }
        // The modal still follows Sipped's shared responsive lane: it remains fluid on iPhone and
        // stops expanding at the same readable width as Settings on iPad and macOS.
        .sippedPrimaryContentLayout(topPadding: 16, bottomPadding: 16)
      }
      .sippedScreenBackground()
      .navigationTitle("Can Design")
      .sippedInlineNavigationTitle()
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            onSave(selectedRawID, selectedSecondaryColourRawID)
            dismiss()
          }
          .fontWeight(.semibold)
        }
      }
      .sippedNavBarStyle()
    }
    .frame(minWidth: 340, idealWidth: 620, minHeight: 520, idealHeight: 760)
    .sippedScreenBackground()
    .sippedThemeTint()
  }

  private var liveShelfPreview: some View {
    VStack(spacing: 0) {
      // Six samples mirror the real fridge shelf while the tighter gap preserves full can size at
      // the picker's narrowest supported iPhone content width.
      HStack(alignment: .bottom, spacing: 6) {
        previewCan(badge: "heart.fill")
        previewCan(badge: "bag.fill")
        previewCan(badge: "star.fill")
        previewCan(badge: nil)
        previewCan(badge: "checkmark")
        previewCan(badge: "bag.fill")
      }
      .frame(height: 92, alignment: .bottom)
      .padding(.horizontal, 14)
      .padding(.top, 14)

      ZStack {
        Rectangle()
          .fill(SippedThemeColor.fridgeShelf)
          .frame(height: 3)
        HStack(spacing: 10) {
          ForEach(0..<8, id: \.self) { _ in
            Capsule()
              .fill(Color.white.opacity(0.30))
              .frame(maxWidth: .infinity, maxHeight: 1)
          }
        }
        .padding(.horizontal, 10)
      }
      .frame(height: 10)
    }
    .frame(maxWidth: .infinity)
    .background {
      ZStack {
        SippedThemeColor.fridgeInterior
        accent.opacity(0.08)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .stroke(accent.opacity(0.58), lineWidth: 2)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Live preview of the \(selectedPreset.title) can design")
  }

  private func previewCan(badge: String?) -> some View {
    let height: CGFloat = 72
    return CanDesignView(
      preset: selectedPreset,
      accent: accent,
      monogram: monogram,
      secondaryColour: selectedSecondaryColour,
      badgeSystemImage: badge
    )
    .frame(width: CanDesignMetrics.width(forHeight: height), height: height)
  }

  private func designButton(_ preset: CanDesignPreset) -> some View {
    let isSelected = preset == selectedPreset

    return Button {
      selectedRawID = preset.rawValue
      SippedHaptics.selection()
    } label: {
      VStack(spacing: 9) {
        ZStack(alignment: .topTrailing) {
          CanDesignView(
            preset: preset,
            accent: accent,
            monogram: monogram,
            secondaryColour: selectedSecondaryColour,
            // A heart demonstrates the favourite override consistently across every preset card.
            badgeSystemImage: "heart.fill"
          )
          .frame(width: CanDesignMetrics.width(forHeight: 78), height: 78)

          if isSelected {
            Image(systemName: "checkmark.circle.fill")
              .font(.title3)
              .foregroundStyle(SippedThemeColor.accentText)
              .background(SippedThemeColor.card, in: Circle())
              .offset(x: 18, y: -7)
          }
        }

        Text(preset.title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(SippedThemeColor.primaryText)
          .multilineTextAlignment(.center)
          // Normal-size labels stay on one tightened line. Accessibility layouts have two wider
          // columns and may use two lines without changing the rest of the card geometry.
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
          .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.9 : 0.75)
          .allowsTightening(true)
      }
      .frame(maxWidth: .infinity, minHeight: 126)
      .padding(12)
      .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .background(
        isSelected ? SippedThemeColor.elevatedCard : SippedThemeColor.card,
        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(
            isSelected ? SippedThemeColor.accent : SippedThemeColor.secondaryText.opacity(0.18),
            lineWidth: isSelected ? 2 : 1
          )
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(preset.title) can design")
    .accessibilityValue(isSelected ? "Selected" : "Not selected")
    .accessibilityHint(preset.explanation)
    .accessibilityIdentifier("can-design.\(preset.rawValue)")
  }
}
