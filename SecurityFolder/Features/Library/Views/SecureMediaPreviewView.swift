import SwiftUI

struct SecureMediaPreviewView: View {
    @ObservedObject var viewModel: MediaLibraryViewModel
    let albumID: UUID
    let item: VaultItem

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MediaViewerView(
            items: [item],
            initialItemID: item.id,
            policy: .secure,
            actions: MediaViewerActions(
                exportItem: { item in viewModel.exportItem(for: item.id) },
                detailInfo: { item in viewModel.details(for: item.id) }
            ),
            onDismiss: { dismiss() }
        )
        .background(Color.black.ignoresSafeArea())
    }
}
