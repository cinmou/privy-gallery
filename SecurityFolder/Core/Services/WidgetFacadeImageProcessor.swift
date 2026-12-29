import Foundation
import ImageIO
import UIKit

nonisolated struct WidgetFacadeImageImportResult: Sendable {
    let addedItems: [WidgetFacadePhotoItem]
    let errorMessage: String?
}

/// 后台图像处理管道（去 EXIF/GPS、缩放、裁剪渲染）。
nonisolated enum WidgetFacadeImageProcessor {
    static let maxSourceLongEdge: CGFloat = 1440
    static let displayOutputSide: CGFloat = 960

    static func importSingleImage(
        fromRawData rawData: Data,
        intoDirectory directoryURL: URL
    ) -> WidgetFacadePhotoItem? {
        autoreleasepool {
            guard let normalizedImage = decodeAndNormalizeSourceImage(from: rawData),
                  let strippedSourceJPEG = normalizedImage.jpegData(compressionQuality: 0.86),
                  let displayJPEG = renderDisplayJPEGData(
                      from: normalizedImage,
                      cropScale: 1.0,
                      cropOffsetX: 0.0,
                      cropOffsetY: 0.0
                  ) else {
                return nil
            }

            let photoID = UUID()
            let sourceFilename = WidgetFacadePhotoItem.makeSourceFilename(for: photoID)
            let displayFilename = WidgetFacadePhotoItem.makeDisplayFilename(for: photoID)
            let sourceURL = directoryURL.appendingPathComponent(sourceFilename, isDirectory: false)
            let displayURL = directoryURL.appendingPathComponent(displayFilename, isDirectory: false)

            do {
                try writeWidgetFile(data: strippedSourceJPEG, to: sourceURL)
                try writeWidgetFile(data: displayJPEG, to: displayURL)
                return WidgetFacadePhotoItem(
                    id: photoID,
                    sourceFilename: sourceFilename,
                    displayFilename: displayFilename,
                    cropScale: 1.0,
                    cropOffsetX: 0.0,
                    cropOffsetY: 0.0
                )
            } catch {
                try? FileManager.default.removeItem(at: sourceURL)
                try? FileManager.default.removeItem(at: displayURL)
                return nil
            }
        }
    }

    /// 使用 ImageIO 下采样并按 EXIF 方向矫正后重新绘制为干净的位图，彻底剥离 EXIF / GPS 元数据。
    static func decodeAndNormalizeSourceImage(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxSourceLongEdge)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let targetSize = CGSize(width: cgImage.width, height: cgImage.height)
        guard targetSize.width > 0, targetSize.height > 0 else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            UIImage(cgImage: cgImage, scale: 1, orientation: .up)
                .draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    static func aspectFillSize(for imageSize: CGSize, inSquareSide side: CGFloat) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: side, height: side)
        }
        let fillScale = max(side / imageSize.width, side / imageSize.height)
        return CGSize(width: imageSize.width * fillScale, height: imageSize.height * fillScale)
    }

    static func clampedNormalizedOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        scale: CGFloat
    ) -> CGSize {
        let clampedScale = max(1.0, min(4.0, scale))
        let unitBase = aspectFillSize(for: imageSize, inSquareSide: 1.0)
        let maxX = max(0, (unitBase.width * clampedScale - 1.0) / 2.0)
        let maxY = max(0, (unitBase.height * clampedScale - 1.0) / 2.0)
        return CGSize(
            width: min(maxX, max(-maxX, offset.width)),
            height: min(maxY, max(-maxY, offset.height))
        )
    }

    static func renderDisplayJPEGData(
        from sourceImage: UIImage,
        cropScale: Double,
        cropOffsetX: Double,
        cropOffsetY: Double
    ) -> Data? {
        let side = displayOutputSide
        let scale = max(1.0, min(4.0, CGFloat(cropScale)))
        let clampedOffset = clampedNormalizedOffset(
            CGSize(width: cropOffsetX, height: cropOffsetY),
            imageSize: sourceImage.size,
            scale: scale
        )
        let baseSize = aspectFillSize(for: sourceImage.size, inSquareSide: side)
        let drawSize = CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
        let drawOrigin = CGPoint(
            x: (side - drawSize.width) / 2.0 + clampedOffset.width * side,
            y: (side - drawSize.height) / 2.0 + clampedOffset.height * side
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let output = renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: side, height: side)))
            sourceImage.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
        return output.jpegData(compressionQuality: 0.85)
    }

    static func loadThumbnail(from url: URL, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    static func writeWidgetFile(data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(resourceValues)
    }
}
