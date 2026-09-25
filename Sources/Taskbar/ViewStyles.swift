import SwiftUI

struct HoverReader<Content: View>: View {
    @State private var isHovering = false
    private let content: (Bool) -> Content

    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = content
    }

    var body: some View {
        content(isHovering)
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

enum CapsuleProminence {
    case primary
    case subtle
}

struct CapsuleButtonStyle: ButtonStyle {
    var prominence: CapsuleProminence = .subtle

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, prominence: prominence)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let prominence: CapsuleProminence
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HoverReader { isHovering in
                configuration.label
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(prominence == .primary ? Color.white : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(background(isHovering: isHovering))
                    .opacity(isEnabled ? 1 : 0.4)
                    .scaleEffect(configuration.isPressed ? 0.97 : 1)
                    .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            }
        }

        @ViewBuilder
        private func background(isHovering: Bool) -> some View {
            switch prominence {
            case .primary:
                Capsule()
                    .fill(Theme.accentFill)
                    .brightness(configuration.isPressed ? -0.12 : (isHovering ? -0.05 : 0))
            case .subtle:
                Capsule()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : (isHovering ? 0.09 : 0.055)))
            }
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 28
    var isDestructive: Bool = false
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, size: size, isDestructive: isDestructive, tint: tint)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let size: CGFloat
        let isDestructive: Bool
        let tint: Color?
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HoverReader { isHovering in
                configuration.label
                    .iconCircle(
                        size: size,
                        isHovering: isHovering,
                        isPressed: configuration.isPressed,
                        isDestructive: isDestructive,
                        tint: tint
                    )
                    .opacity(isEnabled ? 1 : 0.35)
            }
        }
    }
}

// Menu は ButtonStyle を受け取れないため、同じ見た目をラベルへ直接適用する
struct IconHoverBackground: ViewModifier {
    func body(content: Content) -> some View {
        HoverReader { isHovering in
            content.iconCircle(size: 28, isHovering: isHovering)
        }
    }
}

struct PillLabel: View {
    var icon: String? = nil
    var dotColor: Color? = nil
    let title: String
    var tint: Color? = nil
    var showsChevron = false

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
            }

            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }

            Text(title)
                .font(.system(size: 11, weight: tint == nil ? .medium : .semibold))
                .monospacedDigit()
                .lineLimit(1)

            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .opacity(0.7)
            }
        }
        .foregroundStyle(tint ?? Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint?.opacity(0.12) ?? Theme.controlFill, in: Capsule())
    }
}

extension View {
    // .borderlessButton の Menu はラベルを文字とアイコンだけに変換し、背景・枠・ホバー装飾を捨てる
    func labelStyledMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }

    func iconCircle(
        size: CGFloat,
        isHovering: Bool,
        isPressed: Bool = false,
        isDestructive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        let iconColor: Color = tint ?? ((isDestructive && isHovering) ? .red : (isHovering ? .primary : .secondary))
        let fillColor: Color
        if isPressed {
            fillColor = isDestructive ? Color.red.opacity(0.18) : Color.primary.opacity(0.12)
        } else if isHovering {
            fillColor = isDestructive ? Color.red.opacity(0.12) : Theme.hoverFill
        } else {
            fillColor = .clear
        }

        return foregroundStyle(iconColor)
            .frame(width: size, height: size)
            .background(Circle().fill(fillColor))
            .contentShape(Circle())
    }

    func cardSurface(cornerRadius: CGFloat = 16, strokeColor: Color? = nil) -> some View {
        background(Theme.cardFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(strokeColor ?? Theme.cardStroke, lineWidth: 1)
            )
    }
}
