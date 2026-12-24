import SwiftUI
import UIKit

/// Knows where each cover is on the screen, without telling SwiftUI about every step of a scroll.
final class CoverPlaces {
    private final class Weak { weak var view: UIView?; init(_ v: UIView) { view = v } }
    private var views: [String: Weak] = [:]

    func register(_ id: String, _ view: UIView) { views[id] = Weak(view) }

    /// Where a book on the shelf of backs shows its face.
    static func face(_ id: String) -> String { "face-" + id }

    /// The place in window coordinates; nil when it is not on the screen. A book that shows its face is taken from there.
    func frame(of id: String) -> CGRect? { visible(Self.face(id)) ?? visible(id) }

    private func visible(_ id: String) -> CGRect? {
        guard let v = views[id]?.view, let window = v.window else { return nil }
        let r = v.convert(v.bounds, to: nil)
        guard r.width > 1, window.bounds.insetBy(dx: 0, dy: 30).intersects(r) else { return nil }
        return r
    }
}

/// Lies behind a cover and reports where it is.
struct PlaceMarker: UIViewRepresentable {
    let id: String
    let places: CoverPlaces

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        return v
    }

    func updateUIView(_ v: UIView, context: Context) { places.register(id, v) }
}

/// Takes a book from the shelf and opens its cover, or closes it and puts it back.
struct BookFlight: View {
    struct Path: Equatable {
        var book: Book
        /// The slot on the shelf that stays empty meanwhile.
        var slot: String
        var shelf: CGRect
        var table: CGRect
        var opening: Bool
    }

    let path: Path
    let rtl: Bool
    let onEnd: () -> Void
    @State private var away: Bool
    @State private var angle: Double

    init(path: Path, rtl: Bool, onEnd: @escaping () -> Void) {
        self.path = path
        self.rtl = rtl
        self.onEnd = onEnd
        _away = State(initialValue: !path.opening)
        _angle = State(initialValue: path.opening ? 0 : 150)
    }

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let r = away ? path.table : path.shelf
            SwingingCover(book: path.book, rtl: rtl, size: r.size, angle: angle)
                .shadow(color: .black.opacity(0.45), radius: away ? 22 : 5, x: 0, y: away ? 14 : 3)
                .position(x: r.midX - origin.x, y: r.midY - origin.y)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear(perform: fly)
    }

    private func fly() {
        if path.opening {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { away = true }
            withAnimation(.easeInOut(duration: 0.62).delay(0.24)) { angle = 180 } completion: { onEnd() }
        } else {
            withAnimation(.easeOut(duration: 0.30)) { angle = 0 }
            withAnimation(.spring(response: 0.44, dampingFraction: 0.90).delay(0.18)) { away = false } completion: { onEnd() }
        }
    }
}

/// A cover turning about its spine. Past the upright it shows its lining, then gives way to the page beneath.
private struct SwingingCover: View, Animatable {
    let book: Book
    let rtl: Bool
    let size: CGSize
    var angle: Double

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            if angle < 90 {
                BookFace(book: book, image: CoverStore.shared.cached(book.id), rtl: rtl, size: size)
            } else {
                Rectangle()
                    .fill(Color(CoverArt(title: book.title, author: book.author).dye.light))
                    .overlay(LinearGradient(colors: [.black.opacity(0.30), .clear], startPoint: rtl ? .trailing : .leading, endPoint: .center))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
        }
        .frame(width: size.width, height: size.height)
        .opacity(1 - max(0, min(1, (angle - 110) / 60)))
        .rotation3DEffect(.degrees(rtl ? angle : -angle), axis: (x: 0, y: 1, z: 0), anchor: rtl ? .trailing : .leading, perspective: 0.35)
    }
}
