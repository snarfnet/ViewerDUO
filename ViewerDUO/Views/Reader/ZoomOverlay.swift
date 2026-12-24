import SwiftUI
import UIKit

struct ZoomOverlay: View {
    let image: UIImage
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            ZoomableImage(image: image, onTap: onClose)
                .ignoresSafeArea()
            VStack {
                Spacer()
                Text(L10n.zoomHint)
                    .font(DuoFont.caption(12))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .padding(.bottom, 30)
            }
            .allowsHitTesting(false)
        }
    }
}

struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let onTap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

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

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let onTap: () -> Void
        weak var imageView: UIImageView?
        init(onTap: @escaping () -> Void) { self.onTap = onTap }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        @objc func tapped() { onTap() }
        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard let sv = g.view as? UIScrollView else { return }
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
