import SwiftData
import SwiftUI

private enum FridgeHomePresentation: String {
  case fridge
  case list

  static let storageKey = "fridgeHomePresentation"
}

struct FridgeHomeView: View {
  @EnvironmentObject private var brandPreferencesController: BrandPreferencesController
  @EnvironmentObject private var fridgeLayoutController: FridgeLayoutController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Query private var cans: [Can]
  @Query private var expeditionPacks: [ExpeditionPack]
  @AppStorage(FridgeHomePresentation.storageKey) private var presentationRaw =
    FridgeHomePresentation.fridge.rawValue
  @Binding var navigationPath: [AppRoute]
  @State private var showingFridgeEditor = false
  @State private var visibleRecordOrder: [PersistentIdentifier] = []
  @State private var trackingSelectionHint: TrackingRouteSelectionHint?

  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let openLog: () -> Void
  let openRandom: () -> Void

  private var snapshot: FridgeHomeSnapshot {
    // Mapping the already-fetched records copies only three scalar fields and never touches photos,
    // relationships or bundled catalogues during ordinary Home rendering.
    FridgeHomeSnapshot.make(
      preferences: brandPreferencesController.document,
      layout: fridgeLayoutController.document,
      drinks: cans.map {
        FridgeDrinkSnapshot(brandID: $0.resolvedBrandID, status: $0.status, rating: $0.rating)
      }
    )
  }

  private var usesAccessibleList: Bool {
    presentationRaw == FridgeHomePresentation.list.rawValue || dynamicTypeSize.isAccessibilitySize
  }

  private var brandContent: AnyView {
    // The visual fridge has a deep glass/grid type while accessibility sizes use a semantic list.
    // Erasing this one interchangeable slot keeps the NavigationStack root's registered type stable
    // without hiding or prebuilding either presentation.
    if snapshot.brands.isEmpty {
      return AnyView(noVisibleBrands)
    }
    if usesAccessibleList {
      return AnyView(accessibleBrandList)
    }
    return AnyView(fridge)
  }

