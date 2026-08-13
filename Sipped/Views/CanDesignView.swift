import SwiftUI

// Every presentation uses the established Red Bull can proportions. Keeping the aspect ratio in
// one place prevents a preset or legacy brand silhouette from changing the apparent can size.
enum CanDesignMetrics {
  static let aspectRatio: CGFloat = 24.0 / 46.0

  static func width(forHeight height: CGFloat) -> CGFloat {
    height * aspectRatio
  }
}

// CanDesignView is the one scalable renderer shared by fridge shelves and Settings previews. It
// accepts presentation values rather than brand or SwiftData models, which keeps it reusable for
// future built-in designs and inexpensive when a fridge contains many brands.
struct CanDesignView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.sippedThemePresentationPalette) private var presentationPalette

  let preset: CanDesignPreset
  let accent: Color
  let monogram: String
  var secondaryColour: CanDesignSecondaryColour = .defaultValue
  var badgeSystemImage: String? = nil
  var isPlaceholder = false

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let cornerRadius = min(size.width * 0.24, size.height * 0.13)

      if isPlaceholder {
        // Empty shelf positions keep the same silhouette and colour context without pretending to
        // contain a tracked drink. A dashed outline remains legible in both appearance modes.
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .fill(accent.opacity(colorScheme == .dark ? 0.045 : 0.025))
          .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
              .stroke(
                accent.opacity(colorScheme == .dark ? 0.32 : 0.24),
                style: StrokeStyle(lineWidth: max(1, size.width * 0.035), dash: [3, 3])
              )
          }
      } else {
        filledCan(size: size, cornerRadius: cornerRadius)
      }
    }
    .accessibilityHidden(true)
  }

  private func filledCan(size: CGSize, cornerRadius: CGFloat) -> some View {
    ZStack {
      // Each layer receives the canonical proposal explicitly. Flexible Shapes otherwise have no
      // intrinsic size, while oversized motifs can propose a larger one; both behaviours would make
      // different presets appear at different sizes inside the same outer frame.
      bodyLayer(size: size, cornerRadius: cornerRadius)
        .frame(width: size.width, height: size.height)
      designDecoration(size: size)
        .frame(width: size.width, height: size.height)
      canHighlight(size: size)
        .frame(width: size.width, height: size.height)
      identityMark(size: size)
        .frame(width: size.width, height: size.height)
      canRims(size: size)
        .frame(width: size.width, height: size.height)
    }
    // Oversized motifs such as Stripe and Burst are intentionally drawn past the edges. Fixing the
    // ZStack to GeometryReader's proposal before clipping prevents those motifs from changing the
    // can's intrinsic bounds while preserving one inexpensive shared clipping operation.
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .stroke(borderColour, lineWidth: preset == .outlined ? max(2, size.width * 0.09) : 0.8)
    }
    .shadow(color: Color.black.opacity(0.26), radius: max(1.5, size.width * 0.07), y: 2)
  }

  @ViewBuilder
  private func bodyLayer(size: CGSize, cornerRadius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

    switch preset {
    case .classic, .stripe, .wave, .label, .chevron, .burst, .bolt:
      shape.fill(
        LinearGradient(
          colors: [accent.opacity(0.74), accent, accent.opacity(0.62)],
          startPoint: .leading,
          endPoint: .trailing
        )
      )
    case .split:
      shape.fill(neutralBody)
      HStack(spacing: 0) {
        accent
        secondaryDecoration.opacity(colorScheme == .dark ? 0.82 : 0.72)
      }
    case .minimal, .outlined:
      shape.fill(neutralDesignBody)
    case .gradient, .orbit:
      shape.fill(
        LinearGradient(
          colors: deepBodyGradient,
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      )
    }
  }

  @ViewBuilder
  private func designDecoration(size: CGSize) -> some View {
    switch preset {
    case .classic:
      // Classic intentionally leaves a broad uninterrupted field of the selected brand colour.
      Color.clear
    case .split:
      Rectangle()
        .fill(secondaryDecoration.opacity(colorScheme == .dark ? 0.46 : 0.38))
        .frame(width: max(1, size.width * 0.055))
    case .stripe:
      Capsule()
        .fill(secondaryDecoration.opacity(colorScheme == .dark ? 0.66 : 0.72))
        .frame(width: size.width * 0.30, height: size.height * 1.28)
        .rotationEffect(.degrees(24))
    case .wave:
      CanDesignWaveBand()
        .fill(secondaryDecoration.opacity(colorScheme == .dark ? 0.54 : 0.62))
        .frame(height: size.height * 0.42)
        .offset(y: size.height * 0.08)
      CanDesignWaveBand()
        .fill(secondaryDecoration.opacity(0.28))
        .frame(height: size.height * 0.27)
        .offset(y: size.height * 0.20)
    case .label:
      VStack(spacing: size.height * 0.025) {
        Rectangle().fill(secondaryDecoration.opacity(0.76)).frame(height: max(1, size.height * 0.018))
        Rectangle().fill(secondaryDecoration.opacity(0.42)).frame(height: max(1, size.height * 0.018))
      }
      .padding(.horizontal, size.width * 0.12)
    case .minimal:
      HStack {
        Rectangle()
          .fill(accent)
          .frame(width: max(2, size.width * 0.13))
        Rectangle()
          .fill(neutralDesignDetail.opacity(0.82))
          .frame(width: max(1, size.width * 0.06))
        Spacer(minLength: 0)
      }
      .padding(.leading, size.width * 0.14)
    case .outlined:
      RoundedRectangle(cornerRadius: size.width * 0.14, style: .continuous)
        .stroke(neutralDesignDetail.opacity(0.72), lineWidth: max(1, size.width * 0.035))
        .padding(size.width * 0.17)
    case .gradient:
      Circle()
        .fill(secondaryDecoration.opacity(colorScheme == .dark ? 0.22 : 0.26))
        .frame(width: size.width * 1.18, height: size.width * 1.18)
        .offset(x: -size.width * 0.22, y: -size.height * 0.25)
    case .chevron:
      CanDesignChevronBands()
        .stroke(
          secondaryDecoration.opacity(0.70),
          style: StrokeStyle(
            lineWidth: max(2, size.width * 0.12),
            lineCap: .round,
            lineJoin: .round
          )
        )
        .padding(.horizontal, size.width * 0.05)
        .padding(.vertical, size.height * 0.10)
    case .burst:
      CanDesignBurst()
        .fill(secondaryDecoration.opacity(colorScheme == .dark ? 0.34 : 0.42))
    case .orbit:
      ZStack {
        Ellipse()
          .stroke(secondaryDecoration.opacity(0.78), lineWidth: max(1.5, size.width * 0.075))
          .frame(width: size.width * 1.34, height: size.height * 0.30)
          .rotationEffect(.degrees(-20))
        Ellipse()
          .stroke(secondaryDecoration.opacity(0.38), lineWidth: max(1, size.width * 0.045))
          .frame(width: size.width * 1.12, height: size.height * 0.54)
          .rotationEffect(.degrees(24))
      }
    case .bolt:
      CanDesignBolt()
        .fill(secondaryDecoration.opacity(0.82))
        .frame(width: size.width * 0.62, height: size.height * 0.72)
        .rotationEffect(.degrees(8))
    }
  }

  private func canHighlight(size: CGSize) -> some View {
    Capsule()
      .fill(Color.white.opacity(colorScheme == .dark ? 0.30 : 0.46))
      .frame(width: max(1.5, size.width * 0.065), height: size.height * 0.62)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, size.width * 0.13)
  }

  private func identityMark(size: CGSize) -> some View {
    VStack(spacing: max(1, size.height * 0.018)) {
      Text(monogram)
        .font(.system(size: min(size.width * 0.37, size.height * 0.20), weight: .black, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.42)

      if let badgeSystemImage {
        Image(systemName: badgeSystemImage)
          .font(.system(size: min(size.width * 0.22, size.height * 0.11), weight: .bold))
      }
    }
    .foregroundStyle(identityForeground)
    .padding(.horizontal, size.width * 0.10)
    .padding(.vertical, size.height * 0.035)
    .background(identityBackground, in: RoundedRectangle(cornerRadius: size.width * 0.14))
    .shadow(color: Color.black.opacity(0.24), radius: 1, y: 1)
    .padding(.horizontal, size.width * 0.10)
  }

  private func canRims(size: CGSize) -> some View {
    VStack {
      Capsule()
        .fill(Color.white.opacity(colorScheme == .dark ? 0.52 : 0.70))
        .frame(width: size.width * 0.58, height: max(1.5, size.height * 0.035))
      Spacer(minLength: 0)
      Capsule()
        .fill(deepNeutral.opacity(colorScheme == .dark ? 0.58 : 0.42))
        .frame(width: size.width * 0.62, height: max(1.5, size.height * 0.032))
    }
    .padding(.vertical, size.height * 0.045)
  }

  private var neutralBody: Color {
    colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.90)
  }

  private var neutralDesignBody: Color {
    switch secondaryColour {
    case .adaptiveMonochrome:
      neutralBody
    case .themeAccent:
      // Minimal and Outlined use the theme accent in place of their original neutral dark body.
      resolvedThemeAccent
    }
  }

  private var neutralDesignDetail: Color {
    switch secondaryColour {
    case .adaptiveMonochrome:
      secondaryDecoration
    case .themeAccent:
      // A theme's matching foreground keeps the thin Minimal stripe and Outlined inset visible
      // after the body itself becomes that theme's accent colour.
      secondaryDecorationForeground
    }
  }

  private var deepNeutral: Color {
    colorScheme == .dark ? Color.black : Color(white: 0.16)
  }

  private var deepBodyGradient: [Color] {
    switch secondaryColour {
    case .adaptiveMonochrome:
      // Two full-strength stops make the saved brand colour dominant and ensure its exact colour
      // is reached before the fill transitions into the original dark endpoint.
      [accent, accent, deepNeutral]
    case .themeAccent:
      // Theme Accent still replaces only the original black endpoint. Holding two stops at the
      // full brand colour gives it most of the gradient before the final theme-colour transition.
      [accent, accent, resolvedThemeAccent]
    }
  }

  private var identityForeground: Color {
    switch preset {
    case .label:
      // Label always uses a pale paper panel, so its mark must remain dark in both appearances.
      .black
    default: secondaryDecorationForeground
    }
  }

  private var identityBackground: Color {
    switch preset {
    case .label:
      colorScheme == .dark ? Color.white.opacity(0.88) : Color.white.opacity(0.92)
    default:
      secondaryDecoration.opacity(colorScheme == .dark ? 0.86 : 0.82)
    }
  }

  private var borderColour: Color {
    preset == .outlined ? accent : Color.white.opacity(colorScheme == .dark ? 0.32 : 0.46)
  }

  private var secondaryDecoration: Color {
    switch secondaryColour {
    case .adaptiveMonochrome:
      // The mode intentionally follows the user's requested white-on-dark, black-on-light pairing.
      colorScheme == .dark ? .white : .black
    case .themeAccent:
      // Reading the nearest resolved scope means an All Brands shelf can display multiple brand
      // themes without consulting global process state or rebuilding the preset renderer.
      resolvedThemeAccent
    }
  }

  private var resolvedThemeAccent: Color {
    // One semantic source keeps gradient stops and decorative layers in exact agreement.
    presentationPalette.palette(for: colorScheme).accent
  }

  private var secondaryDecorationForeground: Color {
    switch secondaryColour {
    case .adaptiveMonochrome:
      colorScheme == .dark ? .black : .white
    case .themeAccent:
      presentationPalette.palette(for: colorScheme).accentForeground
    }
  }
}

