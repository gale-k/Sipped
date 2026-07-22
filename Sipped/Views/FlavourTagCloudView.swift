import SwiftUI
import SwiftData

struct FlavourTagCloudView: View {
    let items: [FlavourTagCloudItem]
    let emptyMessage: String
    var selectedTagName: String?
    var displayStyle: FlavourTagCloudDisplayStyle = .chips
    var maxItems: Int = 28
    var onSelect: (FlavourTagCloudItem) -> Void

    private var visibleItems: [FlavourTagCloudItem] {
        Array(items.prefix(maxItems))
    }

    var body: some View {
        if visibleItems.isEmpty {
            FlavourTagCloudEmptyState(message: emptyMessage)
        } else {
            switch displayStyle {
            case .chips:
                FlavourTagChipCloud(
                    items: visibleItems,
                    selectedTagName: selectedTagName,
                    onSelect: onSelect
                )
            case .wordCloud:
                FlavourFloatingWordCloud(
                    items: visibleItems,
                    selectedTagName: selectedTagName,
                    onSelect: onSelect
                )
            }
        }
    }
}

private struct FlavourTagChipCloud: View {
    let items: [FlavourTagCloudItem]
    let selectedTagName: String?
    let onSelect: (FlavourTagCloudItem) -> Void

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                FlavourTagCloudChip(
                    item: item,
                    rank: index,
                    isSelected: selectedTagName == item.name,
                    action: { onSelect(item) }
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

private struct FlavourTagCloudChip: View {
    let item: FlavourTagCloudItem
    let rank: Int
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var currentColorScheme
    @State private var isPressed = false
    #if os(macOS)
    @State private var isHovered = false
    #endif

    private var scale: CGFloat {
        #if os(macOS)
        return isHovered ? 1.03 : 1.0
        #else
        return isPressed ? 0.97 : 1.0
        #endif
    }

    private var fontSize: CGFloat {
        // Prominence is relative to the currently visible data, capped so one flavour cannot overwhelm the card.
        13 + CGFloat(item.prominence) * 5
    }

    private var horizontalPadding: CGFloat {
        10 + CGFloat(item.prominence) * 3
    }

    private var verticalPadding: CGFloat {
        6 + CGFloat(item.prominence) * 2
    }

    private var semanticColor: Color {
        // Chips use the same flavour-aware palette as the floating word cloud so both modes read consistently.
        FlavourSemanticColor.color(
            for: item.name,
            rank: rank,
            prominence: item.prominence,
            colorScheme: currentColorScheme
        )
    }

    private var chipForeground: AnyShapeStyle {
        isSelected ? AnyShapeStyle(SippedThemeColor.onAccent) : AnyShapeStyle(semanticColor)
    }

    private var countForeground: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(SippedThemeColor.onAccent.opacity(0.88)) }
        // Counts stay quieter than the flavour name so the colour cue belongs to the tag itself.
        return AnyShapeStyle(semanticColor.opacity(0.68))
    }