  var body: some View {
    NavigationStack(path: $navigationPath) {
      ZStack {
        SippedThemeBackground()
        ScrollView {
          VStack(spacing: 18) {
            homeHeader
            quickActions
            brandContent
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
      .navigationDestination(for: AppRoute.self) { route in
        // Registration returns one concrete view type. The route switch lives inside that view and
        // is therefore evaluated only after a push, rather than while the root stack first mounts.
        FridgeRouteDestinationView(
          route: route,
          navigationPath: $navigationPath,
          activeScope: activeScope,
          selectScope: selectScope,
          manageBrands: manageBrands,
          cans: cans,
          expeditionPacks: expeditionPacks,
          trackingSelectionHint: trackingSelectionHint,
          canNavigationPath: canNavigationPath,
          routeBrandIsAvailable: routeBrandIsAvailable,
          detailCans: detailCans,
          openTrackedDrink: openTrackedDrink,
          reportVisibleRecordOrder: { visibleRecordOrder = $0 }
        )
      }
      .sippedNavBarStyle()
    }
    .sheet(isPresented: $showingFridgeEditor) {
      FridgeEditView(
        preferencesController: brandPreferencesController,
        layoutController: fridgeLayoutController
      )
    }
    .sippedThemeTint()
    .sippedThemeResponsive()
  }

  private func openBrand(_ brandID: BrandID) {
    SippedHaptics.selection()
    selectScope(.brand(brandID))
  }

  private var canNavigationPath: Binding<[Can]> {
    Binding(
      get: {
        navigationPath.compactMap { route in
          guard case .drink(let brandID, let backupID) = route else { return nil }
          return uniqueTrackingRecord(
            brandID: brandID,
            backupID: backupID,
            selectionHint: trackingSelectionHint,
            in: cans
          )
        }
      },
      set: { newPath in
        trackingSelectionHint = newPath.last.map(TrackingRouteSelectionHint.init(can:))
        navigationPath.removeAll(where: \.isDrink)
        navigationPath.append(
          contentsOf: newPath.map {
            .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
          })
      }
    )
  }

  private func detailCans(for brandID: BrandID) -> [Can] {
    // Store-local ordering keeps every visible legacy duplicate individually navigable for every
    // brand without changing the durable backup IDs used by imports, expeditions and saved routes.
    return uniqueTrackingRecords(
      brandID: brandID,
      preferredPersistentIDOrder: visibleRecordOrder,
      in: cans
    )
  }

  private func openTrackedDrink(_ can: Can) {
    // The hint distinguishes duplicate legacy IDs only for this live stack. Persisted navigation
    // remains value-only and therefore continues to fail closed if identity is ambiguous.
    trackingSelectionHint = TrackingRouteSelectionHint(can: can)
    navigationPath.append(
      .drink(brandID: can.resolvedBrandID, backupID: can.backupID)
    )
  }

  private func routeBrandIsAvailable(_ brandID: BrandID) -> Bool {
    activeScope.includes(
      brandID: brandID,
      preferences: brandPreferencesController.document
    )
  }

  private var homeHeader: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Your fridge")
          .font(.largeTitle.bold())
          .foregroundStyle(SippedThemeColor.primaryText)
        Text("Pick a brand to open its collection.")
          .font(.subheadline)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      Spacer()
      if !dynamicTypeSize.isAccessibilitySize {
        // Accessibility text sizes intentionally lock to the semantically equivalent list, so a
        // control that could not visibly switch back to the fridge is not exposed to the user.
        Button {
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            presentationRaw =
              usesAccessibleList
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
        .accessibilityLabel(
          usesAccessibleList ? "Show visual fridge" : "Show accessible brand list"
        )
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
    FridgeQuickAction(
      title: "Log",
      systemImage: "plus.circle.fill",
      accessibilityLabel: "Log a drink",
      accessibilityHint: "Opens the drink logging screen",
      action: openLog
    )
    FridgeQuickAction(
      title: "Random",
      systemImage: "shuffle",
      accessibilityLabel: "Choose a random drink",
      accessibilityHint: "Selects a drink using your random selection settings",
      action: openRandom
    )
    FridgeQuickAction(title: "Edit Fridge", systemImage: "slider.horizontal.3") {
      showingFridgeEditor = true
    }
  }

  private var fridge: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(SippedThemeColor.danger).frame(width: 9, height: 9)
        Capsule().fill(SippedThemeColor.primaryText.opacity(0.20)).frame(width: 54, height: 7)
        Spacer()
        Text("SIPPED COOLER")
          .font(.caption2.weight(.black))
          .tracking(1.2)
          .foregroundStyle(SippedThemeColor.secondaryText)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 13)

      GlassEffectContainer(spacing: 14) {
        LazyVGrid(columns: fridgeColumns, spacing: 14) {
          ForEach(snapshot.brands) { summary in
            fridgeBrandButton(summary)
          }
        }
      }
      .padding(14)
      .background {
        // A static gradient suggests chilled glass without a continuously recomputed blur or
        // reflection, keeping scroll and theme updates inexpensive.
        SippedLinearGradient(
          colors: fridgeGlassGradientColors,
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      }
      .overlay(alignment: .topLeading) {
        if !effectiveReduceTransparency {
          SippedLinearGradient(
            colors: [.fridgeReflection, .fridgeReflection.opacity(0)],
            startPoint: .topLeading,
            endPoint: .bottom
          )
          .frame(width: 76)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
    }
    .background(
      SippedThemeColor.fridgeFrame, in: RoundedRectangle(cornerRadius: 28, style: .continuous)
    )
    // The glass bay is a rectangular child of the rounded cooler. Clipping the complete stack to
    // the frame shape keeps its gradient and reflection inside the lower continuous corners.
    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 28, style: .continuous)
        .stroke(SippedThemeColor.fridgeShelf, lineWidth: 2)
    }
    .shadow(color: SippedThemeColor.shadow.opacity(0.20), radius: 16, y: 8)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Brand fridge")
  }

  private var fridgeGlassGradientColors: [SippedThemeColor] {
    // Keeping the conditional outside the view-builder expression avoids rebuilding a deeply
    // nested generic type when Reduce Transparency changes.
    if effectiveReduceTransparency {
      return [.fridgeInterior, .fridgeInterior]
    }
    return [.fridgeGlass, .fridgeInterior.opacity(0.88)]
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
  }

  private func fridgeBrandButton(_ summary: FridgeBrandSummary) -> some View {
    // This small boundary keeps the fridge grid type-checkable as theme and accessibility
    // modifiers grow, while preserving the existing direct brand route.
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
    .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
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
                .foregroundStyle(SippedThemeColor.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(SippedThemeColor.secondaryText)
          }
          .padding(14)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sippedCardStyle(cornerRadius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.displayName)
        .accessibilityValue(summary.accessibilityValue)
        .accessibilityIdentifier("fridge.brand.\(summary.id.rawValue)")
        .accessibilityHint("Opens the \(summary.displayName) collection.")
      }
    }
  }

