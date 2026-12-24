import SwiftUI

/// Back, title and the page's own buttons, in two pieces of glass so the page shows through between them.
struct ReaderTopBar<MenuContent: View>: View {
    let desk: DeskStyle
    let title: String
    let subtitle: String
    let bookmarked: Bool
    let canSearch: Bool
    let onClose: () -> Void
    let onTitle: () -> Void
    let onSearch: () -> Void
    let onBookmark: () -> Void
    @ViewBuilder let menu: () -> MenuContent

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(desk.ink)
                        .frame(width: 42, height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(L10n.back)
                Button(action: onTitle) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(DuoFont.title(14)).foregroundStyle(desk.ink).lineLimit(1)
                        if !subtitle.isEmpty, subtitle != title {
                            Text(subtitle).font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1)
                        }
                    }
                    .frame(height: 46)
                    .padding(.trailing, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                .accessibilityHint(L10n.chapters)
            }
            .deskGlass(desk, in: Capsule())
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if canSearch { icon("magnifyingglass", L10n.search, action: onSearch) }
                icon(bookmarked ? "bookmark.fill" : "bookmark", bookmarked ? L10n.removeBookmark : L10n.addBookmark, tint: bookmarked, action: onBookmark)
                Menu(content: menu) { glyph("ellipsis") }
                    .accessibilityLabel(L10n.t("表示と設定", "View and settings"))
            }
            .padding(.horizontal, 4)
            .deskGlass(desk, in: Capsule())
        }
    }

    private func glyph(_ name: String, tint: Bool = false) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(tint ? Color(red: 0.86, green: 0.26, blue: 0.24) : desk.ink)
            .frame(width: 40, height: 46)
            .contentShape(Rectangle())
    }

    private func icon(_ name: String, _ label: String, tint: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { glyph(name, tint: tint) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(label)
    }
}

/// The scrubber with page buttons at its ends, and one row of tools.
struct ReaderBottomBar: View {
    let desk: DeskStyle
    let paper: Color
    @ObservedObject var controller: CurlController
    let rtl: Bool
    let haptics: Bool
    let listening: Bool
    /// Time or pages left, in words.
    let remaining: String
    /// Two books side by side leave no room for more than contents.
    var tools = true
    var link: PageLink?
    @Binding var dragged: Int?
    let onJump: (Int) -> Void
    let onContents: () -> Void
    let onPanel: (ReaderSheet) -> Void
    /// Whether a panel hangs from its button right now.
    let hanging: (ReaderSheet) -> Binding<Bool>
    let panel: (ReaderSheet) -> AnyView

    private var label: String {
        if let d = dragged { return "\(d + 1) / \(controller.pageCount)" }
        let v = controller.visiblePages
        let shown = v.lowerBound == v.upperBound ? "\(v.lowerBound + 1)" : "\(v.lowerBound + 1)–\(v.upperBound + 1)"
        return "\(shown) / \(controller.pageCount)"
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                step(rtl ? 1 : -1, "chevron.left")
                PageScrubber(desk: desk, paper: paper, controller: controller, page: controller.page, count: controller.pageCount,
                             chapters: controller.chapters, rtl: rtl, spread: controller.spread, haptics: haptics, dragged: $dragged, onCommit: onJump)
                step(rtl ? -1 : 1, "chevron.right")
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(DuoFont.caption(13)).monospacedDigit().foregroundStyle(desk.ink)
                    if !remaining.isEmpty {
                        Text(remaining).font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.76))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.leading, 6)
                Spacer(minLength: 4)
                if let link { LinkButton(desk: desk, link: link) }
                GlyphButton(desk: desk, systemName: "list.bullet", label: L10n.chapters, action: onContents)
                if tools {
                    GlyphButton(desk: desk, systemName: "headphones", label: L10n.t("聴く・自動", "Listen and auto-turn"), active: listening) { onPanel(.listen) }
                        .popover(isPresented: hanging(.listen)) { panel(.listen) }
                }
                GlyphButton(desk: desk, systemName: "textformat.size", label: L10n.t("見た目", "Look")) { onPanel(.look) }
                    .popover(isPresented: hanging(.look)) { panel(.look) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 9)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func step(_ direction: Int, _ symbol: String) -> some View {
        let possible = direction > 0 ? controller.nextPageAvailable() : controller.previousPageAvailable()
        return Button { _ = controller.turn(direction: direction) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(desk.ink.opacity(possible ? 0.85 : 0.28))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!possible)
        .accessibilityLabel(direction > 0 ? L10n.nextPage : L10n.previousPage)
    }
}

/// Couples the two books of a comparison, so that turning one turns the other.
private struct LinkButton: View {
    let desk: DeskStyle
    @ObservedObject var link: PageLink

    var body: some View {
        GlyphButton(desk: desk, systemName: "link", label: L10n.t("2冊をいっしょにめくる", "Turn both books together"), active: link.on) { link.on.toggle() }
    }
}

/// A small floating strip: the way back after a jump, or the steps through search results.
struct ReaderPill<Content: View>: View {
    let desk: DeskStyle
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .font(DuoFont.caption(13))
            .foregroundStyle(desk.ink)
            .padding(.horizontal, 6)
            .frame(height: 42)
            .deskGlass(desk, in: Capsule(), interactive: true)
    }
}

struct PillButton: View {
    let desk: DeskStyle
    let systemName: String
    let label: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(desk.ink.opacity(enabled ? 0.95 : 0.3))
                .frame(width: 34, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
