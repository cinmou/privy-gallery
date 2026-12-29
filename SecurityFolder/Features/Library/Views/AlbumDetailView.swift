import SwiftUI
import UniformTypeIdentifiers
import UIKit
import GameController

private struct PreviewSelection: Identifiable {
    let id: UUID
}

private struct PendingMediaOperation: Identifiable {
    enum Kind: Equatable {
        case moveToTrash
        case removeFromAlbum
        case removeFromStrongProtection
        case permanentlyDelete
    }

    let id = UUID()
    let itemIDs: Set<UUID>
    let kind: Kind
    let title: String
    let message: String
    let confirmTitle: String
}

struct AlbumDetailView: View {
    @ObservedObject var viewModel: MediaLibraryViewModel
    @ObservedObject private var subscriptionManager = SubscriptionManager.shared
    let albumID: UUID
    var searchesWholeSpace = false
    var sharedSearchQuery: Binding<MediaSearchQuery>? = nil
    @State private var localSearchQuery = MediaSearchQuery()

    private var searchQuery: MediaSearchQuery {
        get { sharedSearchQuery?.wrappedValue ?? localSearchQuery }
        nonmutating set {
            if let sharedSearchQuery { sharedSearchQuery.wrappedValue = newValue }
            else { localSearchQuery = newValue }
        }
    }