  private var noVisibleBrands: some View {
    ContentUnavailableView {
      Label("Your fridge is empty", systemImage: "refrigerator")
    } description: {
      Text(
        brandPreferencesController.document.brands.isEmpty
          ? "Create your first brand to start tracking drinks. Sipped does not add or suggest a real-world brand for you."
          : "No enabled brands are currently shown. Your saved drinks are still safe."
      )
    } actions: {
      Button(
        brandPreferencesController.document.brands.isEmpty
          ? "Create First Brand" : "Show or Add Brands"
      ) {
        if brandPreferencesController.document.brands.isEmpty {
          manageBrands()
        } else {
          showingFridgeEditor = true
        }
      }
      .buttonStyle(.borderedProminent)
    }
    .frame(maxWidth: .infinity, minHeight: 340)
    .sippedGlassCardStyle(cornerRadius: 24)
  }
}

// Keeping the destination switch behind a single concrete View prevents NavigationStack from
// expanding every destination branch while registering the root. The closures preserve Home's
// ownership of route state and duplicate-record selection without introducing another router.
private struct FridgeRouteDestinationView: View {
  let route: AppRoute
  @Binding var navigationPath: [AppRoute]
  let activeScope: BrandScope
  let selectScope: (BrandScope) -> Void
  let manageBrands: () -> Void
  let cans: [Can]
  let expeditionPacks: [ExpeditionPack]
  let trackingSelectionHint: TrackingRouteSelectionHint?
  let canNavigationPath: Binding<[Can]>
  let routeBrandIsAvailable: (BrandID) -> Bool
  let detailCans: (BrandID) -> [Can]
  let openTrackedDrink: (Can) -> Void
  let reportVisibleRecordOrder: ([PersistentIdentifier]) -> Void

  @ViewBuilder var body: some View {
    switch route {
    case .brandCollection(let brandID):
      collection(scope: .brand(brandID))
    case .allEnabledCollection:
      collection(scope: .allEnabled)
    case .wishlist(let brandID) where routeBrandIsAvailable(brandID):
      collection(scope: .brand(brandID), initialStatus: .wishlist)
    case .drink(let brandID, let backupID) where routeBrandIsAvailable(brandID):
      if let can = uniqueTrackingRecord(
        brandID: brandID,
        backupID: backupID,
        selectionHint: trackingSelectionHint,
        in: cans
      ) {
        CanDetailView(
          can: can,
          cans: detailCans(brandID),
          allCans: cans.filter { $0.resolvedBrandID == brandID },
          navigationPath: canNavigationPath,
          // Home already owns the typed stack, so a second hero transition could orphan its source.
          heroNamespace: nil
        )
      } else {
        UnsupportedAppRouteView(
          fallbackMessage: "This tracked drink is unavailable in its brand."
        )
      }
    case .catalogueDrink(let key) where routeBrandIsAvailable(key.brandID):
      CatalogueRouteDestinationView(key: key)
    case .expeditions(let brandID) where routeBrandIsAvailable(brandID):
      ExpeditionPacksView(
        brandID: brandID,
        openPack: {
          navigationPath.append(.expeditionPack(brandID: brandID, instanceID: $0.instanceID))
        },
        openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
      )
    case .expeditionPack(let brandID, let instanceID) where routeBrandIsAvailable(brandID):
      if let pack = expeditionPacks.first(where: {
        $0.instanceID == instanceID && $0.resolvedBrandID == brandID
      }) {
        ExpeditionPackDetailView(
          pack: pack,
          openCan: {
            navigationPath.append(
              .drink(brandID: $0.resolvedBrandID, backupID: $0.backupID)
            )
          },
          openLinks: { navigationPath.append(.globalDrinkLinks(brandID)) }
        )
      } else {
        UnsupportedAppRouteView(
          fallbackMessage: "This expedition pack is no longer available."
        )
      }
    case .globalDrinkLinks(let brandID) where routeBrandIsAvailable(brandID):
      GlobalDrinkLinksView(brandID: brandID)
    default:
      UnsupportedAppRouteView(fallbackMessage: "Return to the fridge and choose a brand.")
    }
  }

