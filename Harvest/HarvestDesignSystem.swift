import SwiftUI
import UIKit

enum HarvestDesignSystem {
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let small: CGFloat = 10
        static let medium: CGFloat = 14
        static let large: CGFloat = 20
        static let card: CGFloat = 22
        static let capsule: CGFloat = 999
    }

    enum Layout {
        static let pageInset: CGFloat = 16
        static let cardInset: CGFloat = 16
        static let compactCardInset: CGFloat = 14
        static let controlHeight: CGFloat = 44
        static let hairline: CGFloat = 0.75
    }

    enum Motion {
        static let quick = 0.18
        static let standard = 0.25
        static let relaxed = 0.35
        static let snap: Animation = .snappy(duration: 0.24, extraBounce: 0.04)
    }

    enum Palette {
        /// Refined adaptive sRGB semantic accents tuned for both Light and Dark surfaces.
        static let green = adaptive(light: 0x137A50, dark: 0x35D48E)
        static let coral = adaptive(light: 0xC8354E, dark: 0xFF6F85)
        static let amber = adaptive(light: 0xA85F00, dark: 0xF5B53B)
        static let blue = adaptive(light: 0x2663D1, dark: 0x6BA6FF)
        static let teal = adaptive(light: 0x0A767A, dark: 0x38D0D4)
        static let purple = adaptive(light: 0x6746BE, dark: 0xB392FF)
        static let orange = adaptive(light: 0xC44B10, dark: 0xFF8C4C)
        static let indigo = adaptive(light: 0x3F4EC0, dark: 0x8F9FFF)

        static let siteActivity = adaptive(light: 0x167855, dark: 0x45D09E)
        static let siteTransfer = adaptive(light: 0x2663B8, dark: 0x69ACFA)
        static let siteValue = adaptive(light: 0x9C5E08, dark: 0xEDB447)
        static let siteSecondary = adaptive(light: 0x5D4CB5, dark: 0xA998F5)

        /// Layered spatial surfaces inspired by native Apple atmospheric design.
        static let canvas = adaptive(light: 0xF4F6FA, dark: 0x0E1014)
        static let surface = adaptive(light: 0xFFFFFF, dark: 0x1A1C22)
        static let surfaceRaised = adaptive(light: 0xF3F5F9, dark: 0x23262E)
        static let elevatedSurface = surfaceRaised
        static let groupedBackground = canvas

        static let hairline = adaptive(light: 0xDDE2EC, dark: 0x333742)
        static let separator = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.10)
            }
            return UIColor(red: 0.08, green: 0.12, blue: 0.22, alpha: 0.075)
        })

        static let subtleFill = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.065)
            }
            return UIColor(red: 0.09, green: 0.14, blue: 0.25, alpha: 0.04)
        })

        /// Neutral backing for third-party favicons/logos that may contain dark transparent artwork.
        static let mediaPlate = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.91, green: 0.92, blue: 0.95, alpha: 1.0)
            }
            return UIColor.white
        })

        private static func adaptive(light: UInt32, dark: UInt32) -> Color {
            Color(uiColor: UIColor { traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                    green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                    blue: CGFloat(hex & 0xFF) / 255.0,
                    alpha: 1.0
                )
            })
        }
    }

    enum Typography {
        static let heroMetric = Font.system(.title2, design: .rounded).weight(.bold)
        static let metric = Font.system(.headline, design: .rounded).weight(.bold)
        static let compactMetric = Font.system(.subheadline, design: .rounded).weight(.bold)
        static let cardTitle = Font.system(.headline, design: .default).weight(.bold)
    }
}

// Compatibility namespace used throughout the existing feature views.
enum HarvestTheme {
    static let green = HarvestDesignSystem.Palette.green
    static let coral = HarvestDesignSystem.Palette.coral
    static let amber = HarvestDesignSystem.Palette.amber
    static let blue = HarvestDesignSystem.Palette.blue
    static let teal = HarvestDesignSystem.Palette.teal
    static let purple = HarvestDesignSystem.Palette.purple
    static let orange = HarvestDesignSystem.Palette.orange
    static let indigo = HarvestDesignSystem.Palette.indigo
    static let cardCornerRadius = HarvestDesignSystem.Radius.card
}

/// Atmospheric ambient canvas with multi-stop radial glows (zero GPU Gaussian blur passes).
struct HarvestAmbientBackdrop: View {
    var primaryAccent: Color = HarvestTheme.green
    var secondaryAccent: Color = HarvestTheme.blue
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            HarvestDesignSystem.Palette.canvas.ignoresSafeArea()

