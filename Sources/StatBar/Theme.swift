import SwiftUI

struct VisualThemeSpec {
    let theme: AppTheme
    let accent: Color
    let secondaryAccent: Color
    let cardBackground: Color
    let cardBorder: Color
    let sidebarBackground: Color
    let headerBackground: Color
    let cornerRadius: CGFloat
    let preferredColorScheme: ColorScheme?
    let useMonospace: Bool
    let previewColors: [Color]
    let nsAccent: NSColor

    static func spec(for theme: AppTheme) -> VisualThemeSpec {
        switch theme {
        case .frostGlass:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.30, green: 0.56, blue: 0.78),
                secondaryAccent: Color(red: 0.42, green: 0.72, blue: 0.76),
                cardBackground: Color(nsColor: .controlBackgroundColor).opacity(0.68),
                cardBorder: Color.primary.opacity(0.09),
                sidebarBackground: Color(nsColor: .underPageBackgroundColor).opacity(0.45),
                headerBackground: Color(nsColor: .windowBackgroundColor).opacity(0.55),
                cornerRadius: 11,
                preferredColorScheme: nil,
                useMonospace: false,
                previewColors: [Color(red: 0.78, green: 0.87, blue: 0.95), Color(red: 0.30, green: 0.56, blue: 0.78), Color(red: 0.16, green: 0.22, blue: 0.30)],
                nsAccent: NSColor(red: 0.30, green: 0.56, blue: 0.78, alpha: 1)
            )
        case .midnightObsidian:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.22, green: 0.82, blue: 0.96),
                secondaryAccent: Color(red: 0.52, green: 0.46, blue: 0.98),
                cardBackground: Color(red: 0.11, green: 0.12, blue: 0.16).opacity(0.88),
                cardBorder: Color(red: 0.28, green: 0.78, blue: 0.96).opacity(0.18),
                sidebarBackground: Color(red: 0.06, green: 0.07, blue: 0.10).opacity(0.92),
                headerBackground: Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.90),
                cornerRadius: 12,
                preferredColorScheme: .dark,
                useMonospace: false,
                previewColors: [Color(red: 0.06, green: 0.07, blue: 0.10), Color(red: 0.22, green: 0.82, blue: 0.96), Color(red: 0.52, green: 0.46, blue: 0.98)],
                nsAccent: NSColor(red: 0.22, green: 0.82, blue: 0.96, alpha: 1)
            )
        case .auroraMesh:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.36, green: 0.74, blue: 0.72),
                secondaryAccent: Color(red: 0.64, green: 0.48, blue: 0.92),
                cardBackground: Color(nsColor: .controlBackgroundColor).opacity(0.62),
                cardBorder: Color.white.opacity(0.18),
                sidebarBackground: Color(nsColor: .underPageBackgroundColor).opacity(0.32),
                headerBackground: Color.clear,
                cornerRadius: 13,
                preferredColorScheme: nil,
                useMonospace: false,
                previewColors: [Color(red: 0.18, green: 0.62, blue: 0.66), Color(red: 0.52, green: 0.36, blue: 0.84), Color(red: 0.24, green: 0.46, blue: 0.82)],
                nsAccent: NSColor(red: 0.36, green: 0.74, blue: 0.72, alpha: 1)
            )
        case .warmPaper:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.80, green: 0.38, blue: 0.24),
                secondaryAccent: Color(red: 0.64, green: 0.49, blue: 0.34),
                cardBackground: Color(red: 0.99, green: 0.98, blue: 0.95).opacity(0.92),
                cardBorder: Color(red: 0.45, green: 0.38, blue: 0.30).opacity(0.14),
                sidebarBackground: Color(red: 0.94, green: 0.91, blue: 0.86).opacity(0.88),
                headerBackground: Color(red: 0.96, green: 0.94, blue: 0.90).opacity(0.92),
                cornerRadius: 10,
                preferredColorScheme: .light,
                useMonospace: false,
                previewColors: [Color(red: 0.96, green: 0.94, blue: 0.90), Color(red: 0.80, green: 0.38, blue: 0.24), Color(red: 0.42, green: 0.34, blue: 0.26)],
                nsAccent: NSColor(red: 0.80, green: 0.38, blue: 0.24, alpha: 1)
            )
        case .solarAmber:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.96, green: 0.68, blue: 0.24),
                secondaryAccent: Color(red: 0.92, green: 0.44, blue: 0.28),
                cardBackground: Color(red: 0.14, green: 0.12, blue: 0.10).opacity(0.90),
                cardBorder: Color(red: 0.96, green: 0.68, blue: 0.24).opacity(0.18),
                sidebarBackground: Color(red: 0.09, green: 0.08, blue: 0.07).opacity(0.94),
                headerBackground: Color(red: 0.11, green: 0.09, blue: 0.08).opacity(0.92),
                cornerRadius: 12,
                preferredColorScheme: .dark,
                useMonospace: false,
                previewColors: [Color(red: 0.10, green: 0.08, blue: 0.07), Color(red: 0.96, green: 0.68, blue: 0.24), Color(red: 0.92, green: 0.44, blue: 0.28)],
                nsAccent: NSColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 1)
            )
        case .terminalMono:
            return VisualThemeSpec(
                theme: theme,
                accent: Color(red: 0.24, green: 0.90, blue: 0.52),
                secondaryAccent: Color(red: 0.16, green: 0.68, blue: 0.44),
                cardBackground: Color(red: 0.06, green: 0.09, blue: 0.08).opacity(0.92),
                cardBorder: Color(red: 0.24, green: 0.90, blue: 0.52).opacity(0.24),
                sidebarBackground: Color(red: 0.04, green: 0.06, blue: 0.05).opacity(0.96),
                headerBackground: Color(red: 0.05, green: 0.08, blue: 0.06).opacity(0.95),
                cornerRadius: 6,
                preferredColorScheme: .dark,
                useMonospace: true,
                previewColors: [Color(red: 0.04, green: 0.06, blue: 0.05), Color(red: 0.24, green: 0.90, blue: 0.52), Color(red: 0.10, green: 0.32, blue: 0.20)],
                nsAccent: NSColor(red: 0.24, green: 0.90, blue: 0.52, alpha: 1)
            )
        }
    }
}

