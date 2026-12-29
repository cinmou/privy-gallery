import AVFoundation
import Foundation
import ImageIO
import QuickLookThumbnailing
import UIKit

private struct ThumbnailGenerationRequest: Sendable {
    let itemID: UUID
    let mediaKind: MediaKind
    let relativePath: String
    let originalFilename: String
    let space: VaultSpaceKind
}

final class MediaThumbnailService {
    static let shared = MediaThumbnailService()
    static let gridThumbnailSide: CGFloat = 260

    nonisolated(unsafe) private let cache = NSCache<NSString, UIImage>()
    nonisolated(unsafe) private let fileManager = FileManager.default
    private let generationLimiter = ThumbnailGenerationLimiter(maxConcurrentOperations: 2)
    nonisolated private let cacheOrderQueue = DispatchQueue(label: "SecurityFolder.MediaThumbnailService.CacheOrder")
    nonisolated(unsafe) private var cacheInsertionOrder: [NSString] = []
    nonisolated private let inFlightLock = NSLock()
    nonisolated(unsafe) private var inFlightTasks: [NSString: Task<UIImage?, Never>] = [:]
    nonisolated(unsafe) private var cacheGeneration = 0
    private let maxVideoThumbnailSourceByteCount: Int64 = 256 * 1_024 * 1_024

    private init() {
        cache.countLimit = 420
        cache.totalCostLimit = 128 * 1_024 * 1_024

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleThermalStateDidChange),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    func cachedThumbnail(for item: VaultItem, size: CGSize, contentMode: UIView.ContentMode = .scaleAspectFill) -> UIImage? {
        cachedImage(for: cacheKey(for: item.id, size: size, contentMode: contentMode))
    }

    func cachedThumbnailInMemory(for itemID: UUID, size: CGSize, contentMode: UIView.ContentMode = .scaleAspectFill) -> UIImage? {
        cachedImage(for: cacheKey(for: itemID, size: size, contentMode: contentMode))
    }

    func thumbnail(
        for item: VaultItem,
        size: CGSize,
        contentMode: UIView.ContentMode = .scaleAspectFill,
        priority: TaskPriority = .utility
    ) async -> UIImage? {
        let cacheKey = cacheKey(for: item.id, size: size, contentMode: contentMode)
        if let cached = cachedImage(for: cacheKey) {
            return cached
        }

        guard !Task.isCancelled else {
            return nil
        }

        let scale = UIScreen.main.scale
        let generation = currentCacheGeneration()
        let request = ThumbnailGenerationRequest(
            itemID: item.id,
            mediaKind: item.mediaKind,
            relativePath: item.relativePath,
            originalFilename: item.originalFilename,
            space: item.space
        )
        let cacheKeyString = cacheKey as String
        let task: Task<UIImage?, Never> = acquireOrCreateInFlightTask(
            for: cacheKey,
            expectedGeneration: generation
        ) {
            Task.detached(priority: priority) { [self] in
                defer {
                    self.removeInFlightTask(for: cacheKeyString as NSString, expectedGeneration: generation)
                }
                let result: UIImage?? = await generationLimiter.schedule(priority: priority) { [self] in
                    let detachedCacheKey = cacheKeyString as NSString
                    return await generateThumbnail(
                        for: request,
                        size: size,
                        cacheKey: detachedCacheKey,
                        scale: scale,
                        generation: generation
                    )
                }
                return result ?? nil
            }
        }
        return await task.value
    }

    func clearCache() {
        let tasksToCancel: [Task<UIImage?, Never>] = {
            inFlightLock.lock()
            defer { inFlightLock.unlock() }
            cacheGeneration &+= 1
            let tasks = Array(inFlightTasks.values)
            inFlightTasks.removeAll()
            return tasks
        }()
        tasksToCancel.forEach { $0.cancel() }

        cache.removeAllObjects()
        cacheOrderQueue.sync {
            cacheInsertionOrder.removeAll()
        }
        try? fileManager.removeItem(at: thumbnailDirectory)
    }

