import SwiftUI
import UIKit

/// What can be done with the selected words.
struct InkActions {
    var mark: (Highlight.Ink) -> Void
    var note: () -> Void
    var copy: () -> Void
    var card: () -> Void
    var define: () -> Void
    var translate: () -> Void
    var find: () -> Void
    var speak: () -> Void
}

/// Selection, spoken sentence, search hit and magnifying glass, drawn over the page view in its own coordinates.
struct PageInkOverlay: View {
    @ObservedObject var ink: PageInk
    let controller: CurlController
    let desk: DeskStyle
    let actions: InkActions
    /// Distance from the finger to the handle it picked up, so the handle does not jump under the finger.
    @State private var grab: CGSize?

    static let space = "duo.page"

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let p = ink.spoken {
                    PassageShape(rects: p.rects)
                        .fill(desk.accent.opacity(0.26))
                        .allowsHitTesting(false)
                }
                if let p = ink.found {
                    FoundGlow(passage: p, color: desk.accent)
                        .id("\(p.page)-\(p.range.location)")
                        .allowsHitTesting(false)
                }
                if let s = ink.selection, let first = s.rects.first, let last = s.rects.last {
                    PassageShape(rects: s.rects)
                        .fill(desk.accent.opacity(0.32))
                        .allowsHitTesting(false)
                    if ink.settled {
                        handle(s, line: first, start: true)
                        handle(s, line: last, start: false)
                        if grab == nil {
                            SelectionMenu(desk: desk, actions: actions)
                                .position(menuCenter(for: s, in: geo.size))
                                .transition(.scale(scale: 0.86).combined(with: .opacity))
                        }
                    }
                }
                if let l = ink.lens {
                    MagnifierLens(lens: l, area: geo.size)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .coordinateSpace(name: Self.space)
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: ink.settled)
        .animation(.easeOut(duration: 0.16), value: grab == nil)
    }

    private func handle(_ s: PageInk.Passage, line r: CGRect, start: Bool) -> some View {
        // A bar at the edge of the words with a knob at one end; lying down in vertical writing.
        let bar = s.vertical ? CGSize(width: r.width + 6, height: 2.4) : CGSize(width: 2.4, height: r.height + 3)
        let at = s.vertical ? CGPoint(x: r.midX, y: start ? r.minY - 1 : r.maxY + 1)
                            : CGPoint(x: start ? r.minX - 1 : r.maxX + 1, y: r.midY)
        let knob = s.vertical ? CGSize(width: start ? bar.width / 2 : -bar.width / 2, height: 0)
                              : CGSize(width: 0, height: start ? -bar.height / 2 : bar.height / 2)
        return ZStack {
            RoundedRectangle(cornerRadius: 1.2).frame(width: bar.width, height: bar.height)
            Circle().frame(width: 12, height: 12).offset(knob)
        }
        .foregroundStyle(desk.accent)
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
        .frame(width: 48, height: 48)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { v in
                    let g = grab ?? CGSize(width: at.x - v.startLocation.x, height: at.y - v.startLocation.y)
                    if grab == nil { grab = g }
                    controller.moveSelection(start: start, to: CGPoint(x: v.location.x + g.width, y: v.location.y + g.height))
                }
                .onEnded { _ in grab = nil }
        )
        .position(at)
        .accessibilityHidden(true)
    }

    private func menuCenter(for s: PageInk.Passage, in size: CGSize) -> CGPoint {
        let box = s.rects.dropFirst().reduce(s.rects[0]) { $0.union($1) }
        let half = min(SelectionMenu.width, size.width - 12) / 2
        let x = min(max(box.midX, half + 6), max(half + 6, size.width - half - 6))
        let above = box.minY - 46, below = box.maxY + 48
        if above > 30 { return CGPoint(x: x, y: above) }
        if below < size.height - 30 { return CGPoint(x: x, y: below) }
        return CGPoint(x: x, y: size.height / 2)
    }
}

/// The boxes of a passage as one shape, so boxes that touch do not darken each other.
struct PassageShape: Shape {
    let rects: [CGRect]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        for r in rects { p.addRoundedRect(in: r.insetBy(dx: -1.5, dy: -1), cornerSize: CGSize(width: 3, height: 3)) }
        return p
    }
}

private struct FoundGlow: View {
    let passage: PageInk.Passage
    let color: Color
    @State private var bright = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PassageShape(rects: passage.rects).fill(color.opacity(bright || reduceMotion ? 0.42 : 0.16))
            PassageShape(rects: passage.rects.map { $0.insetBy(dx: -2, dy: -2) })
                .stroke(color.opacity(0.9), lineWidth: 1.6)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.38).repeatCount(5, autoreverses: true)) { bright = true }
        }
    }
}