            GeometryReader { proxy in
                let width = max(proxy.size.width, 320)
                let isDark = colorScheme == .dark

                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: primaryAccent.opacity(isDark ? 0.16 : 0.085), location: 0.0),
                                .init(color: primaryAccent.opacity(isDark ? 0.06 : 0.03), location: 0.45),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: width * 0.72
                        )
                    )
                    .frame(width: width * 1.44, height: width * 1.44)
                    .position(x: width * 0.18, y: -width * 0.18)

                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: secondaryAccent.opacity(isDark ? 0.11 : 0.055), location: 0.0),
                                .init(color: secondaryAccent.opacity(isDark ? 0.04 : 0.018), location: 0.48),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: width * 0.62
                        )
                    )
                    .frame(width: width * 1.24, height: width * 1.24)
                    .position(x: width * 0.88, y: width * 0.08)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}

/// Subtle tactile spring feedback for interactive cards and icon buttons.
struct HarvestPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.98
    var pressedOpacity: Double = 0.78

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(HarvestDesignSystem.Motion.snap, value: configuration.isPressed)
    }
}

/// Thin hairline divider used inside cards without turning cards into heavy grids.
struct HarvestHairline: View {
    var opacity: Double = 1.0

    var body: some View {
        Rectangle()
            .fill(HarvestDesignSystem.Palette.separator.opacity(opacity))
            .frame(height: HarvestDesignSystem.Layout.hairline)
            .accessibilityHidden(true)
    }
}

/// Clean frameless solid SF Symbol icon tile (zero boxed clutter, bold silhouette).
struct HarvestSolidSymbol: View {
    let icon: String
    let color: Color
    var size: CGFloat = 24
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: Self.solidName(for: icon))
            .font(.system(size: max(12, size * 0.70), weight: weight))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(color)
            .frame(width: size, height: size, alignment: .center)
            .accessibilityHidden(true)
    }

    static func solidName(for icon: String) -> String {
        switch icon {
        case "arrow.up": "arrow.up.circle.fill"
        case "arrow.down": "arrow.down.circle.fill"
        case "arrow.up.right": "arrow.up.right.circle.fill"
        case "arrow.down.right": "arrow.down.right.circle.fill"
        case "globe.americas": "globe.americas.fill"
        case "globe.asia.australia": "globe.asia.australia.fill"
        case "calendar": "calendar.circle.fill"
        case "clock": "clock.fill"
        case "person": "person.fill"
        case "key": "key.fill"
        case "lock": "lock.fill"
        case "tag": "tag.fill"
        case "folder": "folder.fill"
        case "gearshape": "gearshape.fill"
        case "externaldrive": "externaldrive.fill"
        case "chart.xyaxis.line": "waveform.path.ecg"
        case "list.bullet.rectangle": "list.bullet.rectangle.fill"
        default: icon
        }
    }
}

enum HarvestCardStyle {
    case standard
    case compact
    case elevated
    case hero(Color)
    case warning(Color)
    case tinted(Color)

    var inset: CGFloat {
        switch self {
        case .compact:
            return HarvestDesignSystem.Layout.compactCardInset
        case .standard, .elevated, .warning, .tinted, .hero:
            return HarvestDesignSystem.Layout.cardInset
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .compact:
            return HarvestDesignSystem.Radius.large
        case .standard, .elevated, .warning, .tinted, .hero:
            return HarvestDesignSystem.Radius.card
        }
    }

    var tintColor: Color? {
        switch self {
        case .hero(let color), .tinted(let color), .warning(let color):
            return color
        case .standard, .compact, .elevated:
            return nil
        }
    }

    var isHero: Bool {
        if case .hero = self { return true }
        return false
    }

    var isWarning: Bool {
        if case .warning = self { return true }
        return false
    }
}