    func removeCachedThumbnail(for itemID: UUID) {
        cacheOrderQueue.sync {
            let prefix = itemID.uuidString
            for key in cacheInsertionOrder where key.hasPrefix(prefix) {
                cache.removeObject(forKey: key)
            }
            cacheInsertionOrder.removeAll { $0.hasPrefix(prefix) }
        }
        try? fileManager.removeItem(at: thumbnailDirectory.appendingPathComponent("\(itemID.uuidString).jpg"))
    }

    nonisolated private static let maxThumbnailPixelDimension: CGFloat = 360

    nonisolated private func storeThumbnail(
        _ image: UIImage,
        for request: ThumbnailGenerationRequest,
        cacheKey: NSString,
        generation: Int
    ) -> UIImage? {
        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }
        let prepared = normalizedThumbnail(from: image)
        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }
        setCachedImage(prepared, for: cacheKey)
        if currentCacheGeneration() != generation {
            cache.removeObject(forKey: cacheKey)
            cacheOrderQueue.sync {
                cacheInsertionOrder.removeAll { $0 == cacheKey }
            }
            return nil
        }
        persistThumbnailToDisk(prepared, for: request, generation: generation)
        return prepared
    }

    nonisolated private func normalizedThumbnail(from image: UIImage) -> UIImage {
        let maxDimension = Self.maxThumbnailPixelDimension
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth > 0, pixelHeight > 0 else { return image }
        if max(pixelWidth, pixelHeight) <= maxDimension, image.scale == 1 {
            return image
        }

        let scale = min(maxDimension / pixelWidth, maxDimension / pixelHeight, 1)
        let targetSize = CGSize(width: max(1, floor(pixelWidth * scale)), height: max(1, floor(pixelHeight * scale)))

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    nonisolated private func diskCachedThumbnail(
        for request: ThumbnailGenerationRequest,
        cacheKey: NSString,
        generation: Int
    ) -> UIImage? {
        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }
        let url = thumbnailURL(for: request)
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false)),
              let image = UIImage(contentsOfFile: url.path(percentEncoded: false)) else {
            return nil
        }
        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }
        setCachedImage(image, for: cacheKey)
        if currentCacheGeneration() != generation {
            cache.removeObject(forKey: cacheKey)
            cacheOrderQueue.sync {
                cacheInsertionOrder.removeAll { $0 == cacheKey }
            }
            return nil
        }
        return image
    }

    nonisolated private func persistThumbnailToDisk(
        _ image: UIImage,
        for request: ThumbnailGenerationRequest,
        generation: Int
    ) {
        guard !Task.isCancelled, currentCacheGeneration() == generation else { return }
        let url = thumbnailURL(for: request)
        guard let data = image.jpegData(compressionQuality: 0.76) else { return }
        guard !Task.isCancelled, currentCacheGeneration() == generation else { return }
        do {
            try ensureThumbnailDirectoryExists()
            guard !Task.isCancelled, currentCacheGeneration() == generation else { return }
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            if currentCacheGeneration() != generation {
                try? fileManager.removeItem(at: url)
            }
        } catch {
            return
        }
    }

    nonisolated private func thumbnailURL(for request: ThumbnailGenerationRequest) -> URL {
        thumbnailDirectory.appendingPathComponent("\(request.itemID.uuidString).jpg")
    }

    nonisolated private func ensureThumbnailDirectoryExists() throws {
        if !fileManager.fileExists(atPath: thumbnailDirectory.path(percentEncoded: false)) {
            try fileManager.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true)
        }
        var directoryURL = thumbnailDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directoryURL.setResourceValues(values)
    }

    nonisolated private var thumbnailDirectory: URL {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MediaThumbnailCache", isDirectory: true)
    }

    nonisolated private func renderThumbnail(for request: ThumbnailGenerationRequest, fileURL: URL, size: CGSize, scale: CGFloat) async -> UIImage? {
        switch request.mediaKind {
        case .photo, .livePhoto:
            return imageThumbnail(for: fileURL, size: size, scale: scale)
        case .video:
            return await videoThumbnail(for: fileURL, size: size, scale: scale)
        }
    }

    nonisolated private func imageThumbnail(for fileURL: URL, size: CGSize, scale: CGFloat) -> UIImage? {
        let maxPixelSize = min(max(size.width, size.height) * scale, Self.maxThumbnailPixelDimension)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        return UIImage(cgImage: image)
    }

    nonisolated private func videoThumbnail(for fileURL: URL, size: CGSize, scale: CGFloat) async -> UIImage? {
        let asset = AVURLAsset(url: fileURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let targetDimension = min(max(size.width, size.height) * scale, Self.maxThumbnailPixelDimension)
        generator.maximumSize = CGSize(width: targetDimension, height: targetDimension)

        let cgImage: CGImage? = await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: .zero) { image, _, _ in
                continuation.resume(returning: image)
            }
        }

        return cgImage.map(UIImage.init(cgImage:))
    }

    nonisolated private func cacheCost(for image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }

    nonisolated private func cachedImage(for key: NSString) -> UIImage? {
        cache.object(forKey: key)
    }

    nonisolated private func setCachedImage(_ image: UIImage, for key: NSString) {
        cache.setObject(image, forKey: key, cost: cacheCost(for: image))
        cacheOrderQueue.sync {
            cacheInsertionOrder.removeAll { $0 == key }
            cacheInsertionOrder.append(key)
        }
    }

    private func cacheKey(for itemID: UUID, size: CGSize, contentMode: UIView.ContentMode) -> NSString {
        let scale = UIScreen.main.scale
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        return "\(itemID.uuidString)-\(width)x\(height)-\(contentMode.rawValue)" as NSString
    }

    nonisolated private func currentCacheGeneration() -> Int {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }
        return cacheGeneration
    }

    private func acquireOrCreateInFlightTask(
        for key: NSString,
        expectedGeneration: Int,
        create: () -> Task<UIImage?, Never>
    ) -> Task<UIImage?, Never> {
        inFlightLock.lock()
        if let existing = inFlightTasks[key] {
            inFlightLock.unlock()
            return existing
        }
        let task = create()
        if cacheGeneration == expectedGeneration {
            inFlightTasks[key] = task
            inFlightLock.unlock()
        } else {
            inFlightLock.unlock()
            task.cancel()
        }
        return task
    }

    nonisolated private func removeInFlightTask(for key: NSString, expectedGeneration: Int) {
        inFlightLock.lock()
        if cacheGeneration == expectedGeneration {
            inFlightTasks.removeValue(forKey: key)
        }
        inFlightLock.unlock()
    }

    nonisolated private func generateThumbnail(
        for request: ThumbnailGenerationRequest,
        size: CGSize,
        cacheKey: NSString,
        scale: CGFloat,
        generation: Int
    ) async -> UIImage? {
        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }

        if let cached = cachedImage(for: cacheKey) {
            return cached
        }

        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }

        if let diskCached = diskCachedThumbnail(for: request, cacheKey: cacheKey, generation: generation) {
            return diskCached
        }

        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }

        guard VaultFileStorageService.shared.fileExists(at: request.relativePath) else {
            return nil
        }

        // Video thumbnails require a decrypted playable file for AVFoundation.
        // Skip very large uncached videos here so opening a big album cannot
        // trigger multiple full-video decryptions just to draw the grid.
        if request.mediaKind == .video,
           VaultFileStorageService.shared.byteCount(for: request.relativePath) > maxVideoThumbnailSourceByteCount {
            return nil
        }

        guard let fileURL = try? VaultFileStorageService.shared.decryptedTemporaryURL(
            for: request.relativePath,
            originalFilename: request.originalFilename,
            space: request.space,
            cacheResult: false
        ) else {
            return nil
        }
        defer {
            VaultFileStorageService.shared.clearDecryptedTemporaryURLIfManaged(fileURL)
        }

        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }

        if let renderedImage = await renderThumbnail(for: request, fileURL: fileURL, size: size, scale: scale) {
            return storeThumbnail(renderedImage, for: request, cacheKey: cacheKey, generation: generation)
        }

        guard !Task.isCancelled, currentCacheGeneration() == generation else {
            return nil
        }

        let qlRequest = QLThumbnailGenerator.Request(
            fileAt: fileURL,
            size: size,
            scale: scale,
            representationTypes: .thumbnail
        )

        do {
            let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: qlRequest)
            return storeThumbnail(representation.uiImage, for: request, cacheKey: cacheKey, generation: generation)
        } catch {
            return nil
        }
    }

    @objc
    private func handleMemoryWarning() {
        trimOldestCachedThumbnails(removalFraction: 0.65)
    }

    @objc
    private func handleDidEnterBackground() {
        trimOldestCachedThumbnails(removalFraction: 0.2)
    }

    @objc
    private func handleThermalStateDidChange() {
        let thermalState = ProcessInfo.processInfo.thermalState
        guard thermalState == .serious || thermalState == .critical else { return }
        trimOldestCachedThumbnails(removalFraction: 0.35)
    }

    private func trimOldestCachedThumbnails(removalFraction: Double) {
        let keysToRemove: [NSString] = cacheOrderQueue.sync {
            guard !cacheInsertionOrder.isEmpty else { return [] }
            let removalCount = max(1, Int(Double(cacheInsertionOrder.count) * removalFraction))
            let removing = Array(cacheInsertionOrder.prefix(removalCount))
            cacheInsertionOrder.removeFirst(min(removalCount, cacheInsertionOrder.count))
            return removing
        }

        guard !keysToRemove.isEmpty else { return }
        for key in keysToRemove {
            cache.removeObject(forKey: key)
        }
    }

}

