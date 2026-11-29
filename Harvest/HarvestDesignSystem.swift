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
        static let small: CGFloat = 8
        static let medium: CGFloat = 10
        static let large: CGFloat = 14
        static let card: CGFloat = 16
        static let capsule: CGFloat = 999
    }

    enum Layout {
        static let pageInset: CGFloat = 16
        static let cardInset: CGFloat = 14
        static let compactCardInset: CGFloat = 12
        static let controlHeight: CGFloat = 44
        static let hairline: CGFloat = 0.75
    }

    enum Motion {
        static let quick = 0.18
        static let standard = 0.25
        static let relaxed = 0.35
    }

    enum Palette {
        /// Adaptive sRGB colors tuned for WCAG AA (>= 4.5:1 on light cards, >= 6.0:1 on dark cards).
        static let green = adaptive(light: 0x1E7B4B, dark: 0x3FD082)
        static let coral = adaptive(light: 0xC9364E, dark: 0xFF6E82)
        static let amber = adaptive(light: 0xA66300, dark: 0xF5B942)
        static let blue = adaptive(light: 0x1D65C1, dark: 0x5DA8FF)
        static let teal = adaptive(light: 0x0E7774, dark: 0x3FD1CC)
        static let purple = adaptive(light: 0x6947B8, dark: 0xB594FF)
        static let orange = adaptive(light: 0xC24C0E, dark: 0xFF8C4C)
        static let indigo = adaptive(light: 0x3F4EB8, dark: 0x8E9EFF)
        static let siteActivity = adaptive(light: 0x227456, dark: 0x52CCA0)
        static let siteTransfer = adaptive(light: 0x2962A1, dark: 0x6DB0F5)
        static let siteValue = adaptive(light: 0x966010, dark: 0xE8B454)
        static let siteSecondary = adaptive(light: 0x5E4FA1, dark: 0xA999EE)

        static let surface = Color(uiColor: .secondarySystemGroupedBackground)
        static let elevatedSurface = Color(uiColor: .tertiarySystemGroupedBackground)
        static let groupedBackground = Color(uiColor: .systemGroupedBackground)

        static let separator = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.11)
            }
            return UIColor.black.withAlphaComponent(0.07)
        })

        static let subtleFill = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.white.withAlphaComponent(0.065)
            }
            return UIColor.black.withAlphaComponent(0.035)
        })

        /// Soft neutral backing for third-party favicons/logos that may contain dark transparent artwork.
        static let mediaPlate = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1.0)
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

enum HarvestCardStyle {
    case standard
    case compact
    case elevated
    case warning(Color)
    case tinted(Color)

    var inset: CGFloat {
        switch self {
        case .compact, .tinted:
            return HarvestDesignSystem.Layout.compactCardInset
        case .standard, .elevated, .warning:
            return HarvestDesignSystem.Layout.cardInset
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .compact, .warning, .tinted:
            return HarvestDesignSystem.Radius.large
        case .standard, .elevated:
            return HarvestDesignSystem.Radius.card
        }
    }

    var strokeColor: Color {
        switch self {
        case .warning(let color):
            return color.opacity(0.36)
        case .tinted(let color):
            return color.opacity(0.22)
        case .standard, .compact, .elevated:
            return HarvestDesignSystem.Palette.separator
        }
    }

    var shadowOpacity: Double {
        switch self {
        case .elevated:
            return 0.08
        case .standard, .compact, .warning, .tinted:
            return 0
        }
    }
}

private struct HarvestCardModifier: ViewModifier {
    let style: HarvestCardStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
        let card = content
            .padding(style.inset)
            .background(HarvestDesignSystem.Palette.surface, in: shape)
            .overlay {
                shape.stroke(style.strokeColor, lineWidth: HarvestDesignSystem.Layout.hairline)
            }
        if style.shadowOpacity > 0 {
            card
                .compositingGroup()
                .shadow(color: Color.black.opacity(style.shadowOpacity), radius: 10, y: 4)
        } else {
            card
        }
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
                    .frame(width: 38, height: 38)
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
                isSelected ? color.opacity(0.13) : HarvestDesignSystem.Palette.subtleFill,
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
        .buttonStyle(.plain)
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