private struct HarvestCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let style: HarvestCardStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark

        let borderColor: Color = {
            if let tint = style.tintColor {
                if style.isWarning { return tint.opacity(isDark ? 0.52 : 0.40) }
                if style.isHero { return tint.opacity(isDark ? 0.34 : 0.24) }
                return tint.opacity(isDark ? 0.28 : 0.18)
            }
            return HarvestDesignSystem.Palette.hairline.opacity(isDark ? 0.55 : 0.55)
        }()

        let shadowOpacity: Double = {
            switch style {
            case .hero, .elevated:
                return isDark ? 0.28 : 0.065
            case .standard, .tinted, .warning:
                return isDark ? 0.22 : 0.04
            case .compact:
                return isDark ? 0.18 : 0.032
            }
        }()

        let shadowRadius: CGFloat = (style.isHero || isDark) ? 12 : 9
        let shadowY: CGFloat = (style.isHero || isDark) ? 5 : 3

        content
            .padding(style.inset)
            .background {
                ZStack {
                    shape.fill(HarvestDesignSystem.Palette.surface)
                    if let tint = style.tintColor {
                        let topOpacity: Double = style.isHero ? (isDark ? 0.16 : 0.095) : (style.isWarning ? (isDark ? 0.12 : 0.07) : (isDark ? 0.08 : 0.04))
                        let bottomOpacity: Double = style.isHero ? (isDark ? 0.03 : 0.015) : 0
                        shape.fill(
                            LinearGradient(
                                colors: [tint.opacity(topOpacity), tint.opacity(bottomOpacity)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .clipShape(shape)
            .overlay {
                ZStack {
                    shape.strokeBorder(borderColor, lineWidth: HarvestDesignSystem.Layout.hairline)
                    if isDark {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.clear, Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: HarvestDesignSystem.Layout.hairline
                        )
                    }
                }
            }
            .compositingGroup()
            .shadow(color: Color.black.opacity(shadowOpacity), radius: shadowRadius, x: 0, y: shadowY)
    }
}

private struct HarvestGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            content
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(HarvestDesignSystem.Palette.separator, lineWidth: HarvestDesignSystem.Layout.hairline)
                }
        }
    }
}

extension View {
    func harvestCard(_ style: HarvestCardStyle = .standard) -> some View {
        modifier(HarvestCardModifier(style: style))
    }

    func harvestGlassSurface(cornerRadius: CGFloat = HarvestDesignSystem.Radius.large) -> some View {
        modifier(HarvestGlassSurfaceModifier(cornerRadius: cornerRadius))
    }

    func harvestAmbientBackground(
        primary: Color = HarvestTheme.green,
        secondary: Color = HarvestTheme.blue
    ) -> some View {
        background {
            HarvestAmbientBackdrop(primaryAccent: primary, secondaryAccent: secondary)
        }
    }

    /// Prevents early pull-to-refresh gesture release from cancelling in-flight refresh requests.
    func harvestRefreshable(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        refreshable {
            await Task { @MainActor in
                await action()
            }.value
        }
    }
}

struct HarvestSkeletonCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBreathing = false
    var rows = 3

    var body: some View {
        VStack(alignment: .leading, spacing: HarvestDesignSystem.Spacing.sm) {
            HStack(spacing: HarvestDesignSystem.Spacing.sm) {
                Circle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: HarvestDesignSystem.Spacing.xs) {
                    placeholder(width: 132, height: 13)
                    placeholder(width: 84, height: 9)
                }
            }
            ForEach(0..<max(1, rows), id: \.self) { index in
                placeholder(width: index == rows - 1 ? 176 : nil, height: 11)
            }
        }
        .opacity(reduceMotion ? 1.0 : (isBreathing ? 0.52 : 0.96))
        .frame(maxWidth: .infinity, alignment: .leading)
        .harvestCard(.compact)
        .onAppear {
            guard !reduceMotion, !isBreathing else { return }
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                isBreathing = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在载入内容")
    }

    private func placeholder(width: CGFloat? = nil, height: CGFloat) -> some View {
        Group {
            if let width {
                Capsule()
                    .fill(Color.primary.opacity(0.085))
                    .frame(width: width, height: height)
            } else {
                Capsule()
                    .fill(Color.primary.opacity(0.085))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
            }
        }
    }
}

struct HarvestSelectionChip: View {
    let title: String
    let isSelected: Bool
    var color: Color = HarvestTheme.blue
    let action: () -> Void

    var body: some View {
        Button {
            HarvestHaptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.caption)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? color : .secondary)
            .padding(.horizontal, HarvestDesignSystem.Spacing.xs)
            .frame(minHeight: 36)
            .background(
                isSelected ? color.opacity(0.13) : HarvestDesignSystem.Palette.surfaceRaised,
                in: RoundedRectangle(cornerRadius: HarvestDesignSystem.Radius.small, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: HarvestDesignSystem.Radius.small, style: .continuous)
                    .stroke(
                        isSelected ? color.opacity(0.32) : HarvestDesignSystem.Palette.separator,
                        lineWidth: HarvestDesignSystem.Layout.hairline
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: HarvestDesignSystem.Radius.small, style: .continuous))
        }
        .buttonStyle(HarvestPressStyle(pressedScale: 0.97, pressedOpacity: 0.8))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

@MainActor
enum HarvestHaptics {
    static func notify(_ phase: ManualTaskFeedback.Phase) {
        guard UIApplication.shared.applicationState == .active else { return }
        switch phase {
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .failure:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .cancelled:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .running:
            break
        }
    }

    static func selection() {
        guard UIApplication.shared.applicationState == .active else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard UIApplication.shared.applicationState == .active else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
