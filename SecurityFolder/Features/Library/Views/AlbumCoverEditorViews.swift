import SwiftUI
import UIKit

struct CoverImageCropView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onConfirm: (UIImage) -> Void

    @State private var offset: CGSize = .zero
    @State private var accumulatedOffset: CGSize = .zero
    @State private var scale: CGFloat = 1
    @State private var accumulatedScale: CGFloat = 1

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let squareSize = max(1, min(proxy.size.width - 32, proxy.size.height - 140))
                let baseSize = fittedSize(for: image.size, in: CGSize(width: squareSize, height: squareSize))

                ZStack {
                    Color.black.ignoresSafeArea()

                    Rectangle()
                        .fill(.black.opacity(0.55))
                        .ignoresSafeArea()

                    Image(uiImage: image)
                        .resizable()
                        .frame(width: baseSize.width, height: baseSize.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .frame(width: squareSize, height: squareSize)
                        .clipped()
                        .gesture(dragGesture.simultaneously(with: magnificationGesture))

                    Rectangle()
                        .stroke(.white, lineWidth: 2)
                        .frame(width: squareSize, height: squareSize)
                        .allowsHitTesting(false)
                }
                .compositingGroup()
                .overlay(alignment: .bottom) {
                    Text(String(localized: "拖动和缩放图片，裁剪为正方形封面"))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.bottom, 24)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(String(localized: "取消"), action: onCancel)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(String(localized: "使用")) {
                            onConfirm(renderCroppedImage(squareSize: squareSize))
                        }
                    }
                }
            }
            .navigationTitle(String(localized: "裁剪封面"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(
                    width: accumulatedOffset.width + value.translation.width,
                    height: accumulatedOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                accumulatedOffset = offset
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = max(1, accumulatedScale * value)
            }
            .onEnded { _ in
                accumulatedScale = scale
            }
    }

    private func renderCroppedImage(squareSize: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: squareSize, height: squareSize), format: format)

        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: squareSize, height: squareSize)))

            let baseSize = fittedSize(for: image.size, in: CGSize(width: squareSize, height: squareSize))
            let drawSize = CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
            let drawOrigin = CGPoint(
                x: (squareSize - drawSize.width) / 2 + offset.width,
                y: (squareSize - drawSize.height) / 2 + offset.height
            )

            image.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
    }

    private func fittedSize(for imageSize: CGSize, in bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let widthScale = bounds.width / imageSize.width
        let heightScale = bounds.height / imageSize.height
        let fitScale = max(widthScale, heightScale)
        return CGSize(width: imageSize.width * fitScale, height: imageSize.height * fitScale)
    }
}
