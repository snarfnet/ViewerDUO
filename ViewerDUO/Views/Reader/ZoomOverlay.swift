import SwiftUI
import UIKit
import VisionKit

/// The words in a picture. Scans and comics bring no text of their own; the device reads them, as it does in Photos.
@MainActor
final class PictureWords: ObservableObject {
    /// Nil on devices that cannot read pictures.
    let layer: ImageAnalysisInteraction? = ImageAnalyzer.isSupported ? ImageAnalysisInteraction() : nil
    @Published private(set) var all = ""
    /// Fingers pick up words now instead of closing the picture.
    @Published var selecting = false {
        didSet {
            layer?.resetTextSelection()
            layer?.preferredInteractionTypes = selecting ? .textSelection : []
            layer?.selectableItemsHighlighted = selecting
        }
    }

    func read(_ image: UIImage) async {
        guard let layer, let found = try? await ImageAnalyzer().analyze(image, configuration: ImageAnalyzer.Configuration([.text])) else { return }
        layer.preferredInteractionTypes = []
        layer.analysis = found
        all = found.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ZoomOverlay: View {
    let image: UIImage
    let onClose: () -> Void
    @StateObject private var words = PictureWords()
    @State private var copied = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            ZoomableImage(image: image, words: words, onTap: onClose)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Spacer()
                Text(words.selecting ? L10n.t("文字を長押しして選べます", "Touch and hold words to select them") : L10n.zoomHint)
                    .font(DuoFont.caption(12))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .allowsHitTesting(false)
                if !words.all.isEmpty { tools.transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            .padding(.bottom, 30)
            .environment(\.colorScheme, .dark)
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: words.all.isEmpty)
            .animation(.easeInOut(duration: 0.2), value: words.selecting)
        }
        .task { await words.read(image) }
    }

    private var tools: some View {
        HStack(spacing: 10) {
            tool(words.selecting ? L10n.t("選び終える", "Done selecting") : L10n.t("文字を選ぶ", "Select words"), symbol: words.selecting ? "checkmark" : "text.viewfinder") {
                words.selecting.toggle()
            }
            tool(copied ? L10n.t("写しました", "Copied") : L10n.t("全文を写す", "Copy all"), symbol: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = words.all
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
            }
        }
    }

    private func tool(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 44)
                .background(Capsule().fill(.ultraThinMaterial))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
    }
}

struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let words: PictureWords
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(words: words, onTap: onTap) }

    func makeUIView(context: Context) -> UIScrollView {
        let sv = UIScrollView()
        sv.delegate = context.coordinator
        sv.minimumZoomScale = 1
        sv.maximumZoomScale = 5
        sv.showsVerticalScrollIndicator = false
        sv.showsHorizontalScrollIndicator = false
        sv.backgroundColor = .clear
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.frame = sv.bounds
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sv.addSubview(iv)
        if let layer = words.layer {
            iv.isUserInteractionEnabled = true
            iv.addInteraction(layer)
        }
        context.coordinator.imageView = iv
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        sv.addGestureRecognizer(tap)
        let dbl = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        dbl.numberOfTapsRequired = 2
        sv.addGestureRecognizer(dbl)
        tap.require(toFail: dbl)
        return sv
    }

    func updateUIView(_ sv: UIScrollView, context: Context) {
        // Resetting the frame while zoomed in threw the reader back to the unzoomed picture.
        guard sv.zoomScale <= 1.001 else { return }
        context.coordinator.imageView?.frame = CGRect(origin: .zero, size: sv.bounds.size)
        sv.contentSize = sv.bounds.size
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let words: PictureWords
        let onTap: () -> Void
        weak var imageView: UIImageView?
        init(words: PictureWords, onTap: @escaping () -> Void) {
            self.words = words
            self.onTap = onTap
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        func scrollViewDidEndZooming(_ sv: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            // The device was turned while the picture was enlarged, and the picture kept the size of the screen as it was.
            guard scale <= 1.001, let iv = imageView, iv.frame.size != sv.bounds.size else { return }
            iv.frame = CGRect(origin: .zero, size: sv.bounds.size)
            sv.contentSize = sv.bounds.size
        }
        @objc func tapped() {
            if words.selecting { words.layer?.resetTextSelection() } else { onTap() }
        }
        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard !words.selecting, let sv = g.view as? UIScrollView else { return }
            if sv.zoomScale > 1.1 {
                sv.setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: imageView)
                let w = sv.bounds.width / 2.5, h = sv.bounds.height / 2.5
                sv.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: true)
            }
        }
    }
}