  private func collection(
    scope: BrandScope,
    initialStatus: CanStatus? = nil
  ) -> some View {
    BrandCollectionHostView(
      scope: scope,
      navigationPath: $navigationPath,
      activeScope: activeScope,
      selectScope: selectScope,
      manageBrands: manageBrands,
      openMonsterRecord: openTrackedDrink,
      reportMonsterVisibleRecordOrder: reportVisibleRecordOrder,
      initialStatus: initialStatus
    )
  }
}

private struct FridgeQuickAction: View {
  let title: String
  let systemImage: String
  var accessibilityLabel: String? = nil
  var accessibilityHint: String? = nil
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: systemImage)
        .font(.subheadline.weight(.semibold))
        // Let the action grow vertically instead of reducing its text below the user's chosen size.
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        // A 44-point minimum keeps every action comfortably tappable across themes and sizes.
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.vertical, 10)
    }
    .buttonStyle(.bordered)
    .accessibilityLabel(accessibilityLabel ?? title)
    .accessibilityHint(accessibilityHint ?? "Opens \(title).")
  }
}

private struct FridgeBrandCard: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.sippedAccessibilityOverride) private var accessibilityOverride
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
          .foregroundStyle(SippedThemeColor.accentText)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(summary.displayName)
          .font(isSingleBrand ? .title2.bold() : .headline)
          .foregroundStyle(SippedThemeColor.primaryText)
          // Brand names are user data, so the card must show the complete name at every text size.
          .fixedSize(horizontal: false, vertical: true)
        Text(summary.primaryCountText)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(SippedThemeColor.accentText)
      }
      HStack(spacing: 10) {
        Label("\(summary.drankCount)", systemImage: "checkmark.seal.fill")
        Label("\(summary.wishlistCount)", systemImage: "star.fill")
        if summary.unratedCount > 0 {
          Label("\(summary.unratedCount)", systemImage: "star.slash")
        }
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(SippedThemeColor.secondaryText)
    }
    .frame(maxWidth: .infinity, minHeight: isSingleBrand ? 210 : 170, alignment: .leading)
    .padding(16)
    // Reduced Transparency receives an opaque themed card; otherwise native interactive glass
    // supplies the tactile fridge-door response on every supported platform.
    .background {
      if effectiveReduceTransparency {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .fill(SippedThemeColor.elevatedCard)
      }
    }
    .glassEffect(
      effectiveReduceTransparency ? .identity : .regular.tint(accent.opacity(0.12)).interactive(),
      in: .rect(cornerRadius: 20)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(accent.opacity(0.34), lineWidth: 1)
    }
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }

  private var effectiveReduceTransparency: Bool {
    accessibilityOverride.reduceTransparency ?? reduceTransparency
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

#Preview("One brand") {
  @Previewable @State var navigationPath: [AppRoute] = []
  FridgeHomeView(
    navigationPath: $navigationPath,
    activeScope: .brand(.monsterEnergy),
    selectScope: { _ in },
    manageBrands: {},
    openLog: {},
    openRandom: {}
  )
  .environmentObject(BrandPreferencesController(document: .defaultDocument()))
  .environmentObject(
    FridgeLayoutController(document: .defaultDocument(preferences: .defaultDocument()))
  )
  .modelContainer(
    for: [
      Can.self, Tag.self, ExpeditionPack.self, ExpeditionItem.self, GlobalDrinkAssociation.self,
    ],
    inMemory: true
  )
}