// MARK: - Menu

extension Highlight.Ink {
    var name: String {
        switch self {
        case .lemon: return L10n.t("黄色のマーカー", "Yellow marker")
        case .leaf: return L10n.t("緑のマーカー", "Green marker")
        case .sky: return L10n.t("青のマーカー", "Blue marker")
        case .rose: return L10n.t("桃色のマーカー", "Pink marker")
        case .line: return L10n.t("赤い傍線", "Red pen line")
        }
    }

    var color: Color { Color(PageDecor.color(self)) }
}

struct InkDot: View {
    let ink: Highlight.Ink
    var selected = false
    var size: CGFloat = 25
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if ink == .line {
                    Image(systemName: "underline")
                        .font(.system(size: size * 0.62, weight: .bold))
                        .foregroundStyle(ink.color)
                } else {
                    Circle().fill(ink.color)
                        .overlay(Circle().stroke(.black.opacity(0.12), lineWidth: 0.6))
                }
            }
            .frame(width: size, height: size)
            .padding(4)
            .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.75 : 0), lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.82))
        .accessibilityLabel(ink.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SelectionMenu: View {
    let desk: DeskStyle
    let actions: InkActions
    static let width: CGFloat = 318

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Highlight.Ink.allCases, id: \.self) { ink in
                InkDot(ink: ink) { actions.mark(ink) }
            }
            Rectangle().fill(desk.ink.opacity(0.22)).frame(width: 1, height: 24).padding(.horizontal, 5)
            icon("doc.on.doc", L10n.t("コピー", "Copy"), actions.copy)
            icon("square.and.pencil", L10n.t("メモを書く", "Write a note"), actions.note)
            Menu {
                Button(action: actions.define) { Label(L10n.t("辞書で調べる", "Look up"), systemImage: "character.book.closed") }
                Button(action: actions.translate) { Label(L10n.t("翻訳", "Translate"), systemImage: "translate") }
                Button(action: actions.find) { Label(L10n.t("この本の中を検索", "Find in this book"), systemImage: "magnifyingglass") }
                Button(action: actions.speak) { Label(L10n.t("ここから読み上げ", "Read aloud from here"), systemImage: "speaker.wave.2") }
                Button(action: actions.card) { Label(L10n.t("一節カードを作る", "Make a quote card"), systemImage: "photo.artframe") }
            } label: {
                glyph("ellipsis")
            }
            .accessibilityLabel(L10n.t("その他", "More"))
        }
        .padding(.horizontal, 10)
        .frame(width: Self.width, height: 48)
        .deskGlass(desk, in: Capsule(), interactive: true)
    }

    private func glyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(desk.ink)
            .frame(width: 38, height: 44)
            .contentShape(Rectangle())
    }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { glyph(name) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(label)
    }
}

// MARK: - Magnifying glass

private struct MagnifierLens: View {
    let lens: PageInk.Lens
    let area: CGSize
    private let size: CGFloat = 184
    private let zoom: CGFloat = 2.3

    private var center: CGPoint {
        let half = size / 2
        let x = min(max(lens.point.x, half + 4), max(half + 4, area.width - half - 4))
        let above = lens.point.y - 62 - half
        return CGPoint(x: x, y: above > half - 20 ? above : lens.point.y + 74 + half)
    }

    var body: some View {
        let local = CGPoint(x: lens.point.x - lens.frame.minX, y: lens.point.y - lens.frame.minY)
        ZStack {
            Circle().fill(Color(white: 0.16))
            if let image = lens.image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: lens.frame.width * zoom, height: lens.frame.height * zoom)
                    .offset(x: (lens.frame.width / 2 - local.x) * zoom, y: (lens.frame.height / 2 - local.y) * zoom)
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        // The glass catches a little light at its rim.
        .overlay(Circle().stroke(LinearGradient(colors: [.white.opacity(0.75), .clear, .black.opacity(0.25)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 7).blur(radius: 3).clipShape(Circle()))
        .overlay(Circle().strokeBorder(
            AngularGradient(colors: [Color(red: 0.95, green: 0.82, blue: 0.52), Color(red: 0.55, green: 0.40, blue: 0.18),
                                     Color(red: 0.98, green: 0.88, blue: 0.62), Color(red: 0.60, green: 0.44, blue: 0.20),
                                     Color(red: 0.95, green: 0.82, blue: 0.52)], center: .center), lineWidth: 5))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        .position(center)
    }
}
