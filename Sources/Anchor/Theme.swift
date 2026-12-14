import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum AnchorPalette {
    static let bg = Color(hex: 0x070A10)
    static let bgLift = Color(hex: 0x0F1622)
    static let surface = Color(hex: 0x121A26)
    static let surfaceHi = Color(hex: 0x1A2432)
    static let stroke = Color(hex: 0x243141)
    static let strokeHi = Color(hex: 0x33445A)
    static let text = Color(hex: 0xE9F0F8)
    static let muted = Color(hex: 0x9FB3C9)
    static let faint = Color(hex: 0x74889E)
    static let accent = Color(hex: 0x35E0C8)
    static let accent2 = Color(hex: 0x6C8CFF)
    static let success = Color(hex: 0x3DDC97)
    static let warning = Color(hex: 0xFFB454)
    static let danger = Color(hex: 0xFF6B6B)
    static let info = Color(hex: 0x58B6FF)

    static let heroGradient = LinearGradient(colors: [accent, accent2],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
    static let backdrop = LinearGradient(colors: [bgLift, bg, bg],
                                         startPoint: .top, endPoint: .bottom)
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 14
    var glow: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [AnchorPalette.surfaceHi, AnchorPalette.surface],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    if let glow {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(RadialGradient(colors: [glow.opacity(0.16), .clear],
                                                 center: .topTrailing, startRadius: 4, endRadius: 190))
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [AnchorPalette.strokeHi, AnchorPalette.stroke],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let text: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(AnchorPalette.faint)
            Spacer()
            if let trailing, let action {
                Button(trailing, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AnchorPalette.faint)
            }
        }
    }
}

/// Breathing dot. A periodic timeline flips the target twice per cycle and the
/// render server interpolates between them; a per-frame animation timeline would
/// keep re-laying out the hosting view even while the popover is closed.
struct PulseDot: View {
    let color: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.8)) { ctx in
            let expanded = Int(ctx.date.timeIntervalSinceReferenceDate / 1.8) % 2 == 0
            ZStack {
                Circle().fill(color.opacity(expanded ? 0.08 : 0.30))
                    .frame(width: 12, height: 12)
                    .scaleEffect(expanded ? 1.7 : 0.8)
                Circle().fill(color).frame(width: 6, height: 6)
            }
            .frame(width: 12, height: 12)
            .animation(.easeInOut(duration: 1.8), value: expanded)
        }
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var pulsing: Bool = false
    var body: some View {
        HStack(spacing: 6) {
            if pulsing { PulseDot(color: color) } else {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.12)))
        .overlay(Capsule().strokeBorder(color.opacity(0.32), lineWidth: 1))
    }
}

struct CapacityRing: View {
    let fraction: Double
    var size: CGFloat = 76
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle()
                .stroke(AnchorPalette.stroke.opacity(0.75), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.004, min(1, fraction)))
                .stroke(AnchorPalette.heroGradient,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: AnchorPalette.accent.opacity(0.45), radius: 6)
                .animation(.spring(response: 0.95, dampingFraction: 0.82), value: fraction)
        }
        .frame(width: size, height: size)
    }
}

struct AnchorSwitch: View {
    let isOn: Bool
    var tint: Color = AnchorPalette.accent
    var disabled: Bool = false
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [tint, tint.opacity(0.72)],
                                                            startPoint: .leading, endPoint: .trailing))
                               : AnyShapeStyle(AnchorPalette.stroke))
                    .frame(width: 40, height: 23)
                Circle()
                    .fill(Color.white)
                    .frame(width: 17, height: 17)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .padding(3)
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(isOn ? 0.18 : 0.06), lineWidth: 1))
            .opacity(disabled ? 0.45 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: isOn)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct ToggleRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    let isOn: Bool
    var badge: String? = nil
    var disabled: Bool = false
    let set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(isOn ? 0.18 : 0.08))
                    .frame(width: 30, height: 30)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isOn ? tint : AnchorPalette.faint)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(AnchorPalette.text)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AnchorPalette.warning)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(AnchorPalette.warning.opacity(0.14)))
                    }
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AnchorPalette.faint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            AnchorSwitch(isOn: isOn, tint: tint, disabled: disabled) { set(!isOn) }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = AnchorPalette.accent
    var compact: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0x06231F))
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .frame(maxWidth: compact ? nil : .infinity)
            .background(
                LinearGradient(colors: [tint, tint.opacity(0.78)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: tint.opacity(configuration.isPressed ? 0.15 : 0.35),
                    radius: configuration.isPressed ? 3 : 8, y: 2)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = AnchorPalette.text
    var compact: Bool = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .frame(maxWidth: compact ? nil : .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AnchorPalette.surfaceHi.opacity(configuration.isPressed ? 1 : 0.7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(AnchorPalette.stroke, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AnchorPalette.muted)
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.10 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AnchorPalette.stroke.opacity(0.8), lineWidth: 1)
            )
    }
}

struct LangButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(AnchorPalette.muted)
            .frame(width: 30, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.10 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AnchorPalette.stroke.opacity(0.8), lineWidth: 1)
            )
    }
}

struct MetaChip: View {
    let symbol: String
    let text: String
    var tint: Color = AnchorPalette.muted
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
            Text(text).font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7).padding(.vertical, 3.5)
        .background(Capsule().fill(tint.opacity(0.10)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.20), lineWidth: 1))
    }
}

struct EventRow: View {
    let event: AnchorEvent
    private static let tf: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: event.kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(event.kind.tint)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(event.displayTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(AnchorPalette.text.opacity(0.92))
                if !event.displayDetail.isEmpty {
                    Text(event.displayDetail)
                        .font(.system(size: 10))
                        .foregroundStyle(AnchorPalette.faint)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Text(Self.tf.string(from: event.date))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(AnchorPalette.faint.opacity(0.8))
        }
        .padding(.vertical, 5)
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, AnchorPalette.stroke, .clear],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(height: 1)
    }
}