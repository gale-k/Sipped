import SwiftUI
import SwiftData

private enum FridgeHomePresentation: String {
  case fridge
  case list

  static let storageKey = "fridgeHomePresentation"
}

struct FridgeHomeView: View {
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Query private var cans: [Can]
  @AppStorage(FridgeHomePresentation.storageKey) private var presentationRaw = FridgeHomePresentation.fridge.rawValue
  @Binding var selectedBrandID: BrandID?
  @Binding var collectionPath: [CollectionDestination]
  @State private var showingBrandSettings = false

  let openLog: () -> Void
  let openRandom: () -> Void

  private var snapshot: FridgeHomeSnapshot {
    // Mapping the already-fetched records copies only three scalar fields and never touches photos,
    // relationships or bundled catalogues during ordinary Home rendering.
    FridgeHomeSnapshot.make(
      preferences: brandPreferencesController.document,
      drinks: cans.map {
        FridgeDrinkSnapshot(brandID: $0.resolvedBrandID, status: $0.status, rating: $0.rating)
      }
    )
  }

  private var usesAccessibleList: Bool {
    presentationRaw == FridgeHomePresentation.list.rawValue || dynamicTypeSize.isAccessibilitySize
  }

  private var presentsSelectedBrand: Binding<Bool> {
    Binding(
      get: { selectedBrandID != nil },
      set: { isPresented in
        if !isPresented {
          // Native back, swipe and keyboard dismissal all clear the same stable brand selection.
          selectedBrandID = nil
          collectionPath = []
        }
      }
    )
  }

  var body: some View {
    NavigationStack(path: $collectionPath) {
      ZStack {
        SippedThemeBackground()
        ScrollView {
          VStack(spacing: 18) {
            homeHeader
            quickActions

            if snapshot.brands.isEmpty {
              noVisibleBrands
            } else if usesAccessibleList {
              accessibleBrandList
            } else {
              fridge
            }
          }
          .frame(maxWidth: 980)
          .padding(.horizontal)
          .padding(.top, 8)
          .padding(.bottom, 28)
          .frame(maxWidth: .infinity)
        }
      }
      .navigationTitle("Sipped")
      .sippedInlineNavigationTitle()
      .toolbar {
        #if os(macOS)
        ToolbarItem(placement: .principal) {
          SippedNavigationTitle(title: "Sipped")
        }
        #endif
      }
      .navigationDestination(isPresented: presentsSelectedBrand) {
        if let selectedBrandID {
          FridgeBrandCollectionView(
            brandID: selectedBrandID,
            collectionPath: $collectionPath
          )
        } else {
          // The binding and destination update in the same transaction, but an inert fallback
          // keeps transient teardown states safe during native back animations.
          EmptyView()
        }
      }
      .onChange(of: selectedBrandID) { oldValue, newValue in
        if oldValue != newValue {
          // A newly selected brand always starts at its collection root; stale drink detail routes
          // from the previous brand cannot leak across identity boundaries.
          collectionPath = []
        }
      }
      .sippedNavBarStyle()
    }
    .sheet(isPresented: $showingBrandSettings) {
      // The existing staged editor gives the Home recovery and Edit Fridge actions identical
      // Done/Cancel semantics to Settings; dismissing it cannot partially publish preferences.
      FridgeSettingsSheetContent(controller: brandPreferencesController)
      .environmentObject(fridgeLayoutController)
    }
    .tint(.monsterGreen)
    .sippedThemeResponsive()
  }

  private func openBrand(_ brandID: BrandID) {
    SippedHaptics.selection()
    collectionPath = []
    selectedBrandID = brandID
  }

