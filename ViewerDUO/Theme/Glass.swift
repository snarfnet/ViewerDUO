import SwiftUI

extension View {
    /// The panels floating over desk and page: Liquid Glass where the system has it, frosted material before that.
    @ViewBuilder
    func deskGlass<S: InsettableShape>(_ desk: DeskStyle, in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            let tinted = Glass.regular.tint(desk.base.opacity(desk.isDark ? 0.38 : 0.30))
            glassEffect(interactive ? tinted.interactive() : tinted, in: shape)
        } else {
            background(shape.fill(.ultraThinMaterial))
                .overlay(shape.strokeBorder(desk.ink.opacity(0.14), lineWidth: 0.6))
                .shadow(color: .black.opacity(desk.isDark ? 0.35 : 0.16), radius: 12, y: 4)
        }
    }

    /// Background of a sheet or popover with words on it: the colour of the desk shows through, the page behind it does not.
    func deskPanel(_ desk: DeskStyle) -> some View {
        presentationBackground {
            ZStack {
                Rectangle().fill(.thickMaterial)
                desk.base.opacity(desk.isDark ? 0.58 : 0.32)
            }
        }
    }
}

extension View {
    /// A sheet with much to see takes the size of a page where there is room for it.
    @ViewBuilder
    func pageSized() -> some View {
        if #available(iOS 18.0, *) { presentationSizing(.page) } else { self }
    }

    /// Lists and forms lie on the desk too, not on grey.
    func onDesk(_ desk: DeskStyle) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
            .background { QuietDesk(desk: desk) }
    }
}

/// The desk where words are read off it: the same material with less contrast.
struct QuietDesk: View {
    let desk: DeskStyle

    var body: some View {
        DeskBackground(desk: desk)
            .overlay { (desk.isDark ? desk.shadow.opacity(0.56) : Color.white.opacity(0.52)).ignoresSafeArea() }
            .accessibilityHidden(true)
    }
}

extension DeskStyle {
    /// Rows of a form on the desk.
    var row: Color { isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.62) }
}

/// A round icon button for bars and panels.
struct GlyphButton: View {
    let desk: DeskStyle
    let systemName: String
    let label: String
    var size: CGFloat = 40
    var active = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) { GlyphLabel(desk: desk, systemName: systemName, size: size, active: active, enabled: enabled) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(label)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct GlyphLabel: View {
    let desk: DeskStyle
    let systemName: String
    var size: CGFloat = 40
    var active = false
    var enabled = true

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.43, weight: .medium))
            .foregroundStyle(active ? desk.accent : desk.ink.opacity(enabled ? 0.92 : 0.32))
            .frame(width: size, height: size)
            .background(Circle().fill(desk.ink.opacity(active ? 0.14 : 0.07)))
            .contentShape(Circle())
    }
}

/// Gives way a little under the finger.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.92
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// A pill that is either chosen or not.
struct Chip: View {
    let desk: DeskStyle
    let title: String
    var systemName: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemName { Image(systemName: systemName).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(DuoFont.caption(13)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(selected ? desk.onAccent : desk.ink.opacity(0.85))
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(Capsule().fill(selected ? desk.accent : desk.ink.opacity(0.09)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension DeskStyle {
    /// Text on a surface filled with the accent colour.
    var onAccent: Color { isDark ? Color(red: 0.15, green: 0.10, blue: 0.05) : .white }
}