    private var searchQueryBinding: Binding<MediaSearchQuery> {
        sharedSearchQuery ?? $localSearchQuery
    }
    @State private var showingSearchFilters = false
    @State private var isAlbumSearchPresented = false
    @State private var matchingItems: [VaultItem] = []
    @State private var searchIsAvailable = true
    @State private var isSearching = false
    @State private var hasFocusedSearch = false
    @FocusState private var searchFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AppSettingsKey.advancedDataProtectionEnabled)
    private var advancedDataProtectionEnabled = AppSettingsKey.defaultAdvancedDataProtectionEnabled
    @AppStorage(AppSettingsKey.deleteImportedSystemAssetsAfterImport)
    private var deleteImportedSystemAssetsAfterImport = AppSettingsKey.defaultDeleteImportedSystemAssetsAfterImport

    @State private var selectedItemIDs = Set<UUID>()
    @State private var isSelecting = false
    @StateObject private var importFlow = MediaImportFlowController()
    @State private var showingAlbumPicker = false
    @State private var showingCustomSort = false
    @State private var previewSelection: PreviewSelection?
    @State private var photoPreviewItemID: UUID?
    @State private var photoTransitionSource = PhotoPreviewTransitionSource()
    private struct ExportSharePayload: Identifiable {
        let id = UUID()
        let items: [ExportedMediaItem]
    }

    @State private var activeSharePayload: ExportSharePayload?
    @State private var pendingSharePayload: ExportSharePayload?
    @State private var pendingOperation: PendingMediaOperation?
    @State private var renamingItem: VaultItem?
    @State private var renameText = ""
    @State private var detailItemID: UUID?
    @State private var isPreparingExport = false
    @State private var exportPreparationTask: Task<Void, Never>?
    @State private var showingExportPreparationSheet = false
    @State private var exportPreparationCompletedCount = 0
    @State private var exportPreparationTotalCount = 0
    @State private var visibleItemLimit = 48
    @AppStorage(AppSettingsKey.regularGridColumnCount)
    private var regularGridColumnCount = 5

    private let initialVisibleItemLimit = 48
    private let visibleItemBatchSize = 72

    private var platformAlbumBackground: Color {
        #if targetEnvironment(macCatalyst)
        Color(uiColor: .systemBackground)
        #else
        Color(uiColor: .systemGroupedBackground)
        #endif
    }

    private var selectionBottomInset: CGFloat {
        isSelecting ? 110 : 16
    }

    private func navigationTitle(albumName: String?, selectedCount: Int, totalCount: Int) -> String {
        let title = albumName ?? String(localized: "相册")
        guard isSelecting else { return title }
        return String.localizedStringWithFormat(
            String(localized: "%1$@（%2$lld / %3$lld）"),
            title,
            selectedCount,
            totalCount
        )
    }

    private var usesSearchResults: Bool { searchesWholeSpace || searchQuery.isActive }

    private var usesToolbarSearchButton: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        sharedSearchQuery == nil && !searchesWholeSpace
        #endif
    }

    private var searchFieldPlacement: SearchFieldPlacement {
        #if targetEnvironment(macCatalyst)
        .toolbar
        #else
        .navigationBarDrawer(displayMode: .always)
        #endif
    }

    private var automaticallyFocusesSearch: Bool {
        sharedSearchQuery == nil && (UIDevice.current.userInterfaceIdiom != .pad || GCKeyboard.coalesced != nil)
    }

    private var searchRequest: MediaSearchRequest {
        MediaSearchRequest(query: searchQuery, albumID: albumID, wholeSpace: searchesWholeSpace,
                           revision: viewModel.mediaPresentationRevision, enabled: searchIsAvailable)
    }

    private var previewItems: [VaultItem] {
        guard searchIsAvailable else { return [] }
        return usesSearchResults ? matchingItems : viewModel.mediaItems(for: albumID)
    }

    private func mediaItemsPage(limit: Int) -> MediaItemsPage {
        guard searchIsAvailable else { return MediaItemsPage(items: [], totalCount: 0) }
        if usesSearchResults {
            let matches = matchingItems
            return MediaItemsPage(items: Array(matches.prefix(limit)), totalCount: matches.count)
        }
        return viewModel.mediaItemsPage(for: albumID, limit: limit)
    }

    var body: some View {
        let page = mediaItemsPage(limit: visibleItemLimit)
        let totalItemCount = page.totalCount
        let items = page.items
        let albumKind = viewModel.album(for: albumID)?.kind
        let currentSortOption = viewModel.sortOption(for: albumID)
        let isSecureAlbum = albumKind?.isSecure == true

        ScrollViewReader { scrollProxy in
            albumContent(
                items: items,
                totalItemCount: totalItemCount,
                albumKind: albumKind,
                isSecureAlbum: isSecureAlbum,
                scrollProxy: scrollProxy
            )
            .onDrop(of: viewModel.vaultDropTypeIdentifiers, isTargeted: $importFlow.isDropTargeted) { providers in
                importFlow.handleDroppedMedia(providers, targetAlbumID: albumID, viewModel: viewModel)
            }
            // Always-present overlay driven by opacity; toggling it with `if`
            // during a drag breaks Catalyst's drag tracking and leaves the
            // "Drop to import" overlay stuck on screen.
            .overlay {
                DropImportOverlayView()
                    .opacity(importFlow.isDropTargeted ? 1 : 0)
                    .animation(.easeInOut(duration: 0.15), value: importFlow.isDropTargeted)
            }
        }
        .task(id: items.map(\.id)) {
            await viewModel.loadMissingVideoDurations(itemIDs: items.map(\.id))
        }
        .navigationTitle(navigationTitle(albumName: searchesWholeSpace ? String(localized: "搜索当前空间") : viewModel.album(for: albumID)?.displayName, selectedCount: selectedItemIDs.count, totalCount: totalItemCount))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(MediaSearchFieldStyle(
            text: searchQueryBinding.text,
            isPresented: $isAlbumSearchPresented,
            usesExplicitPresentation: usesToolbarSearchButton,
            placement: searchFieldPlacement,
            prompt: searchesWholeSpace ? String(localized: "搜索照片、视频和相册") : String(localized: "在此相册中搜索"),
            focus: $searchFocused,
            isEnabled: sharedSearchQuery == nil && !isSelecting
        ))
        .task(id: isAlbumSearchPresented) {
            guard isAlbumSearchPresented, searchIsAvailable else { return }
            await Task.yield()
            guard !Task.isCancelled, isAlbumSearchPresented, searchIsAvailable else { return }
            searchFocused = true
        }
        .task {
            if searchesWholeSpace && !hasFocusedSearch && !searchQuery.isActive {
                hasFocusedSearch = true
                await Task.yield()
                guard searchIsAvailable, automaticallyFocusesSearch else { return }
                searchFocused = true
            }
        }
        .task(id: searchRequest) {
            let request = searchRequest
            guard usesSearchResults, request.enabled,
                  !searchesWholeSpace || request.query.isActive else {
                matchingItems = []
                isSearching = false
                return
            }
            isSearching = true
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let matches = await viewModel.searchItems(query: request.query, albumID: request.albumID, wholeSpace: request.wholeSpace)
            guard !Task.isCancelled, searchIsAvailable, request == searchRequest else { return }
            matchingItems = matches
            isSearching = false
        }
        .onChange(of: searchQuery) { _, _ in
            matchingItems = []
            isSearching = usesSearchResults && (!searchesWholeSpace || searchQuery.isActive)
            visibleItemLimit = initialVisibleItemLimit
            exitSelectionMode()
        }
        .onChange(of: viewModel.mediaPresentationRevision) { _, _ in
            let validIDs = Set(viewModel.items.map(\.id))
            selectedItemIDs.formIntersection(validIDs)
            if usesSearchResults {
                matchingItems.removeAll { !validIDs.contains($0.id) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            exportPreparationTask?.cancel()
            exportPreparationTask = nil
            isPreparingExport = false
            showingExportPreparationSheet = false
            pendingSharePayload = nil
            activeSharePayload = nil
            viewModel.isDraggingVaultItems = false
            searchIsAvailable = false
            matchingItems = []
            isSearching = false
            searchQuery = MediaSearchQuery()
            searchFocused = false
            isAlbumSearchPresented = false
            showingSearchFilters = false
            previewSelection = nil
            photoPreviewItemID = nil
            exitSelectionMode()
        }
        .onDisappear {
            viewModel.isDraggingVaultItems = false
        }
        .toolbar {
            if searchFocused {
                ToolbarItem(placement: .keyboard) {
                    Button(String(localized: "完成")) { searchFocused = false }
                }
            }

            topBarToolbar(currentSortOption: currentSortOption)
        }
        .overlay(alignment: .bottom) {
            if isSelecting {
                selectionActionBar(albumKind: albumKind)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .background(.clear)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(response: 0.30, dampingFraction: 0.86), value: isSelecting)
            }
        }
        .mediaImportFlow(
            controller: importFlow,
            viewModel: viewModel,
            deleteOriginalAfterImport: deleteImportedSystemAssetsAfterImport,
            targetAlbumID: { albumID }
        )
        .sheet(isPresented: $showingAlbumPicker) {
            AlbumSelectionSheet(viewModel: viewModel, currentAlbumID: albumID, selectedItemIDs: selectedItemIDs)
        }
        .sheet(isPresented: $showingCustomSort) {
            AlbumCustomSortView(viewModel: viewModel, albumID: albumID)
        }
        .nativeActivitySheet(item: $activeSharePayload) { payload in
            let urls = payload.items.flatMap(\.allURLs)
            return NativeActivitySheetConfiguration(
                activityItems: urls,
                applicationActivities: MediaExportSupport.applicationActivities(for: payload.items),
                excludedActivityTypes: MediaExportSupport.excludedActivityTypes(for: payload.items),
                onComplete: {
                    viewModel.clearExportedTemporaryURLs(urls)
                }
            )
        }
        .sheet(isPresented: $showingExportPreparationSheet, onDismiss: {
            if let pending = pendingSharePayload {
                pendingSharePayload = nil
                activeSharePayload = pending
            }
        }) {
            exportPreparationSheet
        }
        .sheet(item: detailItemBinding) { detail in
            NavigationStack {
                MediaItemInfoView(detail: detail)
            }
        }
        .sheet(isPresented: importProgressSheetBinding) {
            MediaImportProgressSheet(viewModel: viewModel)
        }
        .background {
            PhotoPreviewPresentation(itemID: $photoPreviewItemID, source: photoTransitionSource) { itemID, close in
                MediaPreviewView(
                    viewModel: viewModel,
                    albumID: albumID,
                    items: previewItems,
                    initialItemID: itemID,
                    photoTransitionSource: photoTransitionSource,
                    closesAfterMutation: usesSearchResults,
                    onDismissOverride: close
                )
            }
            .frame(width: 0, height: 0)
        }
        .fullScreenCover(item: $previewSelection) { selection in
            let previewItems = self.previewItems
            if albumKind?.isSecure == true {
                if let selectedItem = previewItems.first(where: { $0.id == selection.id }) {
                    SecureMediaPreviewView(
                        viewModel: viewModel,
                        albumID: albumID,
                        item: selectedItem
                    )
                } else {
                    Color.black
                        .ignoresSafeArea()
                        .onAppear {
                            previewSelection = nil
                        }
                }
            } else {
                MediaPreviewView(
                    viewModel: viewModel,
                    albumID: albumID,
                    items: previewItems,
                    initialItemID: selection.id,
                    closesAfterMutation: usesSearchResults
                )
            }
        }
        .alert(String(localized: "操作失败"), isPresented: errorAlertBinding) {
            Button(String(localized: "好")) {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.lastErrorMessage ?? String(localized: "出现了一点问题。"))
        }
        .alert(item: $pendingOperation) { pendingOperation in
            let primaryButton: Alert.Button = pendingOperation.kind == .removeFromStrongProtection
                ? .default(Text(pendingOperation.confirmTitle)) { performOperation(pendingOperation) }
                : .destructive(Text(pendingOperation.confirmTitle)) { performOperation(pendingOperation) }
            return Alert(
                title: Text(pendingOperation.title),
                message: Text(pendingOperation.message),
                primaryButton: primaryButton,
                secondaryButton: .cancel()
            )
        }
        .alert(String(localized: "重命名"), isPresented: renameAlertBinding) {
            TextField(String(localized: "名称"), text: $renameText)
            Button(String(localized: "取消"), role: .cancel) {
                renamingItem = nil
                renameText = ""
            }
            Button(String(localized: "保存")) {
                guard let renamingItem else { return }
                viewModel.renameItem(id: renamingItem.id, to: renameText)
                self.renamingItem = nil
                renameText = ""
            }
        } message: {
            Text(String(localized: "修改这个项目在应用内显示的名称。"))
        }
        .overlay {
            if totalItemCount == 0 && !isSearching {
                ContentUnavailableView {
                    Label(searchesWholeSpace && !searchQuery.isActive ? String(localized: "搜索当前空间") : (usesSearchResults ? String(localized: "未找到结果") : String(localized: "暂无内容")), systemImage: usesSearchResults ? "magnifyingglass" : "photo.on.rectangle.angled")
                } description: {
                    Text(searchesWholeSpace && !searchQuery.isActive ? String(localized: "输入名称，或使用筛选查找照片与视频。") : (usesSearchResults ? String(localized: "尝试其他名称，或调整筛选条件。") : ""))
                } actions: {
                    if allowsImportInCurrentAlbum && !usesSearchResults && !isSelecting {
                        Menu {
                            importMenuButtons
                        } label: {
                            Label(String(localized: "导入"), systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { searchSummary }
        .onChange(of: albumID) { _, _ in
            visibleItemLimit = initialVisibleItemLimit
            searchQuery = MediaSearchQuery()
        }
        .onChange(of: totalItemCount) { _, newCount in
            visibleItemLimit = min(max(visibleItemLimit, initialVisibleItemLimit), max(newCount, initialVisibleItemLimit))
        }
    }

    @ViewBuilder
    private var searchSummary: some View {
        if searchIsAvailable && searchQuery.isActive {
            VStack(alignment: .leading, spacing: 8) {
                if searchesWholeSpace && !searchQuery.normalizedText.isEmpty {
                    let albums = viewModel.searchAlbums(text: searchQuery.text)
                    if !albums.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(viewModel: viewModel, albumID: album.id)
                                    } label: {
                                        Label(album.name, systemImage: "rectangle.stack")
                                            .padding(.horizontal, 12).frame(minHeight: 44)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                        .accessibilityLabel(String(localized: "匹配的相册"))
                    }
                }
                if searchQuery.isActive { searchStatus }
            }
            .padding(.horizontal).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background)
        }
    }

    private var searchStatus: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if isSearching {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "正在搜索"))
                    } else {
                        Text(String.localizedStringWithFormat(String(localized: "%lld 个结果"), Int64(matchingItems.count)))
                    }
                }
                if searchQuery.type != .all {
                    Text(searchQuery.type.title)
                }
                if searchQuery.usesDateRange {
                    Text("\(searchQuery.dateField.title): \(searchQuery.startDate.formatted(date: .abbreviated, time: .omitted)) – \(searchQuery.endDate.formatted(date: .abbreviated, time: .omitted))")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if searchQuery.type != .all || searchQuery.usesDateRange {
                Button(String(localized: "清除筛选")) { clearSearchFilters() }
                    .frame(minHeight: 44)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .font(.subheadline).foregroundStyle(.secondary)
    }

    private func clearSearchFilters() {
        let text = searchQuery.text
        searchQuery = MediaSearchQuery()
        searchQuery.text = text
    }

    @ViewBuilder
    private func albumContent(
        items: [VaultItem],
        totalItemCount: Int,
        albumKind: MediaAlbumKind?,
        isSecureAlbum: Bool,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        if isSecureAlbum {
            secureAlbumContent(items: items, totalItemCount: totalItemCount, albumKind: albumKind, scrollProxy: scrollProxy)
                .background(platformAlbumBackground.ignoresSafeArea())
        } else {
            regularAlbumContent(items: items, totalItemCount: totalItemCount, albumKind: albumKind, scrollProxy: scrollProxy)
                .background(platformAlbumBackground)
        }
    }

    @ViewBuilder
    private func regularAlbumContent(
        items: [VaultItem],
        totalItemCount: Int,
        albumKind: MediaAlbumKind?,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        ZoomableMediaGridView(
            items: items,
            columnCount: $regularGridColumnCount,
            contentInsetBottom: selectionBottomInset,
            renderToken: viewModel.mediaPresentationRevision,
            currentAlbumID: albumID,
            photoTransitionSource: photoTransitionSource,
            allItems: { previewItems },
            onRevealItems: { [limit = $visibleItemLimit] requiredCount in
                limit.wrappedValue = max(limit.wrappedValue, requiredCount)
            },
            selectedItemIDs: selectedItemIDs,
            isSelecting: isSelecting,
            onReachEnd: { item in
                loadMoreItemsIfNeeded(currentItem: item, displayedItems: items, totalItemCount: totalItemCount)
            },
            onOpenItem: { itemID in
                searchFocused = false
                #if targetEnvironment(macCatalyst)
                previewSelection = PreviewSelection(id: itemID)
                #else
                if let item = items.first(where: { $0.id == itemID }), item.mediaKind != .video {
                    photoPreviewItemID = itemID
                } else {
                    previewSelection = PreviewSelection(id: itemID)
                }
                #endif
            },
            onSelectionChanged: { nextSelection in
                selectedItemIDs = nextSelection
            },
            onSelectionModeChanged: { isEnabled in
                if isEnabled {
                    if !isSelecting {
                        isSelecting = true
                    }
                } else {
                    isSelecting = false
                    selectedItemIDs.removeAll()
                }
            },
            footerText: { item in
                albumKind == .trash ? trashFooterText(for: item) : nil
            },
            onContextMenuForItem: { item in
                buildRegularGridContextMenu(for: item, albumKind: albumKind)
            },
            onDragItem: { makeDragItemProvider(for: $0, allowExternalExport: $1 && albumKind != .trash) },
            onDragActivityChanged: { viewModel.isDraggingVaultItems = $0 }
        )
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// The internal payload is available without decrypting the file.
    private func makeDragItemProvider(for item: VaultItem, allowExternalExport: Bool) -> NSItemProvider? {
        let provider = NSItemProvider()
        provider.suggestedName = item.name

        let payload = VaultItemDragPayload(
            space: item.space,
            sourceAlbumID: albumID,
            itemID: item.id
        )
        if let encodedPayload = try? JSONEncoder().encode(payload) {
            provider.registerDataRepresentation(
                forTypeIdentifier: UTType.privyVaultItemTransfer.identifier,
                visibility: .ownProcess
            ) { completion in
                completion(encodedPayload, nil)
                return nil
            }
        }

        if allowExternalExport, !item.isStrongProtected, !item.isInTrash,
           let generation = VaultCryptoService.shared.temporaryExportGeneration(for: item.space) {
            let itemID = item.id
            let space = item.space
            let path = item.relativePath
            let filename = item.originalFilename
            let library = viewModel
            provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { completion in
                // Catalyst can synchronously wait on the main thread for this pasteboard flavor.
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let url = try VaultFileStorageService.shared.decryptedTemporaryURL(
                            for: path, originalFilename: filename, space: space, exportGeneration: generation
                        )
                        guard VaultCryptoService.shared.temporaryExportGeneration(for: space) == generation,
                              FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
                            throw CocoaError(.fileReadNoSuchFile)
                        }
                        completion(url.dataRepresentation, nil)
                        Task { @MainActor in
                            library.markDragExportPrepared(itemID: itemID, relativePath: path, generation: generation)
                        }
                    } catch {
                        completion(nil, error)
                    }
                }
                return nil
            }
        }

        return provider
    }

    private func buildRegularGridContextMenu(for item: VaultItem, albumKind: MediaAlbumKind?) -> UIMenu {
        var actions: [UIMenuElement] = []

        actions.append(UIAction(title: String(localized: "选择"), image: UIImage(systemName: "checkmark.circle")) { _ in
            isSelecting = true
            selectedItemIDs = [item.id]
        })
        actions.append(UIAction(title: String(localized: "重命名"), image: UIImage(systemName: "pencil")) { _ in
            renameText = item.name
            renamingItem = item
        })
        actions.append(UIAction(title: String(localized: "显示详情"), image: UIImage(systemName: "info.circle")) { _ in
            detailItemID = item.id
        })

        if albumKind != .trash {
            actions.append(UIAction(title: String(localized: "导出"), image: UIImage(systemName: "square.and.arrow.up")) { _ in
                prepareItemsForExport(Set([item.id]))
            })
        }

        switch albumKind {
        case .trash:
            actions.append(UIAction(title: String(localized: "恢复"), image: UIImage(systemName: "arrow.uturn.backward")) { _ in
                viewModel.restoreFromTrash(itemID: item.id)
            })
            actions.append(UIAction(title: String(localized: "彻底删除"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                requestDestructiveOperation(for: Set([item.id]), albumKind: albumKind)
            })
        case .archive:
            actions.append(UIAction(title: String(localized: "放回"), image: UIImage(systemName: "arrow.uturn.backward.circle")) { _ in
                viewModel.unarchive(itemID: item.id)
            })
            actions.append(UIAction(title: String(localized: "移到回收站"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                requestDestructiveOperation(for: Set([item.id]), albumKind: albumKind)
            })
        default:
            actions.append(UIAction(title: String(localized: "复制"), image: UIImage(systemName: "plus.square.on.square")) { _ in
                viewModel.duplicate(itemIDs: Set([item.id]))
            })
            actions.append(UIAction(title: String(localized: "管理相册"), image: UIImage(systemName: "rectangle.stack")) { _ in
                selectedItemIDs = [item.id]
                showingAlbumPicker = true
            })
            if advancedDataProtectionEnabled && subscriptionManager.currentTier == .fullMember {
                actions.append(UIAction(title: String(localized: "移入强加密媒体库"), image: UIImage(systemName: "lock.shield")) { _ in
                    viewModel.enableStrongProtection(itemIDs: Set([item.id]))
                })
            }
            actions.append(UIAction(title: String(localized: "归档"), image: UIImage(systemName: "archivebox")) { _ in
                viewModel.archive(itemIDs: Set([item.id]))
            })
            actions.append(UIAction(title: destructiveTitle, image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                requestDestructiveOperation(for: Set([item.id]), albumKind: albumKind)
            })
        }

        return UIMenu(children: actions)
    }

    @ViewBuilder
    private func secureAlbumContent(
        items: [VaultItem],
        totalItemCount: Int,
        albumKind: MediaAlbumKind?,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        SecureMediaListView(
            items: items,
            currentAlbumID: albumID,
            renderToken: viewModel.mediaPresentationRevision,
            albumKind: albumKind,
            selectedItemIDs: selectedItemIDs,
            isSelecting: isSelecting,
            contentInsetBottom: selectionBottomInset,
            footerText: { item in
                albumKind == .trash ? trashFooterText(for: item) : nil
            },
            onReachEnd: { item in
                loadMoreItemsIfNeeded(currentItem: item, displayedItems: items, totalItemCount: totalItemCount)
            },
            onOpenItem: { itemID in
                searchFocused = false
                previewSelection = PreviewSelection(id: itemID)
            },
            onSelectionChanged: { nextSelection in
                selectedItemIDs = nextSelection
            },
            onSelectionModeChanged: { isEnabled in
                isSelecting = isEnabled
                if !isEnabled {
                    selectedItemIDs.removeAll()
                }
            },
            onRenameItem: { item in
                renameText = item.name
                renamingItem = item
            },
            onShowDetails: { item in
                detailItemID = item.id
            },
            onManageAlbums: { item in
                selectedItemIDs = [item.id]
                showingAlbumPicker = true
            },
            onRemoveFromStrongProtection: { item in
                requestRemoveFromStrongProtection(for: Set([item.id]))
            },
            onDeleteItem: { item in
                requestDestructiveOperation(for: Set([item.id]), albumKind: albumKind)
            },
            onPermanentDeleteItem: { item in
                requestPermanentDeletion(for: Set([item.id]))
            },
            onDragItem: { makeDragItemProvider(for: $0, allowExternalExport: false) },
            onDragActivityChanged: { viewModel.isDraggingVaultItems = $0 }
        )
        .background(platformAlbumBackground.ignoresSafeArea())
    }

    private var destructiveTitle: String {
        guard let kind = viewModel.album(for: albumID)?.kind else {
            return String(localized: "删除")
        }

        switch kind {
        case .allPhotos, .allVideos:
            return String(localized: "移到回收站")
        case .custom, .secureCustom:
            return String(localized: "移出相册")
        case .secureLibrary:
            return String(localized: "永久删除")
        case .trash:
            return String(localized: "彻底删除")
        case .archive:
            return String(localized: "移到回收站")
        }
    }

    private var deleteButtonTitle: String {
        if viewModel.album(for: albumID)?.kind == .secureLibrary {
            return String(localized: "永久删除")
        }
        return destructiveTitle == String(localized: "移出相册")
            ? String(localized: "移出相册")
            : String(localized: "删除")
    }

    private func loadMoreItemsIfNeeded(currentItem: VaultItem, displayedItems: [VaultItem], totalItemCount: Int) {
        let prefetchThreshold = max(regularGridColumnCount * 2, 10)
        guard totalItemCount > visibleItemLimit,
              displayedItems.count == visibleItemLimit,
              displayedItems.suffix(prefetchThreshold).contains(where: { $0.id == currentItem.id }) else {
            return
        }

        visibleItemLimit = min(visibleItemLimit + visibleItemBatchSize, totalItemCount)
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { renamingItem != nil },
            set: { isPresented in
                if !isPresented {
                    renamingItem = nil
                    renameText = ""
                }
            }
        )
    }

    private var detailItemBinding: Binding<MediaItemDetailInfo?> {
        Binding(
            get: {
                guard let detailItemID else { return nil }
                return viewModel.details(for: detailItemID)
            },
            set: { newValue in
                if newValue == nil {
                    detailItemID = nil
                }
            }
        )
    }

    private var allowsImportInCurrentAlbum: Bool {
        guard !searchesWholeSpace else { return false }
        let kind = viewModel.album(for: albumID)?.kind
        return kind != .trash && kind != .archive
    }

    private var defaultCameraCaptureMode: VaultCameraCaptureMode {
        viewModel.album(for: albumID)?.kind == .allVideos ? .video : .photo
    }

    @ViewBuilder
    private var importMenuButtons: some View {
        if VaultCameraCaptureSupport.isCameraAvailable {
            Button {
                importFlow.beginCameraCapture(initialMode: defaultCameraCaptureMode, viewModel: viewModel)
            } label: {
                Label(String(localized: "拍摄"), systemImage: "camera")
            }
        }
        Button {
            importFlow.beginSystemPhotoImport(
                deleteOriginalAfterImport: deleteImportedSystemAssetsAfterImport,
                viewModel: viewModel
            )
        } label: {
            Label(String(localized: "从相册导入"), systemImage: "photo.on.rectangle")
        }
        Button {
            importFlow.showingFileImporter = true
        } label: {
            Label(String(localized: "从文件导入"), systemImage: "folder")
        }
    }

    @ToolbarContentBuilder
    private func topBarToolbar(currentSortOption: AlbumSortOption) -> some ToolbarContent {
        if previewSelection == nil && photoPreviewItemID == nil {
            if usesToolbarSearchButton && !isSelecting && !isAlbumSearchPresented {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isAlbumSearchPresented = true
                    } label: {
                        Label(String(localized: "在此相册中搜索"), systemImage: "magnifyingglass")
                    }
                    .labelStyle(.iconOnly)
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !isSelecting {
                        Button { enterSelectionMode() } label: {
                            Label(String(localized: "选择"), systemImage: "checkmark.circle")
                        }
                    }
                    if !searchesWholeSpace {
                        if !isSelecting && allowsImportInCurrentAlbum {
                            Menu {
                                importMenuButtons
                            } label: {
                                Label(String(localized: "导入"), systemImage: "plus")
                            }
                        }
                        Menu {
                            ForEach(availableSortOptions) { option in
                                sortOptionButton(for: option, currentSortOption: currentSortOption)
                            }
                        } label: {
                            Label(String(localized: "排序"), systemImage: "arrow.up.arrow.down")
                        }
                    }
                    Button { searchFocused = false; showingSearchFilters = true } label: {
                        Label(String(localized: "筛选"), systemImage: "line.3.horizontal.decrease")
                    }
                } label: {
                    Label(String(localized: "更多"), systemImage: "ellipsis")
                }
                .labelStyle(.iconOnly)
                .popover(isPresented: $showingSearchFilters) {
                    MediaSearchFiltersView(query: searchQueryBinding)
                        .frame(idealWidth: 380, idealHeight: 540)
                        .presentationCompactAdaptation(.sheet)
                        .presentationDetents([.medium, .large])
                }
            }
            if isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "取消")) { exitSelectionMode() }
                }
            }
        }
    }

    private func selectionActionBar(albumKind: MediaAlbumKind?) -> some View {
        HStack(spacing: 0) {
            if albumKind != .trash {
                selectionActionButton(
                    title: String(localized: "导出"),
                    systemImage: "square.and.arrow.up",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty || isPreparingExport
                ) {
                    prepareSelectedItemsForExport()
                }
            }

            if albumKind == .trash {
                selectionActionButton(
                    title: String(localized: "恢复"),
                    systemImage: "arrow.uturn.backward",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    viewModel.restoreFromTrash(itemIDs: selectedItemIDs)
                    isSelecting = false
                    selectedItemIDs.removeAll()
                }
            } else if albumKind == .archive {
                selectionDivider

                selectionActionButton(
                    title: String(localized: "放回"),
                    systemImage: "arrow.uturn.backward.circle",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    viewModel.unarchive(itemIDs: selectedItemIDs)
                    isSelecting = false
                    selectedItemIDs.removeAll()
                }
            } else if albumKind?.isSecure != true {
                selectionDivider

                selectionActionButton(
                    title: String(localized: "归档"),
                    systemImage: "archivebox",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    viewModel.archive(itemIDs: selectedItemIDs)
                    isSelecting = false
                    selectedItemIDs.removeAll()
                }
            }

            if albumKind != .archive && albumKind != .trash {
                selectionDivider
            }

            if albumKind != .trash && albumKind != .archive {
                selectionActionButton(
                    title: String(localized: "相册", comment: "Short album-management label in the bottom action bar"),
                    systemImage: "rectangle.stack",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    showingAlbumPicker = true
                }
            }

            if advancedDataProtectionEnabled && subscriptionManager.currentTier == .fullMember && albumKind == .secureLibrary {
                selectionDivider
                selectionActionButton(
                    title: String(localized: "移出强加密"),
                    systemImage: "lock.open",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    requestRemoveFromStrongProtection(for: selectedItemIDs)
                }
            } else if advancedDataProtectionEnabled,
                      subscriptionManager.currentTier == .fullMember,
                      albumKind != .trash,
                      albumKind != .archive,
                      albumKind?.isSecure != true {
                selectionDivider
                selectionActionButton(
                    title: String(localized: "强加密"),
                    systemImage: "lock.shield",
                    role: nil,
                    isDisabled: selectedItemIDs.isEmpty
                ) {
                    viewModel.enableStrongProtection(itemIDs: selectedItemIDs)
                    selectedItemIDs.removeAll()
                    isSelecting = false
                }
            }

            selectionDivider

            selectionActionButton(
                title: deleteButtonTitle,
                systemImage: "trash",
                role: .destructive,
                isDisabled: selectedItemIDs.isEmpty
            ) {
                requestDestructiveOperation(for: selectedItemIDs, albumKind: albumKind)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .modifier(SelectionBarGlassStyle())
    }

    private func enterSelectionMode() {
        searchFocused = false
        isAlbumSearchPresented = false
        previewSelection = nil
        photoPreviewItemID = nil
        detailItemID = nil
        pendingOperation = nil
        isSelecting = true
    }

    private func enterSelectionMode(selecting itemID: UUID) {
        searchFocused = false
        isAlbumSearchPresented = false
        previewSelection = nil
        photoPreviewItemID = nil
        detailItemID = nil
        pendingOperation = nil
        selectedItemIDs = [itemID]
        isSelecting = true
    }

    private func exitSelectionMode() {
        isSelecting = false
        selectedItemIDs.removeAll()
    }

    private var selectionDivider: some View {
        Divider()
            .frame(height: 28)
            .padding(.vertical, 4)
    }

    private func selectionActionButton(
        title: String,
        systemImage: String,
        role: ButtonRole?,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .disabled(isDisabled)
        .buttonStyle(.plain)
    }

    private var availableSortOptions: [AlbumSortOption] {
        guard let kind = viewModel.album(for: albumID)?.kind else {
            return AlbumSortOption.allCases.filter { $0 != .custom }
        }
        switch kind {
        case .trash, .archive:
            return AlbumSortOption.allCases.filter { $0 != .custom }
        default:
            return AlbumSortOption.allCases
        }
    }

    @ViewBuilder
    private func sortOptionButton(
        for option: AlbumSortOption,
        currentSortOption: AlbumSortOption
    ) -> some View {
        Button {
            viewModel.setSortOption(option, for: albumID)
            if option == .custom {
                showingCustomSort = true
            }
        } label: {
            sortOptionLabel(for: option, currentSortOption: currentSortOption)
        }
    }

    @ViewBuilder
    private func sortOptionLabel(
        for option: AlbumSortOption,
        currentSortOption: AlbumSortOption
    ) -> some View {
        if currentSortOption == option {
            Label(option.title, systemImage: "checkmark")
        } else {
            Text(option.title)
        }
    }

    private func toggleSelection(for itemID: UUID) {
        if selectedItemIDs.contains(itemID) {
            selectedItemIDs.remove(itemID)
        } else {
            selectedItemIDs.insert(itemID)
        }
    }

    private func requestDestructiveOperation(for itemIDs: Set<UUID>, albumKind: MediaAlbumKind?) {
        guard !itemIDs.isEmpty else { return }

        let title: String
        let message: String
        let confirmTitle: String
        let kind: PendingMediaOperation.Kind

        switch albumKind {
        case .trash:
            title = String(localized: "彻底删除？")
            message = String(localized: "这些项目将被永久删除，无法从回收站恢复。")
            confirmTitle = String(localized: "彻底删除")
            kind = .permanentlyDelete
        case .custom, .secureCustom:
            title = String(localized: "移出相册？")
            message = String(localized: "这些项目只会从当前相册移出，不会删除原始媒体。")
            confirmTitle = String(localized: "移出")
            kind = .removeFromAlbum
        case .secureLibrary:
            title = String(localized: "永久删除所选项目？")
            message = String(localized: "所选媒体将从设备本地永久删除，不会进入回收站，且无法恢复。")
            confirmTitle = String(localized: "永久删除")
            kind = .permanentlyDelete
        default:
            title = String(localized: "移到回收站？")
            message = String(localized: "这些项目会被放入回收站，可以稍后恢复。")
            confirmTitle = String(localized: "删除")
            kind = .moveToTrash
        }

        pendingOperation = PendingMediaOperation(
            itemIDs: itemIDs,
            kind: kind,
            title: title,
            message: message,
            confirmTitle: confirmTitle
        )
    }

    private func requestRemoveFromStrongProtection(for itemIDs: Set<UUID>) {
        guard !itemIDs.isEmpty else { return }
        pendingOperation = PendingMediaOperation(
            itemIDs: itemIDs,
            kind: .removeFromStrongProtection,
            title: String(localized: "移出强加密？"),
            message: String(localized: "选中的媒体将移出强加密媒体库，并回到普通相册中。移出后将不再受到强加密保护。"),
            confirmTitle: String(localized: "移出")
        )
    }

    private func requestPermanentDeletion(for itemIDs: Set<UUID>) {
        guard !itemIDs.isEmpty else { return }
        pendingOperation = PendingMediaOperation(
            itemIDs: itemIDs,
            kind: .permanentlyDelete,
            title: String(localized: "永久删除所选项目？"),
            message: String(localized: "所选媒体将从设备本地永久删除，不会进入回收站，且无法恢复。"),
            confirmTitle: String(localized: "永久删除")
        )
    }

    private func trashFooterText(for item: VaultItem) -> String {
        let remainingDays = viewModel.trashRemainingDays(for: item)
        if remainingDays <= 0 {
            return String(localized: "即将删除")
        }
        return String.localizedStringWithFormat(String(localized: "还剩 %lld 天"), remainingDays)
    }

    private func performOperation(_ operation: PendingMediaOperation) {
        switch operation.kind {
        case .removeFromStrongProtection:
            viewModel.removeFromStrongProtection(itemIDs: operation.itemIDs)
        case .permanentlyDelete where viewModel.album(for: albumID)?.kind.isSecure == true:
            viewModel.permanentlyDeleteStrongProtected(itemIDs: operation.itemIDs)
        case .permanentlyDelete, .moveToTrash, .removeFromAlbum:
            viewModel.handleDeletion(of: operation.itemIDs, from: albumID)
        }
        selectedItemIDs.removeAll()
        isSelecting = false
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.lastErrorMessage != nil && !viewModel.isImportingMedia },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }

    private var importProgressSheetBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isImportingMedia },
            set: { _ in }
        )
    }

    private var exportPreparationSheet: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ProgressView()
                    .controlSize(.large)

                VStack(spacing: 8) {
                    Text(String(localized: "正在解密并准备所选项目…"))
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.primary)

                    if exportPreparationTotalCount > 0 {
                        Text(String.localizedStringWithFormat(String(localized: "%1$lld / %2$lld"), Int64(exportPreparationCompletedCount), Int64(exportPreparationTotalCount)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(localized: "准备中"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(28)
            .navigationTitle(String(localized: "正在准备导出"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(true)
        }
    }

    private func prepareSelectedItemsForExport() {
        prepareItemsForExport(selectedItemIDs)
    }

    private func prepareItemsForExport(_ itemIDs: Set<UUID>) {
        guard !itemIDs.isEmpty, !isPreparingExport else { return }
        exportPreparationCompletedCount = 0
        exportPreparationTotalCount = itemIDs.count
        isPreparingExport = true
        pendingSharePayload = nil

        let progressSheetTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, isPreparingExport else { return }
            showingExportPreparationSheet = true
        }

        exportPreparationTask?.cancel()
        exportPreparationTask = Task {
            defer {
                progressSheetTask.cancel()
                isPreparingExport = false
                exportPreparationTask = nil
            }
            let result = await viewModel.prepareExportURLs(for: itemIDs) { completed, total in
                exportPreparationCompletedCount = completed
                exportPreparationTotalCount = total
            }

            guard !Task.isCancelled else {
                for item in result.items {
                    for url in item.allURLs {
                        VaultFileStorageService.shared.clearDecryptedTemporaryURLIfManaged(url)
                    }
                }
                showingExportPreparationSheet = false
                return
            }

            if result.failedCount > 0 {
                viewModel.lastErrorMessage = result.items.isEmpty
                    ? String(localized: "导出失败")
                    : String(localized: "部分项目无法导出")
            }

            guard !result.items.isEmpty else {
                showingExportPreparationSheet = false
                return
            }

            let payload = ExportSharePayload(items: result.items)
            if showingExportPreparationSheet {
                pendingSharePayload = payload
                showingExportPreparationSheet = false
            } else {
                activeSharePayload = payload
            }
        }
    }
}


private struct SelectionBarGlassStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(.horizontal, 6)
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color(.separator).opacity(0.2), lineWidth: 0.5)
                }
                .shadow(color: Color.black.opacity(0.08), radius: 10, y: 2)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AlbumDetailView(
            viewModel: PreviewSupport.mediaLibraryViewModel(),
            albumID: UUID()
        )
    }
}
#endif
