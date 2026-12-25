import SwiftUI
import UIKit

/// How iPhone Duo is folded right now, seen from the reader.
enum Fold: Equatable {
    case none
    /// Half closed like a book: the fold runs from top to bottom at `x`.
    case spine(x: CGFloat, gap: CGFloat)
    /// Standing on a table like a laptop: the page above the fold, `below` points of display under it.
    case desk(gap: CGFloat, below: CGFloat)
}

/// Fills the reader and reports where the fold crosses it.
struct FoldReader: UIViewRepresentable {
    @Binding var fold: Fold

    func makeUIView(context: Context) -> FoldView {
        let v = FoldView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.onChange = { fold = $0 }
        return v
    }

    func updateUIView(_ view: FoldView, context: Context) {
        view.onChange = { fold = $0 }
        view.read()
    }

    final class FoldView: UIView {
        var onChange: ((Fold) -> Void)?
        private var last: Fold = .none

        override init(frame: CGRect) {
            super.init(frame: frame)
            #if DUO_HINGE_SDK
            if #available(iOS 27.1, *) {
                addInteraction(UIHingeInteraction { [weak self] _, _ in self?.read() })
            }
            #endif
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            read()
        }

        func read() {
            let now = current()
            guard now != last else { return }
            last = now
            // Never while SwiftUI is still working out the layout this was called from.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.last == now else { return }
                self.onChange?(now)
            }
        }

        private func current() -> Fold {
            guard bounds.width > 200, bounds.height > 200 else { return .none }
            switch ScreenshotMode.fold {
            case "desk": return .desk(gap: 24, below: (bounds.height / 2 - 12).rounded())
            case "spine": return .spine(x: (bounds.width / 2).rounded(), gap: 24)
            default: break
            }
            #if DUO_HINGE_SDK
            if #available(iOS 27.1, *) {
                for r in reservedRegions(kind: .division) where r.isActive {
                    let f = r.frame
                    if f.height >= f.width {
                        guard f.midX > bounds.minX + 120, f.midX < bounds.maxX - 120 else { continue }
                        return .spine(x: f.midX - bounds.minX, gap: f.width + r.margins.left + r.margins.right)
                    }
                    let gap = f.height + r.margins.top + r.margins.bottom
                    let below = bounds.maxY - f.midY - gap / 2
                    guard below > 180, f.midY - bounds.minY - gap / 2 > 180 else { continue }
                    return .desk(gap: gap, below: below)
                }
            }
            #endif
            return .none
        }
    }
}

/// The half of iPhone Duo that lies on the table: a large pad to turn pages on without covering them, and every control
/// within reach of the thumbs.
struct DeskControls: View {
    enum Action {
        case close, contents, search, bookmark
        case panel(ReaderSheet)
        case jump(Int)
    }

    let desk: DeskStyle
    let paper: Color
    @ObservedObject var controller: CurlController
    let title: String
    let chapter: String
    let rtl: Bool
    let haptics: Bool
    let bookmarked: Bool
    let remaining: String
    let listening: Bool
    @Binding var dragged: Int?
    let act: (Action) -> Void
    /// Whether a panel hangs from its button right now.
    let hanging: (ReaderSheet) -> Binding<Bool>
    let panel: (ReaderSheet) -> AnyView
    @State private var turning = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                GlyphButton(desk: desk, systemName: "chevron.left", label: L10n.back, size: 44) { act(.close) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DuoFont.title(17)).foregroundStyle(desk.ink).lineLimit(1)
                    Text([chapter, remaining].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if controller.supportsSearch { GlyphButton(desk: desk, systemName: "magnifyingglass", label: L10n.search, size: 44) { act(.search) } }
                GlyphButton(desk: desk, systemName: bookmarked ? "bookmark.fill" : "bookmark", label: bookmarked ? L10n.removeBookmark : L10n.addBookmark,
                            size: 44, active: bookmarked) { act(.bookmark) }
                GlyphButton(desk: desk, systemName: "list.bullet", label: L10n.chapters, size: 44) { act(.contents) }
                GlyphButton(desk: desk, systemName: "headphones", label: L10n.t("聴く・自動", "Listen and auto-turn"), size: 44, active: listening) { act(.panel(.listen)) }
                    .popover(isPresented: hanging(.listen)) { panel(.listen) }
                GlyphButton(desk: desk, systemName: "textformat.size", label: L10n.t("見た目", "Look"), size: 44) { act(.panel(.look)) }
                    .popover(isPresented: hanging(.look)) { panel(.look) }
            }
            pad
            PageScrubber(desk: desk, paper: paper, controller: controller, page: controller.page, count: controller.pageCount, chapters: controller.chapters,
                         rtl: rtl, spread: controller.spread, haptics: haptics, overhang: 0, dragged: $dragged) { act(.jump($0)) }
                .padding(.horizontal, 10)
            Text("\((dragged ?? controller.visiblePages.upperBound) + 1) / \(controller.pageCount)")
                .font(DuoFont.caption(13)).monospacedDigit().foregroundStyle(desk.ink.opacity(0.75))
        }
        .padding(16)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Works like the page itself: the sheet above follows the finger moving down here.
    private var pad: some View {
        GeometryReader { geo in
            let area = controller.engine.layout.viewSize
            let sx = area.width / max(1, geo.size.width), sy = area.height / max(1, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(desk.ink.opacity(turning ? 0.12 : 0.07))
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(desk.ink.opacity(0.12), lineWidth: 0.8)
                HStack {
                    Image(systemName: "chevron.compact.left")
                    Spacer()
                    Label(L10n.t("ここをなぞってめくる", "Swipe here to turn pages"), systemImage: "hand.draw").font(DuoFont.caption(13))
                    Spacer()
                    Image(systemName: "chevron.compact.right")
                }
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(desk.ink.opacity(turning ? 0.2 : 0.42))
                .padding(.horizontal, 18)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        if !turning {
                            turning = controller.panBegan(at: CGPoint(x: v.startLocation.x * sx, y: v.startLocation.y * sy),
                                                          moving: CGPoint(x: v.translation.width * sx, y: v.translation.height * sy))
                        }
                        if turning { controller.panMoved(to: CGPoint(x: v.location.x * sx, y: v.location.y * sy)) }
                    }
                    .onEnded { v in
                        if turning { controller.panEnded(velocity: CGPoint(x: v.velocity.width * sx, y: v.velocity.height * sy)) }
                        turning = false
                    }
            )
            .simultaneousGesture(SpatialTapGesture().onEnded { v in
                let right = v.location.x > geo.size.width / 2
                _ = controller.turn(direction: right != rtl ? 1 : -1)
            })
        }
        .frame(minHeight: 70)
        .accessibilityHidden(true)
    }
}
