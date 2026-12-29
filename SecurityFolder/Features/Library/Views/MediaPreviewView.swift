import SwiftUI

struct MediaPreviewView: View {
    @ObservedObject var viewModel: MediaLibraryViewModel
    let albumID: UUID
    let items: [VaultItem]
    let initialItemID: UUID
    var photoTransitionSource: PhotoPreviewTransitionSource? = nil
    var closesAfterMutation = false
    var onDismissOverride: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MediaViewerView(
            items: items,
            initialItemID: initialItemID,
            policy: .regular,
            photoTransitionSource: photoTransitionSource,
            actions: MediaViewerActions(
                exportItem: { item in viewModel.exportItem(for: item.id) },
                detailInfo: { item in viewModel.details(for: item.id) }
            ),
            onDismiss: { closePreview() }
        )
        .onChange(of: viewModel.mediaPresentationRevision) { _, _ in
            // Search previews retain a result snapshot. Return to the updated results
            // after mutations instead of paging through items that no longer match.
            if closesAfterMutation { closePreview() }
        }
    }

    private func closePreview() {
        if let onDismissOverride { onDismissOverride() } else { dismiss() }
    }
}
