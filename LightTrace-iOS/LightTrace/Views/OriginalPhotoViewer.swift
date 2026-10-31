import SwiftUI
import UIKit

/// 沉浸式原图查看器。底层使用 UIScrollView，获得系统级缩放、惯性和回弹手感。
struct OriginalPhotoViewer: View {
    let image: UIImage
    let dismiss: () -> Void
    @State private var dismissProgress: CGFloat = 0
    @State private var isZoomed = false

    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(dismissProgress * 0.35, 0.35))
                .ignoresSafeArea()

            ZoomablePhotoScrollView(
                image: image,
                isZoomed: $isZoomed,
                dismiss: dismiss
            )
            .offset(y: dismissProgress * 80)
            .simultaneousGesture(dismissGesture)
        }
        .contentShape(Rectangle())
        .accessibilityAction(.escape, dismiss)
    }

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isZoomed,
                      value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissProgress = min(value.translation.height / 220, 1)
            }
            .onEnded { value in
                guard !isZoomed else {
                    dismissProgress = 0
                    return
                }
                let downwardDistance = value.translation.height
                let predictedDistance = value.predictedEndTranslation.height
                if downwardDistance > 110 || predictedDistance > 220 {
                    dismiss()
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        dismissProgress = 0
                    }
                }
            }
    }
}

private struct ZoomablePhotoScrollView: UIViewRepresentable {
    let image: UIImage
    @Binding var isZoomed: Bool
    let dismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(image: image, isZoomed: $isZoomed, dismiss: dismiss)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .clear
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 8
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceVertical = true
        scrollView.decelerationRate = .fast
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never

        context.coordinator.install(in: scrollView)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.update(image: image, in: scrollView)
        // UIViewRepresentable 首轮更新时 bounds 可能仍为 0；下一轮布局后再确认一次。
        DispatchQueue.main.async { [weak scrollView] in
            guard let scrollView else { return }
            context.coordinator.update(image: image, in: scrollView)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        private var image: UIImage
        private let imageView = UIImageView()
        private var lastBoundsSize: CGSize = .zero
        private var isZoomed: Binding<Bool>
        private let dismiss: () -> Void

        init(
            image: UIImage,
            isZoomed: Binding<Bool>,
            dismiss: @escaping () -> Void
        ) {
            self.image = image
            self.isZoomed = isZoomed
            self.dismiss = dismiss
        }

        func install(in scrollView: UIScrollView) {
            imageView.image = image
            imageView.contentMode = .scaleAspectFit
            imageView.isUserInteractionEnabled = true
            scrollView.addSubview(imageView)

            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            scrollView.addGestureRecognizer(doubleTap)

            let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
            singleTap.require(toFail: doubleTap)
            scrollView.addGestureRecognizer(singleTap)

        }

        func update(image: UIImage, in scrollView: UIScrollView) {
            if imageView.image !== image {
                self.image = image
                imageView.image = image
                lastBoundsSize = .zero
            }
            guard scrollView.bounds.size != .zero,
                  scrollView.bounds.size != lastBoundsSize else { return }
            lastBoundsSize = scrollView.bounds.size
            layoutAtMinimumZoom(in: scrollView)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            updateInsets(in: scrollView)
            let zoomed = scrollView.zoomScale > 1.01

            DispatchQueue.main.async {
                self.isZoomed.wrappedValue = zoomed
            }
        }

        @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1, animated: true)
                return
            }

            let targetScale = min(3, scrollView.maximumZoomScale)
            let point = gesture.location(in: imageView)
            let size = CGSize(
                width: scrollView.bounds.width / targetScale,
                height: scrollView.bounds.height / targetScale
            )
            scrollView.zoom(
                to: CGRect(
                    x: point.x - size.width / 2,
                    y: point.y - size.height / 2,
                    width: size.width,
                    height: size.height
                ),
                animated: true
            )
        }

        @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: imageView)
            if !imageView.bounds.contains(point) { dismiss() }
        }

        private func layoutAtMinimumZoom(in scrollView: UIScrollView) {
            scrollView.setZoomScale(1, animated: false)
            let bounds = scrollView.bounds.size
            let imageSize = image.size
            guard imageSize.width > 0, imageSize.height > 0 else { return }
            let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
            let fitted = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
            imageView.frame = CGRect(origin: .zero, size: fitted)
            scrollView.contentSize = fitted
            updateInsets(in: scrollView)
            scrollView.contentOffset = CGPoint(x: baselineOffsetX(in: scrollView), y: baselineOffsetY(in: scrollView))
        }

        private func updateInsets(in scrollView: UIScrollView) {
            let horizontal = max((scrollView.bounds.width - scrollView.contentSize.width) / 2, 0)
            let vertical = max((scrollView.bounds.height - scrollView.contentSize.height) / 2, 0)
            scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        }

        private func baselineOffsetX(in scrollView: UIScrollView) -> CGFloat { -scrollView.contentInset.left }
        private func baselineOffsetY(in scrollView: UIScrollView) -> CGFloat { -scrollView.contentInset.top }
    }
}
