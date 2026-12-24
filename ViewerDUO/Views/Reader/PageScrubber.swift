import SwiftUI
import UIKit

/// One small page picture; asks for itself and shows blank paper until it has been drawn.
struct PageThumb: View {
    @ObservedObject var store: ThumbnailStore
    let page: Int
    let paper: Color

    var body: some View {
        ZStack {
            Rectangle().fill(paper)
            if let image = store.image(for: page) {
                Image(uiImage: image).resizable().interpolation(.medium)
            }
        }
        .aspectRatio(1 / max(0.3, store.aspect), contentMode: .fit)
        .onAppear { store.want(page) }
        .onChange(of: page) { _, p in store.want(p) }
        .onChange(of: store.revision) { _, _ in store.want(page) }
    }
}

/// Puts what it holds above the line: centred on the knob, but never past the edge of the screen.
/// (Alignment guides were meant to do this, and left the preview lying over the line it belongs above.)
private struct AboveKnob: Layout {
    let knob: CGFloat
    /// Room beside the line that may be used.
    let overhang: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            let left = min(max(-overhang, knob - size.width / 2), max(-overhang, bounds.width + overhang - size.width))
            view.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY - 12), anchor: .bottomLeading, proposal: .unspecified)
        }
    }
}

/// The line that stands for the whole book. While it is dragged, the pages under the finger show up above it;
/// moving the finger up slows it down, so single pages can be found in a thick book.
struct PageScrubber: View {
    let desk: DeskStyle
    let paper: Color
    let controller: CurlController
    let page: Int
    let count: Int
    let chapters: [Chapter]
    let rtl: Bool
    let spread: Bool
    let haptics: Bool
    /// Room beside the line that the preview may use.
    var overhang: CGFloat = 60
    @Binding var dragged: Int?
    let onCommit: (Int) -> Void

    @State private var value: Double?
    @State private var lastX: CGFloat = 0
    @State private var speed: Double = 1

    private var last: Int { max(1, count - 1) }
    private var shown: Double { min(max(0, value ?? Double(page)), Double(last)) }

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let x = position(shown, width: w)
            ZStack(alignment: .leading) {
                track(width: w, knob: x)
                Circle()
                    .fill(desk.accent)
                    .overlay(Circle().stroke(.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .frame(width: value == nil ? 17 : 24, height: value == nil ? 17 : 24)
                    .position(x: x, y: geo.size.height / 2)
            }
            .contentShape(Rectangle().inset(by: -10))
            .gesture(drag(width: w))
            .overlay {
                AboveKnob(knob: x, overhang: overhang) {
                    if value != nil {
                        ScrubBubble(desk: desk, paper: paper, controller: controller, page: Int(shown.rounded()), count: count,
                                    chapter: chapter(at: Int(shown.rounded()))?.title, rtl: rtl, spread: spread, slow: speed < 1)
                            .allowsHitTesting(false)
                            .transition(.scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .frame(height: 34)
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: value == nil)
        .onChange(of: count, initial: true) { _, n in
            if ScreenshotMode.target == "scrub", n > 1 { value = Double(n) * 0.62 }
        }
        .accessibilityElement()
        .accessibilityLabel(L10n.page)
        .accessibilityValue("\(page + 1) / \(count)")
        .accessibilityAdjustableAction { direction in
            let step = max(1, count / 20)
            onCommit(min(max(0, page + (direction == .increment ? step : -step)), last))
        }
    }

    private func position(_ v: Double, width: CGFloat) -> CGFloat {
        let f = CGFloat(v / Double(last))
        return (rtl ? 1 - f : f) * width
    }

    private func track(width: CGFloat, knob: CGFloat) -> some View {
        let height: CGFloat = value == nil ? 4 : 7
        return ZStack(alignment: rtl ? .trailing : .leading) {
            Capsule().fill(desk.ink.opacity(0.20)).frame(height: height)
            Capsule().fill(desk.accent).frame(width: max(height, rtl ? width - knob : knob), height: height)
            // Chapters show as small notches, unless there are so many that they would run together.
            if chapters.count > 1, CGFloat(chapters.count) < width / 7 {
                ForEach(chapters.filter { $0.depth == 0 && $0.page > 0 }) { ch in
                    Capsule()
                        .fill(Double(ch.page) <= shown ? desk.onAccent.opacity(0.65) : desk.ink.opacity(0.55))
                        .frame(width: 2, height: height + 2)
                        .position(x: position(Double(ch.page), width: width), y: 17)
                }
            }
        }
        .frame(width: width, height: 34)
    }

    private func chapter(at p: Int) -> Chapter? { chapters.last { $0.page <= p } }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if value == nil {
                    lastX = g.location.x
                    // Near the knob the drag picks it up; anywhere else the knob comes to the finger.
                    if abs(g.location.x - position(Double(page), width: width)) > 26 {
                        let f = Double(min(max(0, g.location.x / width), 1))
                        value = (rtl ? 1 - f : f) * Double(last)
                    } else {
                        value = Double(page)
                    }
                    dragged = Int(shown.rounded())
                    return
                }
                let lift = -g.location.y
                speed = lift < 60 ? 1 : lift < 130 ? 0.3 : 0.08
                let step = Double((g.location.x - lastX) / width) * Double(last) * speed * (rtl ? -1 : 1)
                lastX = g.location.x
                let before = chapter(at: Int(shown.rounded()))?.id
                value = min(max(0, shown + step), Double(last))
                let now = Int(shown.rounded())
                if haptics, before != chapter(at: now)?.id { UISelectionFeedbackGenerator().selectionChanged() }
                if dragged != now { dragged = now }
            }
            .onEnded { _ in
                let target = Int(shown.rounded())
                value = nil
                speed = 1
                dragged = nil
                if target != page { onCommit(target) }
            }
    }
}

private struct ScrubBubble: View {
    let desk: DeskStyle
    let paper: Color
    let controller: CurlController
    let page: Int
    let count: Int
    let chapter: String?
    let rtl: Bool
    let spread: Bool
    let slow: Bool

    /// The pages that would lie open, from left to right.
    private var pages: [Int] {
        guard spread else { return [page] }
        let s = controller.engine.slots(forPage: page)
        return rtl ? [s.second, s.first] : [s.first, s.second]
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 0) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                    Group {
                        if p >= 0, p < count {
                            PageThumb(store: controller.thumbs, page: p, paper: paper)
                        } else {
                            Color.clear.aspectRatio(1 / max(0.3, controller.thumbs.aspect), contentMode: .fit)
                        }
                    }
                    .frame(width: spread ? 86 : 116)
                    .overlay(alignment: i == 0 ? .trailing : .leading) {
                        // The gutter of the open book.
                        if pages.count == 2 {
                            LinearGradient(colors: [.black.opacity(0.22), .clear], startPoint: i == 0 ? .trailing : .leading, endPoint: i == 0 ? .leading : .trailing)
                                .frame(width: 12)
                        }
                    }
                }
            }
            .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
            VStack(spacing: 1) {
                if let chapter {
                    Text(chapter).font(DuoFont.title(12)).foregroundStyle(desk.ink).lineLimit(1).frame(maxWidth: 176)
                }
                Text("\(page + 1) / \(count)").font(DuoFont.caption(12)).monospacedDigit().foregroundStyle(desk.ink.opacity(0.72))
                if slow {
                    Text(L10n.t("ゆっくり送り", "Fine scrubbing")).font(DuoFont.caption(10)).foregroundStyle(desk.accent)
                }
            }
        }
        .padding(10)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