  private var homeHeader: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Your fridge")
          .font(.largeTitle.bold())
          .foregroundStyle(Color.monsterPrimaryText)
        Text("Pick a brand to open its collection.")
          .font(.subheadline)
          .foregroundStyle(Color.monsterSecondaryText)
      }
      Spacer()
      if !dynamicTypeSize.isAccessibilitySize {
        // Accessibility text sizes intentionally lock to the semantically equivalent list, so a
        // control that could not visibly switch back to the fridge is not exposed to the user.
        Button {
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            presentationRaw = usesAccessibleList
              ? FridgeHomePresentation.fridge.rawValue
              : FridgeHomePresentation.list.rawValue
          }
        } label: {
          Label(
            usesAccessibleList ? "Show fridge" : "Show list",
            systemImage: usesAccessibleList ? "refrigerator.fill" : "list.bullet"
          )
          .labelStyle(.iconOnly)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(usesAccessibleList ? "Show visual fridge" : "Show accessible brand list")
        .accessibilityHint("Both layouts provide the same brand actions and summaries.")
      }
    }
  }

  private var quickActions: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        // Accessibility sizes reflow instead of shrinking labels, preserving the same logical order
        // and full text exposed by the ordinary horizontal magnet row.
        VStack(spacing: 8) {
          quickActionButtons
        }
      } else {
        HStack(spacing: 10) {
          quickActionButtons
        }
      }
    }
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private var quickActionButtons: some View {
    FridgeQuickAction(title: "Log", systemImage: "plus.circle.fill", action: openLog)
    FridgeQuickAction(title: "Random", systemImage: "shuffle", action: openRandom)
    FridgeQuickAction(title: "Edit Fridge", systemImage: "slider.horizontal.3") {
      showingBrandSettings = true
    }
  }

  private var fridge: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(Color.statRed).frame(width: 9, height: 9)
        Capsule().fill(Color.monsterPrimaryText.opacity(0.20)).frame(width: 54, height: 7)
        Spacer()
        Text("SIPPED COOLER")
          .font(.caption2.weight(.black))
          .tracking(1.2)
          .foregroundStyle(Color.monsterSecondaryText)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 13)

      GlassEffectContainer(spacing: 14) {
        LazyVGrid(columns: fridgeColumns, spacing: 14) {
          ForEach(snapshot.brands) { summary in
            Button {
              openBrand(summary.id)
            } label: {
              FridgeBrandCard(summary: summary, isSingleBrand: snapshot.brands.count == 1)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary.displayName)
            .accessibilityValue(summary.accessibilityValue)
            .accessibilityHint("Opens the \(summary.displayName) collection.")
          }
        }
      }
      .padding(14)
      .background {
        // A static gradient suggests chilled glass without a continuously recomputed blur or
        // reflection, keeping scroll and theme updates inexpensive.
        LinearGradient(
          colors: [Color.monsterCard.opacity(0.76), Color.monsterCardElevated.opacity(0.48)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      }
      .overlay(alignment: .topLeading) {
        LinearGradient(
          colors: [.white.opacity(0.17), .clear],
          startPoint: .topLeading,
          endPoint: .bottom
        )
        .frame(width: 76)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }
    .background(Color.monsterCardElevated, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .stroke(Color.monsterSurfaceStrokeStrong, lineWidth: 2)
    }
    .shadow(color: Color.monsterShadow.opacity(0.20), radius: 16, y: 8)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Brand fridge")
  }

  private var fridgeColumns: [GridItem] {
    if snapshot.brands.count == 1 {
      // A single brand receives a complete full-width bay instead of leaving an empty-looking slot.
      return [GridItem(.flexible())]
    }
    return [GridItem(.adaptive(minimum: 152, maximum: 310), spacing: 14)]
  }

  private var accessibleBrandList: some View {
    LazyVStack(spacing: 10) {
      ForEach(snapshot.brands) { summary in
        Button {
          openBrand(summary.id)
        } label: {
          HStack(spacing: 14) {
            FridgeBrandMonogram(summary: summary, size: 46)
            VStack(alignment: .leading, spacing: 4) {
              Text(summary.displayName).font(.headline)
              Text(summary.accessibilityValue)
                .font(.subheadline)
                .foregroundStyle(Color.monsterSecondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(Color.monsterSecondaryText)
          }
          .padding(14)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sippedCardStyle(cornerRadius: 16)
        .accessibilityHint("Opens the \(summary.displayName) collection.")
      }
    }
  }

  private var noVisibleBrands: some View {
    ContentUnavailableView {
      Label("Your fridge is empty", systemImage: "refrigerator")
    } description: {
      Text("No enabled brands are currently shown. Your saved drinks are still safe.")
    } actions: {
      Button("Show or Add Brands") {
        showingBrandSettings = true
      }
      .buttonStyle(.borderedProminent)
    }
    .frame(maxWidth: .infinity, minHeight: 340)
    .sippedGlassCardStyle(cornerRadius: 24)
  }
}

private struct FridgeQuickAction: View {
  let title: String
  let systemImage: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
    .buttonStyle(.bordered)
    .accessibilityHint("Opens \(title).")
  }
}

// Footprint queries are isolated to the presented editor. The always-visible Home subtree therefore
// does not observe tags or expedition rows merely because it offers an Edit Fridge magnet.
private struct FridgeSettingsSheetContent: View {
  @Query private var cans: [Can]
  @Query private var tags: [Tag]
  @Query private var expeditionPacks: [ExpeditionPack]
  @Query private var expeditionItems: [ExpeditionItem]
  @Query private var expeditionAssociations: [GlobalDrinkAssociation]
  @ObservedObject var controller: BrandPreferencesController

  private var footprints: [BrandID: BrandDataFootprint] {
    BrandDataFootprint.makeIndex(
      cans: cans,
      tags: tags,
      expeditionPacks: expeditionPacks,
      expeditionItems: expeditionItems,
      associations: expeditionAssociations
    )
  }

  var body: some View {
    BrandsAndFridgeSettingsView(controller: controller, footprints: footprints)
  }
}

private struct FridgeBrandCard: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  let summary: FridgeBrandSummary
  let isSingleBrand: Bool

  private var accent: Color {
    Color(sippedHex: summary.accentHex) ?? .gray
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top) {
        FridgeBrandMonogram(summary: summary, size: isSingleBrand ? 68 : 54)
        Spacer()
        Image(systemName: "chevron.right.circle.fill")
          .font(.title3)
          .foregroundStyle(accent)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(summary.displayName)
          .font(isSingleBrand ? .title2.bold() : .headline)
          .foregroundStyle(Color.monsterPrimaryText)
          .lineLimit(2)
        Text(summary.primaryCountText)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(accent)
      }
      HStack(spacing: 10) {
        Label("\(summary.drankCount)", systemImage: "checkmark.seal.fill")
        Label("\(summary.wishlistCount)", systemImage: "star.fill")
        if summary.unratedCount > 0 {
          Label("\(summary.unratedCount)", systemImage: "star.slash")
        }
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(Color.monsterSecondaryText)
    }
    .frame(maxWidth: .infinity, minHeight: isSingleBrand ? 210 : 170, alignment: .leading)
    .padding(16)
    // Reduced Transparency receives an opaque themed card; otherwise native interactive glass
    // supplies the tactile fridge-door response on every supported platform.
    .background {
      if reduceTransparency {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(Color.monsterCardElevated)
      }
    }
    .glassEffect(
      reduceTransparency ? .identity : .regular.tint(accent.opacity(0.12)).interactive(),
      in: .rect(cornerRadius: 20)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(accent.opacity(0.34), lineWidth: 1)
    }
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }
}