// Two cubic curves form a scale-independent ribbon. The shape is deliberately simple so dozens of
// shelf cans remain cheap to draw and no bitmap artwork needs decoding during fridge scrolling.
private struct CanDesignWaveBand: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.height * 0.30))
    path.addCurve(
      to: CGPoint(x: rect.maxX, y: rect.height * 0.18),
      control1: CGPoint(x: rect.width * 0.28, y: rect.height * 0.02),
      control2: CGPoint(x: rect.width * 0.66, y: rect.height * 0.55)
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.72))
    path.addCurve(
      to: CGPoint(x: rect.minX, y: rect.height * 0.82),
      control1: CGPoint(x: rect.width * 0.68, y: rect.height * 0.98),
      control2: CGPoint(x: rect.width * 0.30, y: rect.height * 0.48)
    )
    path.closeSubpath()
    return path
  }
}

// Two V-shaped bands provide a distinct preset with one inexpensive stroked Path.
private struct CanDesignChevronBands: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for verticalOffset in [0.30, 0.56] {
      path.move(to: CGPoint(x: rect.minX, y: rect.height * verticalOffset))
      path.addLine(to: CGPoint(x: rect.midX, y: rect.height * (verticalOffset + 0.22)))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * verticalOffset))
    }
    return path
  }
}

