import Foundation

struct MediaViewerSecurePolicy: Equatable {
    let isSecure: Bool
    let allowsSeeking: Bool
    let protectsScreenCapture: Bool

    static let regular = MediaViewerSecurePolicy(isSecure: false, allowsSeeking: true, protectsScreenCapture: false)
    static let secure = MediaViewerSecurePolicy(isSecure: true, allowsSeeking: false, protectsScreenCapture: true)
}

struct MediaViewerActions {
    let exportItem: ((VaultItem) -> ExportedMediaItem?)?
    let showDetails: (VaultItem) -> Void
    let detailInfo: (VaultItem) -> MediaItemDetailInfo?

    init(
        exportItem: ((VaultItem) -> ExportedMediaItem?)? = nil,
        showDetails: @escaping (VaultItem) -> Void = { _ in },
        detailInfo: @escaping (VaultItem) -> MediaItemDetailInfo? = { _ in nil }
    ) {
        self.exportItem = exportItem
        self.showDetails = showDetails
        self.detailInfo = detailInfo
    }
}