private struct FridgeBrandMonogram: View {
  let summary: FridgeBrandSummary
  let size: CGFloat

  private var accent: Color {
    Color(sippedHex: summary.accentHex) ?? .gray
  }

  var body: some View {
    ZStack {
      // Original Sipped-owned geometry provides a recognisable can silhouette without copying a
      // manufacturer's logo, product artwork or trade dress.
      RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        .fill(accent.gradient)
      Capsule()
        .fill(.white.opacity(0.42))
        .frame(width: size * 0.34, height: 3)
        .offset(y: -size * 0.34)
      Text(summary.monogram)
        .font(.system(size: size * 0.40, weight: .black, design: .rounded))
        .foregroundStyle(.white)
    }
    .frame(width: size * 0.68, height: size)
    .shadow(color: accent.opacity(0.24), radius: 6, y: 3)
    .accessibilityHidden(true)
  }
}

// #43 will overlay bundled catalogue definitions onto this screen. For #40 it deliberately shows
// only existing tracking records, proving that brand navigation works without loading a catalogue.
private struct FridgeBrandCollectionView: View {
  let brandID: BrandID
  @Binding var collectionPath: [CollectionDestination]

  var body: some View {
    Group {
      if brandID == .monsterEnergy {
        // Monster remains the user-managed legacy catalogue. Reusing the complete collection view
        // preserves every existing tool while Home becomes the new first tab.
        CollectionView(
          navigationPath: $collectionPath,
          embedsNavigationStack: false
        )
      } else {
        ScopedFridgeBrandCollectionView(brandID: brandID)
      }
    }
  }
}

// Keeping this query below the non-Monster branch avoids observing the complete store twice when
// Monster opens the existing CollectionView, which already owns its own SwiftData query. Cards are
// intentionally read-only until #43 supplies a fully scoped catalogue/detail route.
private struct ScopedFridgeBrandCollectionView: View {
  @Query private var allCans: [Can]
  let brandID: BrandID

  private var definition: BrandDefinition? {
    BrandRegistry.supported.definition(for: brandID)
  }

  private var brandCans: [Can] {
    allCans.filter { $0.brandIDRaw == brandID.rawValue }
  }

  private var columns: [GridItem] {
    [GridItem(.adaptive(minimum: 150), spacing: 14)]
  }

  var body: some View {
    ZStack {
      SippedThemeBackground()
      ScrollView {
        if brandCans.isEmpty {
          ContentUnavailableView {
            Label("No tracked drinks", systemImage: "refrigerator")
          } description: {
            Text("This brand is ready. Drinks you track will appear here without creating placeholder records.")
          }
          .frame(minHeight: 420)
        } else {
          LazyVGrid(columns: columns, spacing: 16) {
            ForEach(brandCans) { can in
              CanGridItem(can: can)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Tracked record. Brand detail navigation arrives with scoped collections.")
            }
          }
          .padding()
        }
      }
    }
    .navigationTitle(definition?.terminology?.collectionTitle ?? "Brand collection")
    .sippedInlineNavigationTitle()
    .sippedNavBarStyle()
  }
}

#Preview("One brand") {
  @Previewable @State var selectedBrandID: BrandID?
  @Previewable @State var collectionPath: [CollectionDestination] = []
  FridgeHomeView(
    selectedBrandID: $selectedBrandID,
    collectionPath: $collectionPath,
    openLog: {},
    openRandom: {}
  )
    .environmentObject(BrandPreferencesController(document: .defaultDocument()))
    .environmentObject(FridgeLayoutController(document: .defaultDocument(preferences: .defaultDocument())))
    .modelContainer(
      for: [Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self],
      inMemory: true
    )
}