private struct ThemeSpecKey: EnvironmentKey {
    static let defaultValue = VisualThemeSpec.spec(for: .frostGlass)
}

extension EnvironmentValues {
    var themeSpec: VisualThemeSpec {
        get { self[ThemeSpecKey.self] }
        set { self[ThemeSpecKey.self] = newValue }
    }
}

struct ThemeBackdropView: View {
    let spec: VisualThemeSpec

    var body: some View {
        ZStack {
            switch spec.theme {
            case .frostGlass:
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(
                    colors: [spec.accent.opacity(0.06), Color.clear, spec.secondaryAccent.opacity(0.05)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            case .midnightObsidian:
                Color(red: 0.05, green: 0.06, blue: 0.09)
                RadialGradient(
                    colors: [spec.accent.opacity(0.14), Color.clear],
                    center: .topTrailing, startRadius: 10, endRadius: 420
                )
                RadialGradient(
                    colors: [spec.secondaryAccent.opacity(0.12), Color.clear],
                    center: .bottomLeading, startRadius: 10, endRadius: 380
                )
            case .auroraMesh:
                Color(nsColor: .windowBackgroundColor)
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.56, blue: 0.62).opacity(0.24),
                        Color(red: 0.42, green: 0.30, blue: 0.78).opacity(0.20),
                        Color(red: 0.18, green: 0.44, blue: 0.76).opacity(0.18)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(red: 0.30, green: 0.82, blue: 0.74).opacity(0.22), Color.clear],
                    center: .topLeading, startRadius: 20, endRadius: 400
                )
                RadialGradient(
                    colors: [Color(red: 0.72, green: 0.44, blue: 0.88).opacity(0.18), Color.clear],
                    center: .bottomTrailing, startRadius: 20, endRadius: 420
                )
            case .warmPaper:
                Color(red: 0.96, green: 0.94, blue: 0.90)
                LinearGradient(
                    colors: [Color(red: 0.98, green: 0.96, blue: 0.92), Color(red: 0.94, green: 0.91, blue: 0.86)],
                    startPoint: .top, endPoint: .bottom
                )
            case .solarAmber:
                Color(red: 0.08, green: 0.07, blue: 0.06)
                RadialGradient(
                    colors: [spec.accent.opacity(0.15), Color.clear],
                    center: .topTrailing, startRadius: 15, endRadius: 430
                )
                RadialGradient(
                    colors: [spec.secondaryAccent.opacity(0.10), Color.clear],
                    center: .bottomLeading, startRadius: 15, endRadius: 360
                )
            case .terminalMono:
                Color(red: 0.03, green: 0.05, blue: 0.04)
                LinearGradient(
                    colors: [spec.accent.opacity(0.08), Color.clear],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

struct ThemedCardModifier: ViewModifier {
    @Environment(\.themeSpec) private var spec

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
        content
            .padding(12)
            .background {
                if spec.theme == .auroraMesh || spec.theme == .frostGlass {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(spec.cardBackground.opacity(0.45)))
                } else {
                    shape.fill(spec.cardBackground)
                }
            }
            .overlay(shape.stroke(spec.cardBorder, lineWidth: 1))
    }
}

extension View {
    func themedCard() -> some View {
        modifier(ThemedCardModifier())
    }
}

struct CircularGaugeView: View {
    let title: String
    let valueText: String
    let subtitle: String
    let progress: Double
    let tint: Color
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 6.5)
                Circle()
                    .trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(
                        AngularGradient(colors: [tint.opacity(0.65), tint], center: .center),
                        style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: progress)
                VStack(spacing: 1) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(valueText)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(width: 72, height: 72)

            VStack(spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .themedCard()
    }
}
