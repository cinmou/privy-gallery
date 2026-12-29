import SwiftUI
import UIKit

struct MediaViewerView: View {
    let items: [VaultItem]
    let initialItemID: UUID
    let policy: MediaViewerSecurePolicy
    let photoTransitionSource: PhotoPreviewTransitionSource?
    let actions: MediaViewerActions
    let selectionIDs: Binding<Set<UUID>>?
    let canSelectItem: ((VaultItem) -> Bool)?
    let onDismiss: () -> Void

    init(
        items: [VaultItem],
        initialItemID: UUID,
        policy: MediaViewerSecurePolicy,
        photoTransitionSource: PhotoPreviewTransitionSource? = nil,
        actions: MediaViewerActions,
        selectionIDs: Binding<Set<UUID>>? = nil,
        canSelectItem: ((VaultItem) -> Bool)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.items = items
        self.initialItemID = initialItemID
        self.policy = policy
        self.photoTransitionSource = photoTransitionSource
        self.actions = actions
        self.selectionIDs = selectionIDs
        self.canSelectItem = canSelectItem
        self.onDismiss = onDismiss
    }

    var body: some View {
        UIKitMediaViewerRepresentable(
            items: items,
            initialItemID: initialItemID,
            provider: policy.isSecure ? SecureMediaAssetProvider() : PlainMediaAssetProvider(),
            protectsMediaContentFromCapture: policy.protectsScreenCapture,
            photoTransitionSource: policy.isSecure ? nil : photoTransitionSource,
            onDismiss: onDismiss,
            onShowDetails: actions.showDetails,
            detailInfo: actions.detailInfo,
            exportItem: actions.exportItem,
            selectionIDs: policy.isSecure ? nil : selectionIDs,
            canSelectItem: policy.isSecure ? nil : canSelectItem
        )
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
    }
}

private struct UIKitMediaViewerRepresentable: UIViewControllerRepresentable {
    let items: [VaultItem]
    let initialItemID: UUID
    let provider: MediaAssetProvider
    let protectsMediaContentFromCapture: Bool
    let photoTransitionSource: PhotoPreviewTransitionSource?
    let onDismiss: () -> Void
    let onShowDetails: (VaultItem) -> Void
    let detailInfo: (VaultItem) -> MediaItemDetailInfo?
    let exportItem: ((VaultItem) -> ExportedMediaItem?)?
    let selectionIDs: Binding<Set<UUID>>?
    let canSelectItem: ((VaultItem) -> Bool)?

    func makeUIViewController(context: Context) -> MediaViewerController {
        let controller = MediaViewerController(items: items, initialItemID: initialItemID, provider: provider)
        controller.protectsMediaContentFromCapture = protectsMediaContentFromCapture
        controller.photoTransitionSource = photoTransitionSource
        photoTransitionSource?.canBeginInteractiveDismiss = { [weak controller] in controller?.canInteractivelyDismissPhoto == true }
        controller.onDismiss = onDismiss
        controller.onShowDetails = onShowDetails
        controller.detailInfo = detailInfo
        controller.exportItem = exportItem
        updateSelection(on: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: MediaViewerController, context: Context) {
        uiViewController.onDismiss = onDismiss
        uiViewController.onShowDetails = onShowDetails
        uiViewController.detailInfo = detailInfo
        uiViewController.exportItem = exportItem
        updateSelection(on: uiViewController)
    }

    private func updateSelection(on controller: MediaViewerController) {
        guard let selectionIDs else { return }
        controller.configureSelection(
            isSelected: { selectionIDs.wrappedValue.contains($0.id) },
            isEnabled: { canSelectItem?($0) ?? true },
            toggle: { item in
                if selectionIDs.wrappedValue.contains(item.id) {
                    selectionIDs.wrappedValue.remove(item.id)
                } else if canSelectItem?(item) ?? true {
                    selectionIDs.wrappedValue.insert(item.id)
                }
            }
        )
    }
}
