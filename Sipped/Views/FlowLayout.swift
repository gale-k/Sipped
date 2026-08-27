import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let arrangement = arrangeRows(for: proposal, subviews: subviews)
        return CGSize(width: arrangement.width, height: arrangement.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrangeRows(
            for: ProposedViewSize(width: bounds.width, height: proposal.height),
            subviews: subviews
        )

        var y = bounds.minY
        for row in arrangement.rows {
            var x = bounds.minX
            for element in row.elements {
                element.subview.place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(element.size)
                )
                x += element.size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    // Using the same row arrangement for measuring and placing keeps wrapped tag stacks
    // from reporting a shorter height than they actually occupy once the real width is known.
    private func arrangeRows(for proposal: ProposedViewSize, subviews: Subviews) -> FlowLayoutArrangement {
        let maxWidth = proposal.width ?? .infinity
        let measuredSubviews = subviews.map { subview in
            let idealSize = subview.sizeThatFits(.unspecified)
            guard maxWidth.isFinite, idealSize.width > maxWidth else {
                return FlowLayoutElement(subview: subview, size: idealSize)
            }

            // A large Dynamic Type chip can be wider than the row that contains it. Re-measuring
            // that child with the available width lets its text wrap internally instead of
            // allowing the custom layout to report an overflowing intrinsic width.
            let constrainedSize = subview.sizeThatFits(
                ProposedViewSize(width: maxWidth, height: nil)
            )
            return FlowLayoutElement(
                subview: subview,
                size: CGSize(width: maxWidth, height: constrainedSize.height)
            )
        }

        guard maxWidth.isFinite else {
            let width = measuredSubviews.reduce(CGFloat.zero) { partialResult, element in
                partialResult + element.size.width
            } + spacing * CGFloat(max(measuredSubviews.count - 1, 0))
            let height = measuredSubviews.map(\.size.height).max() ?? 0
            return FlowLayoutArrangement(
                rows: measuredSubviews.isEmpty ? [] : [FlowLayoutRow(elements: measuredSubviews, height: height)],
                width: width,
                height: height
            )
        }

        var rows: [FlowLayoutRow] = []
        var currentRowElements: [FlowLayoutElement] = []
        var currentRowWidth: CGFloat = 0
        var currentRowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for element in measuredSubviews {
            let proposedRowWidth = currentRowElements.isEmpty
                ? element.size.width
                : currentRowWidth + spacing + element.size.width
            if proposedRowWidth > maxWidth, !currentRowElements.isEmpty {
                rows.append(FlowLayoutRow(elements: currentRowElements, height: currentRowHeight))
                maxRowWidth = max(maxRowWidth, currentRowWidth)
                currentRowElements = []
                currentRowWidth = 0
                currentRowHeight = 0
            }

            currentRowElements.append(element)
            currentRowWidth = currentRowElements.count == 1
                ? element.size.width
                : currentRowWidth + spacing + element.size.width
            currentRowHeight = max(currentRowHeight, element.size.height)
        }

        if !currentRowElements.isEmpty {
            rows.append(FlowLayoutRow(elements: currentRowElements, height: currentRowHeight))
            maxRowWidth = max(maxRowWidth, currentRowWidth)
        }

        let totalHeight = rows.enumerated().reduce(CGFloat.zero) { partialResult, row in
            partialResult + row.element.height + (row.offset == rows.startIndex ? 0 : lineSpacing)
        }

        return FlowLayoutArrangement(rows: rows, width: maxRowWidth, height: totalHeight)
    }
}

private struct FlowLayoutArrangement {
    let rows: [FlowLayoutRow]
    let width: CGFloat
    let height: CGFloat
}

private struct FlowLayoutRow {
    let elements: [FlowLayoutElement]
    let height: CGFloat
}

private struct FlowLayoutElement {
    let subview: LayoutSubview
    let size: CGSize
}