    var body: some View {
        Button {
            SippedHaptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                Text(item.name)
                    .font(.system(size: fontSize, weight: item.prominence > 0.58 || isSelected ? .bold : .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Text("\(item.count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(countForeground)
            }
            .foregroundStyle(chipForeground)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(chipBackground, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(chipBorder, lineWidth: isSelected ? 1.6 : 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .scaleEffect(scale)
        .opacity(item.prominence < 0.18 && !isSelected ? 0.78 : 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isPressed)
        #if os(macOS)
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isHovered)
        .onHover { isHovered = $0 }
        #else
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        #endif
        .accessibilityLabel("\(item.name), \(item.count) drink\(item.count == 1 ? "" : "s")")
    }

    private var chipBackground: some ShapeStyle {
        if isSelected {
            return AnyShapeStyle(semanticColor.gradient)
        }
        return AnyShapeStyle(semanticColor.opacity(0.10 + item.prominence * 0.12))
    }

    private var chipBorder: Color {
        isSelected ? semanticColor.opacity(0.88) : semanticColor.opacity(0.34)
    }
}

private struct FlavourFloatingWordCloud: View {
    let items: [FlavourTagCloudItem]
    let selectedTagName: String?
    let onSelect: (FlavourTagCloudItem) -> Void

    var body: some View {
        GeometryReader { proxy in
            let layout = ClassicWordCloudLayout.makePlacements(
                for: items,
                in: proxy.size
            )

            ZStack {
                ForEach(layout) { placement in
                    FlavourTagCloudWord(
                        item: placement.item,
                        placement: placement,
                        isSelected: selectedTagName == placement.item.name,
                        action: { onSelect(placement.item) }
                    )
                    .position(placement.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 230, idealHeight: 270, maxHeight: 340)
        .accessibilityElement(children: .contain)
    }
}

private struct ClassicWordCloudLayout {
    static func makePlacements(
        for items: [FlavourTagCloudItem],
        in size: CGSize
    ) -> [ClassicWordCloudPlacement] {
        guard size.width > 0, size.height > 0 else { return [] }

        var placedRects: [CGRect] = []
        var placements: [ClassicWordCloudPlacement] = []
        let rankedItems = Array(items.prefix(42))

        for (index, item) in rankedItems.enumerated() {
            let fontSize = Self.fontSize(for: item, rank: index)
            let rotation = Self.rotation(for: item, rank: index)
            let wordSize = Self.estimatedSize(for: item.name, fontSize: fontSize, rotation: rotation)

            guard wordSize.width < size.width * 0.98, wordSize.height < size.height * 0.98 else { continue }

            if let rect = Self.findRect(
                for: wordSize,
                rank: index,
                in: size,
                occupiedRects: placedRects
            ) {
                placedRects.append(rect.insetBy(dx: -3, dy: -3))
                placements.append(
                    ClassicWordCloudPlacement(
                        item: item,
                        rank: index,
                        fontSize: fontSize,
                        rotation: rotation,
                        center: CGPoint(x: rect.midX, y: rect.midY)
                    )
                )
            }
        }

        return placements
    }

    private static func fontSize(for item: FlavourTagCloudItem, rank: Int) -> CGFloat {
        // Classic word clouds need a bigger spread than chip labels, but the top word still stays capped.
        let size = 14 + CGFloat(item.prominence) * 38
        if rank == 0 { return min(max(size, 42), 56) }
        if rank < 4 { return min(max(size, 28), 42) }
        return min(max(size, 13), 30)
    }

    private static func rotation(for item: FlavourTagCloudItem, rank: Int) -> Angle {
        // A few 90-degree words mimic traditional generated word clouds without turning every label sideways.
        guard rank > 0, item.name.count <= 12 else { return .degrees(0) }
        return [2, 5, 9, 14, 20, 27, 35].contains(rank) ? .degrees(-90) : .degrees(0)
    }

    private static func estimatedSize(for word: String, fontSize: CGFloat, rotation: Angle) -> CGSize {
        let unrotated = CGSize(
            width: max(fontSize * 1.1, CGFloat(word.count) * fontSize * 0.58),
            height: fontSize * 1.05
        )
        guard abs(rotation.degrees) == 90 else { return unrotated }
        return CGSize(width: unrotated.height, height: unrotated.width)
    }

    private static func findRect(
        for wordSize: CGSize,
        rank: Int,
        in canvasSize: CGSize,
        occupiedRects: [CGRect]
    ) -> CGRect? {
        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        let firstRect = rect(for: wordSize, centeredAt: center)
        if rank == 0, canvasSize.contains(firstRect) {
            return firstRect
        }

        let maxRadius = hypot(canvasSize.width, canvasSize.height) / 2
        for step in 0..<760 {
            let radius = CGFloat(step) * 2.35
            if radius > maxRadius { break }

            let angle = CGFloat(step) * 0.58
            let point = CGPoint(
                x: center.x + cos(angle) * radius,
                y: center.y + sin(angle) * radius * 0.58
            )
            let candidate = rect(for: wordSize, centeredAt: point)

            if canvasSize.contains(candidate),
               !occupiedRects.contains(where: { $0.intersects(candidate) }) {
                return candidate
            }
        }

        return nil
    }

    private static func rect(for size: CGSize, centeredAt point: CGPoint) -> CGRect {
        CGRect(
            x: point.x - size.width / 2,
            y: point.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}

private struct ClassicWordCloudPlacement: Identifiable {
    let item: FlavourTagCloudItem
    let rank: Int
    let fontSize: CGFloat
    let rotation: Angle
    let center: CGPoint

    var id: String { item.id }
}

private extension CGSize {
    func contains(_ rect: CGRect) -> Bool {
        rect.minX >= 0
            && rect.minY >= 0
            && rect.maxX <= width
            && rect.maxY <= height
    }
}

private struct FlavourTagCloudWord: View {
    let item: FlavourTagCloudItem
    let placement: ClassicWordCloudPlacement
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var currentColorScheme
    @State private var isPressed = false
    #if os(macOS)
    @State private var isHovered = false
    #endif

    private var fontWeight: Font.Weight {
        if isSelected { return .heavy }
        if placement.rank < 4 { return .heavy }
        return item.prominence > 0.48 ? .bold : .semibold
    }

    private var scale: CGFloat {
        #if os(macOS)
        return isHovered ? 1.06 : 1.0
        #else
        return isPressed ? 0.96 : 1.0
        #endif
    }

    private var wordColor: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(SippedThemeColor.accent) }
        return AnyShapeStyle(FlavourSemanticColor.color(
            for: item.name,
            rank: placement.rank,
            prominence: item.prominence,
            colorScheme: currentColorScheme
        ))
    }

    var body: some View {
        Button {
            SippedHaptics.selection()
            action()
        } label: {
            Text(item.name)
                .font(.system(size: placement.fontSize, weight: fontWeight, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .foregroundStyle(wordColor)
                .shadow(color: SippedThemeColor.accent.opacity(isSelected ? 0.28 : 0), radius: 6, y: 1)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Capsule()
                            .fill(SippedThemeColor.accent.opacity(0.72))
                            .frame(height: max(2, placement.fontSize * 0.06))
                            .offset(y: placement.fontSize * 0.08)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rotationEffect(reduceMotion ? .degrees(0) : placement.rotation)
        .scaleEffect(scale)
        .opacity(item.prominence < 0.16 && !isSelected ? 0.70 : 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isPressed)
        #if os(macOS)
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isHovered)
        .onHover { isHovered = $0 }
        #else
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        #endif
        .accessibilityLabel("\(item.name), \(item.count) drink\(item.count == 1 ? "" : "s")")
    }
}

private enum FlavourSemanticColor {
    static func color(
        for flavourName: String,
        rank: Int,
        prominence: Double,
        colorScheme: ColorScheme
    ) -> Color {
        let normalizedName = flavourName.lowercased()
        let baseColor = semanticBaseColor(for: normalizedName, colorScheme: colorScheme)
            ?? fallbackColor(rank: rank)

        // Larger words get a stronger colour; smaller words stay soft so the cloud remains readable.
        return baseColor.opacity(0.68 + prominence * 0.28)
    }

    private static func semanticBaseColor(for flavourName: String, colorScheme: ColorScheme) -> Color? {
        // Keyword groups intentionally support compound custom tags, such as "white peach mango".
        let groups: [(keywords: [String], light: Color, dark: Color)] = [
            (
                ["coffee", "espresso", "mocha", "latte", "cappuccino", "cocoa", "chocolate", "cola", "root beer"],
                Color(red: 0.42, green: 0.22, blue: 0.10),
                Color(red: 0.78, green: 0.52, blue: 0.34)
            ),
            (
                ["mango", "orange", "peach", "apricot", "papaya", "carrot", "pumpkin"],
                Color(red: 0.92, green: 0.42, blue: 0.04),
                Color(red: 1.00, green: 0.64, blue: 0.24)
            ),
            (
                ["lemon", "citrus", "yuzu", "pineapple", "banana", "honey", "vanilla"],
                Color(red: 0.74, green: 0.58, blue: 0.02),
                Color(red: 1.00, green: 0.86, blue: 0.26)
            ),
            (
                ["lime", "mint", "melon", "kiwi", "apple", "pear", "cucumber", "matcha"],
                Color(red: 0.16, green: 0.56, blue: 0.15),
                Color(red: 0.42, green: 0.90, blue: 0.38)
            ),
            (
                ["berry", "strawberry", "raspberry", "cherry", "cranberry", "pomegranate", "watermelon"],
                Color(red: 0.78, green: 0.06, blue: 0.24),
                Color(red: 1.00, green: 0.34, blue: 0.48)
            ),
            (
                ["blueberry", "blackberry", "blackcurrant", "grape", "plum", "acai"],
                Color(red: 0.32, green: 0.18, blue: 0.70),
                Color(red: 0.70, green: 0.54, blue: 1.00)
            ),
            (
                ["coconut", "cream", "milk", "marshmallow"],
                Color(red: 0.50, green: 0.44, blue: 0.34),
                Color(red: 0.90, green: 0.84, blue: 0.72)
            ),
            (
                ["tropical", "passion", "guava", "dragonfruit", "lychee"],
                Color(red: 0.86, green: 0.18, blue: 0.50),
                Color(red: 1.00, green: 0.46, blue: 0.76)
            ),
            (
                ["tea", "herbal", "floral", "elderflower", "rose", "jasmine"],
                Color(red: 0.50, green: 0.30, blue: 0.64),
                Color(red: 0.86, green: 0.62, blue: 1.00)
            ),
            (
                ["sour", "tart", "sharp"],
                Color(red: 0.48, green: 0.62, blue: 0.00),
                Color(red: 0.82, green: 0.94, blue: 0.24)
            ),
            (
                ["spice", "ginger", "cinnamon", "chilli", "pepper"],
                Color(red: 0.74, green: 0.20, blue: 0.06),
                Color(red: 1.00, green: 0.42, blue: 0.26)
            )
        ]

        for group in groups where group.keywords.contains(where: flavourName.contains) {
            return colorScheme == .dark ? group.dark : group.light
        }

        return nil
    }

    private static func fallbackColor(rank: Int) -> Color {
        // These fixed fallbacks are used only when no flavour word matches a factual colour group;
        // live selection and chrome still use the environment-resolved theme accent.
        let palette = [
            Color(red: 0.20, green: 0.68, blue: 0.34),
            Color(red: 0.08, green: 0.52, blue: 0.78),
            Color(red: 0.50, green: 0.34, blue: 0.88),
            Color(red: 0.76, green: 0.22, blue: 0.68),
            Color(red: 0.92, green: 0.48, blue: 0.12),
            Color(red: 0.42, green: 0.46, blue: 0.50)
        ]
        return palette[rank % palette.count]
    }
}

private struct FlavourTagCloudEmptyState: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tag")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(SippedThemeColor.flavourTag)
                .frame(width: 30, height: 30)
                .background(SippedThemeColor.flavourTag.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

            Text(message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SippedThemeColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(SippedThemeColor.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct FlavourMatchingCanList: View {
    let cans: [Can]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(cans) { can in
                FlavourMatchingCanRow(can: can)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

private struct FlavourMatchingCanRow: View {
    @Environment(\.wishlistFeaturesEnabled) private var wishlistFeaturesEnabled
    let can: Can

    private var thumbnailKey: String? {
        // Reuse the can's constant-time photo revision so this row stays in sync with edited artwork.
        ThumbnailCache.key(
            for: can.persistentModelID,
            photoRevision: can.photoRevision,
            photoData: can.photoData,
            variant: "flavour-match"
        )
    }

    private var secondaryText: String {
        if can.status == .drank, let dateDrank = can.dateDrank {
            return dateDrank.formatted(date: .abbreviated, time: .omitted)
        }
        return WishlistFeatureVisibility.presents(
            status: can.status,
            isEnabled: wishlistFeaturesEnabled
        ) ? can.status.rawValue.capitalized : "Tracked drink"
    }

    private var tertiaryText: String? {
        if can.status == .drank, can.rating > 0 {
            return "\(can.displaySizeDescription) • \(String(format: "£%.2f", can.estimatedPrice))"
        }
        return nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CachedDrinkThumbnail(photoData: can.photoData, cacheKey: thumbnailKey, maxPixelSize: 160) {
                AnyView(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(SippedThemeColor.elevatedCard)
                        .overlay {
                            Image(systemName: WishlistFeatureVisibility.presents(
                                status: can.status,
                                isEnabled: wishlistFeaturesEnabled
                            ) ? can.status.systemImage : "bolt.fill")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(SippedThemeColor.accent.opacity(0.85))
                        }
                )
            }
            .frame(width: 54, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(can.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(SippedThemeColor.primaryText)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Text(secondaryText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)

                    if can.isFavourite {
                        Image(systemName: "heart.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(SippedThemeColor.dangerText)
                    }
                }

                if let tertiaryText {
                    Text(tertiaryText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(SippedThemeColor.secondaryText)
                }

                if can.status == .drank, can.rating > 0 {
                    StarRatingDisplay(rating: can.rating, size: 10, spacing: 1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(SippedThemeColor.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(SippedThemeColor.surfaceStroke, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(can.name), \(secondaryText)")
    }
}