// Alternating triangular rays are combined into one Path, keeping Burst cheap on crowded shelves.
private struct CanDesignBurst: Shape {
  func path(in rect: CGRect) -> Path {
    let centre = CGPoint(x: rect.midX, y: rect.midY)
    let radius = max(rect.width, rect.height) * 0.82
    let rayCount = 10
    var path = Path()

    for ray in 0..<rayCount {
      let angle = (Double(ray) / Double(rayCount)) * Double.pi * 2
      let halfWidth = Double.pi / Double(rayCount * 3)
      path.move(to: centre)
      path.addLine(to: point(from: centre, radius: radius, angle: angle - halfWidth))
      path.addLine(to: point(from: centre, radius: radius, angle: angle + halfWidth))
      path.closeSubpath()
    }
    return path
  }

  private func point(from origin: CGPoint, radius: CGFloat, angle: Double) -> CGPoint {
    CGPoint(
      x: origin.x + radius * CGFloat(cos(angle)),
      y: origin.y + radius * CGFloat(sin(angle))
    )
  }
}

// A normalised lightning polygon scales without assets and adds no per-frame image decoding cost.
private struct CanDesignBolt: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.width * 0.58, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.width * 0.17, y: rect.height * 0.52))
    path.addLine(to: CGPoint(x: rect.width * 0.46, y: rect.height * 0.50))
    path.addLine(to: CGPoint(x: rect.width * 0.34, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.width * 0.84, y: rect.height * 0.40))
    path.addLine(to: CGPoint(x: rect.width * 0.55, y: rect.height * 0.42))
    path.closeSubpath()
    return path
  }
}