actor ThumbnailGenerationLimiter {
    private struct Waiter {
        let id: UUID
        let rank: Int
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let maxConcurrentOperations: Int
    private var currentOperations = 0
    private var waiters: [Waiter] = []

    init(maxConcurrentOperations: Int) {
        self.maxConcurrentOperations = max(1, maxConcurrentOperations)
    }

    func schedule<T>(
        priority: TaskPriority,
        operation: @escaping @Sendable () async -> T
    ) async -> T? {
        guard await acquirePermit(priority: priority) else {
            return nil
        }
        defer {
            releasePermit()
        }

        guard !Task.isCancelled else {
            return nil
        }

        return await operation()
    }

    private func acquirePermit(priority: TaskPriority) async -> Bool {
        guard !Task.isCancelled else { return false }
        if currentOperations < maxConcurrentOperations {
            currentOperations += 1
            return true
        }

        let waiterID = UUID()
        let rank = Self.priorityRank(for: priority)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                if currentOperations < maxConcurrentOperations {
                    currentOperations += 1
                    continuation.resume(returning: true)
                    return
                }
                let waiter = Waiter(id: waiterID, rank: rank, continuation: continuation)
                if let insertIndex = waiters.firstIndex(where: { $0.rank < rank }) {
                    waiters.insert(waiter, at: insertIndex)
                } else {
                    waiters.append(waiter)
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }

    private func releasePermit() {
        while !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume(returning: true)
            return
        }
        currentOperations = max(0, currentOperations - 1)
    }

    private static func priorityRank(for priority: TaskPriority) -> Int {
        switch priority {
        case .high, .userInitiated: return 3
        case .medium: return 2
        case .low, .utility: return 1
        case .background: return 0
        default: return 1
        }
    }
}
