#if !targetEnvironment(macCatalyst)
import PhotosUI
#endif
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 桌面小组件设置页

struct WidgetFacadeSettingsView: View {
    @ObservedObject var session: AppSessionViewModel
    @ObservedObject var library: MediaLibraryViewModel
    @ObservedObject private var subscriptionManager = SubscriptionManager.shared

    @AppStorage(AppSettingsKey.widgetSettingsGuideShown)
    private var widgetSettingsGuideShown = false

    @State private var albums: [WidgetFacadePublicAlbum] = []
    @State private var selectedAlbumID: UUID?
    @State private var showingMembershipSheet = false
    @State private var showingCreateAlbumAlert = false
    @State private var showingGuideAlert = false
    @State private var newAlbumTitleInput = ""
    @State private var pendingDeleteAlbum: WidgetFacadePublicAlbum?
    @State private var imageRevision = UUID()

    private var isProMember: Bool {
        subscriptionManager.currentTier == .fullMember
    }

    private var currentSpaceName: String {
        session.displayName(for: library.space)
    }

    private var sectionFooterText: String {
        String.localizedStringWithFormat(
            String(localized: "当前空间：%@"),
            currentSpaceName
        )
    }

    private var canCreateMoreAlbums: Bool {
        albums.count < QuickEntryConstants.maxFacadeAlbumsPerSpace
            && QuickEntrySettingsStore.canCreateFacadeAlbum(for: library.space)
    }

    var body: some View {
        listContent
            .navigationTitle(String(localized: "桌面小组件"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $selectedAlbumID) { albumID in
                if let album = albums.first(where: { $0.id == albumID }) {
                    WidgetFacadeAlbumEditorView(
                        initialAlbum: album,
                        space: library.space,
                        library: library,
                        onAlbumsChanged: {
                            reloadAlbums()
                        },
                        onDeleted: {
                            selectedAlbumID = nil
                            reloadAlbums()
                        }
                    )
                    #if targetEnvironment(macCatalyst)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .background(SettingsAppearance.pageBackground.ignoresSafeArea())
                    #endif
                }
            }
            .sheet(isPresented: $showingMembershipSheet) {
                NavigationStack {
                    MembershipCenterView(isPresentedAsSheet: true)
                }
            }
            .alert(String(localized: "新建相册"), isPresented: $showingCreateAlbumAlert) {
                TextField(defaultNewAlbumTitle(), text: $newAlbumTitleInput)
                Button(String(localized: "取消"), role: .cancel) {
                    newAlbumTitleInput = ""
                }
                Button(String(localized: "创建")) {
                    confirmCreateNewAlbum()
                }
            }
            .alert(
                String(localized: "删除相册？"),
                isPresented: Binding(
                    get: { pendingDeleteAlbum != nil },
                    set: { isPresented in
                        if !isPresented { pendingDeleteAlbum = nil }
                    }
                ),
                presenting: pendingDeleteAlbum
            ) { album in
                Button(String(localized: "取消"), role: .cancel) {
                    pendingDeleteAlbum = nil
                }
                Button(String(localized: "删除"), role: .destructive) {
                    QuickEntrySettingsStore.deleteFacadeAlbum(id: album.id)
                    pendingDeleteAlbum = nil
                    reloadAlbums()
                }
            } message: { album in
                Text(
                    String.localizedStringWithFormat(
                        String(localized: "将删除小组件相册“%@”，不影响空间内的照片。"),
                        album.title
                    )
                )
            }
            .alert(String(localized: "小组件说明"), isPresented: $showingGuideAlert) {
                Button(String(localized: "知道了"), role: .cancel) {}
            } message: {
                #if targetEnvironment(macCatalyst)
                Text(String(localized: "每个空间可建 1 个相册。添加到桌面后右键编辑选择相册，点击即可进入对应空间。"))
                #else
                Text(String(localized: "每个空间可建 1 个相册。添加到桌面后长按选择相册，点击即可进入对应空间；未选相册时默认打开相机。"))
                #endif
            }
            .onAppear {
                reloadAlbums()
                if !widgetSettingsGuideShown {
                    widgetSettingsGuideShown = true
                    showingGuideAlert = true
                }
            }
            .onChange(of: library.space) { _, _ in
                selectedAlbumID = nil
                reloadAlbums()
            }
            .onChange(of: selectedAlbumID) { _, newValue in
                if newValue == nil {
                    reloadAlbums()
                }
            }
    }

    @ViewBuilder
    private var listContent: some View {
        #if targetEnvironment(macCatalyst)
        MacSettingsPageContainer {
            MacSettingsSection(footer: sectionFooterText) {
                ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                    if index > 0 {
                        Divider()
                    }
                    albumRow(album)
                }

                if albums.isEmpty {
                    MacSettingsActionRow(
                        String(localized: "新建相册"),
                        buttonTitle: String(localized: "新建")
                    ) {
                        createNewAlbum()
                    }
                }
            }
        }
        #else
        List {
            Section {
                ForEach(albums) { album in
                    albumRow(album)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeleteAlbum = album
                            } label: {
                                Label(String(localized: "删除"), systemImage: "trash")
                            }
                        }
                }

                if albums.isEmpty {
                    Button(String(localized: "新建相册")) {
                        createNewAlbum()
                    }
                }
            } footer: {
                Text(sectionFooterText)
            }
        }
        .listStyle(.insetGrouped)
        #endif
    }

    private func albumRow(_ album: WidgetFacadePublicAlbum) -> some View {
        HStack(spacing: 12) {
            Button {
                if isProMember {
                    selectedAlbumID = album.id
                } else {
                    showingMembershipSheet = true
                }
            } label: {
                HStack(spacing: 12) {
                    FacadeAlbumRowThumbnail(
                        album: album,
                        revision: imageRevision
                    )

                    Text(album.title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text(
                        String.localizedStringWithFormat(
                            String(localized: "%lld 张"),
                            album.photos.count
                        )
                    )
                    .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            #if targetEnvironment(macCatalyst)
            Button(role: .destructive) {
                pendingDeleteAlbum = album
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(String(localized: "删除相册"))
            #endif
        }
    }

    private func reloadAlbums() {
        albums = QuickEntrySettingsStore.facadeAlbums(for: library.space)
        imageRevision = UUID()
    }

    private func defaultNewAlbumTitle() -> String {
        let existingTitles = Set(
            WidgetFacadeStore.loadPublicAlbums()
                .map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) }
        )
        var index = 1
        while true {
            let candidate = String.localizedStringWithFormat(String(localized: "相册 %lld"), index)
            if !existingTitles.contains(candidate) {
                return candidate
            }
            index += 1
        }
    }

    private func createNewAlbum() {
        guard isProMember else {
            showingMembershipSheet = true
            return
        }
        guard canCreateMoreAlbums else { return }
        newAlbumTitleInput = defaultNewAlbumTitle()
        showingCreateAlbumAlert = true
    }

    private func confirmCreateNewAlbum() {
        guard isProMember, canCreateMoreAlbums else { return }
        let trimmed = newAlbumTitleInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? defaultNewAlbumTitle() : trimmed
        newAlbumTitleInput = ""
        let newAlbum = WidgetFacadePublicAlbum(
            title: title,
            photos: [],
            borderStyle: .none,
            showsTitle: false,
            rotationInterval: .hourly,
            updatedAt: .now
        )
        if QuickEntrySettingsStore.saveFacadeAlbum(newAlbum, for: library.space) {
            reloadAlbums()
            selectedAlbumID = newAlbum.id
        }
    }
}

// MARK: - 列表行缩略图

private struct FacadeAlbumRowThumbnail: View {
    let album: WidgetFacadePublicAlbum
    let revision: UUID

    @State private var image: UIImage?

    private var loadKey: String {
        "\(album.id.uuidString)-\(album.photos.first?.id.uuidString ?? "none")-\(revision.uuidString)"
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemFill))
                Image(systemName: "photo")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(uiColor: .separator).opacity(0.4), lineWidth: 0.5)
        }
        .task(id: loadKey) {
            let albumID = album.id
            let filename = album.photos.first?.displayFilename
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let filename,
                      let url = WidgetFacadeStore.photoDisplayFileURL(albumID: albumID, filename: filename) else {
                    return nil
                }
                return WidgetFacadeImageProcessor.loadThumbnail(from: url, maxPixelSize: 160)
            }.value
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

private struct FacadePhotoRowThumbnail: View {
    let albumID: UUID
    let photo: WidgetFacadePhotoItem
    let revision: UUID

    @State private var image: UIImage?

    private var loadKey: String {
        "\(photo.id.uuidString)-\(revision.uuidString)"
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color(uiColor: .secondarySystemFill))
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: loadKey) {
            let targetAlbumID = albumID
            let filename = photo.displayFilename
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let url = WidgetFacadeStore.photoDisplayFileURL(albumID: targetAlbumID, filename: filename) else {
                    return nil
                }
                return WidgetFacadeImageProcessor.loadThumbnail(from: url, maxPixelSize: 160)
            }.value
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

// MARK: - 小组件相册编辑器

private struct WidgetFacadeAlbumEditorView: View {
    let space: VaultSpaceKind
    @ObservedObject var library: MediaLibraryViewModel
    let onAlbumsChanged: () -> Void
    let onDeleted: () -> Void

    @State private var album: WidgetFacadePublicAlbum
    @State private var titleInput: String
    @State private var imageRevision = UUID()
    @State private var isImportingPhotos = false
    @State private var importErrorMessage: String?
    @State private var showingVaultPicker = false
    @State private var showingDeleteAlbumAlert = false
    @State private var didDeleteAlbum = false
    @State private var cropTargetPhoto: WidgetFacadePhotoItem?

    #if !targetEnvironment(macCatalyst)
    @State private var selectedSystemPickerItems: [PhotosPickerItem] = []
    @State private var editMode: EditMode = .inactive
    #else
    @State private var showingSystemFileImporter = false
    #endif

    init(
        initialAlbum: WidgetFacadePublicAlbum,
        space: VaultSpaceKind,
        library: MediaLibraryViewModel,
        onAlbumsChanged: @escaping () -> Void,
        onDeleted: @escaping () -> Void
    ) {
        self.space = space
        self.library = library
        self.onAlbumsChanged = onAlbumsChanged
        self.onDeleted = onDeleted
        _album = State(initialValue: initialAlbum)
        _titleInput = State(initialValue: initialAlbum.title)
    }

    private var remainingPhotoSlots: Int {
        max(0, QuickEntryConstants.maxPhotosPerFacadeAlbum - album.photos.count)
    }

    private var resolvedDisplayTitle: String {
        let trimmed = titleInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "小组件相册") : trimmed
    }

    var body: some View {
        editorBody
            .navigationTitle(resolvedDisplayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: titleInput) {
                guard album.title != resolvedDisplayTitle else { return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, album.title != resolvedDisplayTitle else { return }
                persistAlbumChanges()
            }
            .onDisappear {
                if !didDeleteAlbum, album.title != resolvedDisplayTitle {
                    persistAlbumChanges()
                }
            }
            .onChange(of: album.borderStyle) { _, _ in
                persistAlbumChanges()
            }
            .onChange(of: album.rotationInterval) { _, _ in
                persistAlbumChanges()
            }
            #if !targetEnvironment(macCatalyst)
            .onChange(of: selectedSystemPickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                let picked = newItems
                selectedSystemPickerItems = []
                importFromSystemPhotosPicker(picked)
            }
            #else
            .fileImporter(
                isPresented: $showingSystemFileImporter,
                allowedContentTypes: [.image],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case let .success(urls):
                    importFromFileURLs(urls)
                case let .failure(error):
                    importErrorMessage = error.localizedDescription
                }
            }
            #endif
            .sheet(isPresented: $showingVaultPicker) {
                VaultFacadePhotoPickerSheet(
                    library: library,
                    maxSelectionCount: remainingPhotoSlots
                ) { selectedItems in
                    importFromVaultItems(selectedItems)
                }
            }
            .sheet(item: $cropTargetPhoto) { photoItem in
                WidgetFacadeCropView(
                    albumID: album.id,
                    photoItem: photoItem
                ) { updatedItem in
                    applyCroppedPhotoItem(updatedItem)
                }
            }
            .alert(
                String(localized: "导入失败"),
                isPresented: Binding(
                    get: { importErrorMessage != nil },
                    set: { if !$0 { importErrorMessage = nil } }
                )
            ) {
                Button(String(localized: "知道了"), role: .cancel) {
                    importErrorMessage = nil
                }
            } message: {
                Text(importErrorMessage ?? "")
            }
            .alert(String(localized: "删除相册？"), isPresented: $showingDeleteAlbumAlert) {
                Button(String(localized: "取消"), role: .cancel) {}
                Button(String(localized: "删除"), role: .destructive) {
                    didDeleteAlbum = true
                    QuickEntrySettingsStore.deleteFacadeAlbum(id: album.id)
                    onDeleted()
                }
            } message: {
                Text(
                    String.localizedStringWithFormat(
                        String(localized: "将删除小组件相册“%@”，不影响空间内的照片。"),
                        resolvedDisplayTitle
                    )
                )
            }
    }

    @ViewBuilder
    private var editorBody: some View {
        #if targetEnvironment(macCatalyst)
        MacSettingsPageContainer {
            MacSettingsSection {
                HStack {
                    Text(String(localized: "名称"))
                    Spacer()
                    TextField(String(localized: "名称"), text: $titleInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)
                }

                Divider()

                HStack {
                    Text(String(localized: "边框"))
                    Spacer()
                    Picker(String(localized: "边框"), selection: $album.borderStyle) {
                        ForEach(WidgetBorderStyle.allCases) { style in
                            Text(style.displayTitle).tag(style)
                        }
                    }
                    .labelsHidden()
                }

                Divider()

                HStack {
                    Text(String(localized: "轮换"))
                    Spacer()
                    Picker(String(localized: "轮换"), selection: $album.rotationInterval) {
                        ForEach(WidgetRotationInterval.allCases) { interval in
                            Text(interval.displayTitle).tag(interval)
                        }
                    }
                    .labelsHidden()
                }
            }
            .controlSize(.small)
            .pickerStyle(.menu)

            MacSettingsSection(String(localized: "照片")) {
                ForEach(Array(album.photos.enumerated()), id: \.element.id) { index, photo in
                    if index > 0 {
                        Divider()
                    }
                    macPhotoRow(photo: photo, index: index)
                }

                if !album.photos.isEmpty {
                    Divider()
                }

                HStack(spacing: 12) {
                    Button(String(localized: "从相册导入")) {
                        showingSystemFileImporter = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(remainingPhotoSlots == 0 || isImportingPhotos)

                    Button(String(localized: "从当前空间导入")) {
                        showingVaultPicker = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(remainingPhotoSlots == 0 || isImportingPhotos)

                    Spacer()

                    if isImportingPhotos {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }

            MacSettingsSection {
                MacSettingsActionRow(
                    String(localized: "删除相册"),
                    buttonTitle: String(localized: "删除"),
                    role: .destructive
                ) {
                    showingDeleteAlbumAlert = true
                }
                .disabled(isImportingPhotos)
            }
        }
        #else
        List {
            Section {
                TextField(String(localized: "名称"), text: $titleInput)

                Picker(String(localized: "边框"), selection: $album.borderStyle) {
                    ForEach(WidgetBorderStyle.allCases) { style in
                        Text(style.displayTitle).tag(style)
                    }
                }

                Picker(String(localized: "轮换"), selection: $album.rotationInterval) {
                    ForEach(WidgetRotationInterval.allCases) { interval in
                        Text(interval.displayTitle).tag(interval)
                    }
                }
            }

            Section {
                if !album.photos.isEmpty {
                    ForEach(Array(album.photos.enumerated()), id: \.element.id) { index, photo in
                        iosPhotoRow(photo: photo, index: index)
                    }
                    .onMove(perform: movePhotos)
                    .onDelete(perform: deletePhotos)
                }

                PhotosPicker(
                    selection: $selectedSystemPickerItems,
                    maxSelectionCount: max(1, remainingPhotoSlots),
                    matching: .images
                ) {
                    HStack {
                        Text(String(localized: "从相册导入"))
                        Spacer()
                        if isImportingPhotos {
                            ProgressView()
                        }
                    }
                }
                .disabled(remainingPhotoSlots == 0 || isImportingPhotos)

                Button(String(localized: "从当前空间导入")) {
                    showingVaultPicker = true
                }
                .disabled(remainingPhotoSlots == 0 || isImportingPhotos)
            } header: {
                HStack {
                    Text(String(localized: "照片"))
                    Spacer()
                    if album.photos.count > 1 {
                        Button(editMode == .active ? String(localized: "完成") : String(localized: "排序")) {
                            withAnimation {
                                editMode = editMode == .active ? .inactive : .active
                            }
                        }
                        .font(.footnote)
                        .textCase(nil)
                    }
                }
            }

            Section {
                Button(String(localized: "删除相册"), role: .destructive) {
                    showingDeleteAlbumAlert = true
                }
                .disabled(isImportingPhotos)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        #endif
    }

    // MARK: - 照片行（iOS & Mac）

    #if !targetEnvironment(macCatalyst)
    private func iosPhotoRow(photo: WidgetFacadePhotoItem, index: Int) -> some View {
        Button {
            cropTargetPhoto = photo
        } label: {
            HStack(spacing: 12) {
                photoRowThumbnail(photo: photo)

                Text(String.localizedStringWithFormat(String(localized: "第 %lld 张"), index + 1))
                    .foregroundStyle(.primary)

                Spacer()

                Text(String(localized: "比例"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif

    #if targetEnvironment(macCatalyst)
    private func macPhotoRow(photo: WidgetFacadePhotoItem, index: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                cropTargetPhoto = photo
            } label: {
                HStack(spacing: 12) {
                    photoRowThumbnail(photo: photo)
                    Text(String.localizedStringWithFormat(String(localized: "第 %lld 张"), index + 1))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                Button {
                    movePhoto(from: index, to: index - 1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .accessibilityLabel(String(localized: "上移"))

                Button {
                    movePhoto(from: index, to: index + 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(.borderless)
                .disabled(index >= album.photos.count - 1)
                .accessibilityLabel(String(localized: "下移"))

                Button {
                    cropTargetPhoto = photo
                } label: {
                    Image(systemName: "crop")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(String(localized: "比例"))

                Button(role: .destructive) {
                    deletePhoto(photo)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(String(localized: "删除"))
            }
        }
    }
    #endif

    private func photoRowThumbnail(photo: WidgetFacadePhotoItem) -> some View {
        FacadePhotoRowThumbnail(albumID: album.id, photo: photo, revision: imageRevision)
    }

    // MARK: - 导入、裁剪、排序与持久化

    private func persistAlbumChanges() {
        guard !didDeleteAlbum else { return }
        album.title = resolvedDisplayTitle
        album.updatedAt = .now
        QuickEntrySettingsStore.saveFacadeAlbum(album, for: space)
        onAlbumsChanged()
    }

    private func movePhotos(from source: IndexSet, to destination: Int) {
        album.photos.move(fromOffsets: source, toOffset: destination)
        imageRevision = UUID()
        persistAlbumChanges()
    }

    private func movePhoto(from index: Int, to targetIndex: Int) {
        guard album.photos.indices.contains(index),
              album.photos.indices.contains(targetIndex),
              index != targetIndex else {
            return
        }
        let item = album.photos.remove(at: index)
        album.photos.insert(item, at: targetIndex)
        imageRevision = UUID()
        persistAlbumChanges()
    }

    private func deletePhotos(at offsets: IndexSet) {
        let removed = offsets.map { album.photos[$0] }
        album.photos.remove(atOffsets: offsets)
        for photo in removed {
            removeFiles(for: photo)
        }
        #if !targetEnvironment(macCatalyst)
        if album.photos.count <= 1 {
            editMode = .inactive
        }
        #endif
        imageRevision = UUID()
        persistAlbumChanges()
    }

    private func deletePhoto(_ photo: WidgetFacadePhotoItem) {
        album.photos.removeAll(where: { $0.id == photo.id })
        removeFiles(for: photo)
        imageRevision = UUID()
        persistAlbumChanges()
    }

    private func removeFiles(for photo: WidgetFacadePhotoItem) {
        let fileManager = FileManager.default
        if let srcURL = WidgetFacadeStore.photoSourceFileURL(albumID: album.id, filename: photo.sourceFilename) {
            try? fileManager.removeItem(at: srcURL)
        }
        if let dispURL = WidgetFacadeStore.photoDisplayFileURL(albumID: album.id, filename: photo.displayFilename) {
            try? fileManager.removeItem(at: dispURL)
        }
    }

    private func applyCroppedPhotoItem(_ updatedItem: WidgetFacadePhotoItem) {
        guard let index = album.photos.firstIndex(where: { $0.id == updatedItem.id }) else { return }
        album.photos[index] = updatedItem
        imageRevision = UUID()
        persistAlbumChanges()
    }

    #if !targetEnvironment(macCatalyst)
    private func importFromSystemPhotosPicker(_ pickerItems: [PhotosPickerItem]) {
        let slots = remainingPhotoSlots
        guard slots > 0 else { return }
        let itemsToImport = Array(pickerItems.prefix(slots))
        let targetAlbumID = album.id
        isImportingPhotos = true

        Task {
            guard let directoryURL = try? WidgetFacadeStore.ensureAlbumDirectoryURL(for: targetAlbumID) else {
                finishPhotoImport(WidgetFacadeImageImportResult(
                    addedItems: [],
                    errorMessage: String(localized: "无法访问小组件共享存储空间，请重试。")
                ))
                return
            }
            var added: [WidgetFacadePhotoItem] = []
            for pickerItem in itemsToImport {
                guard let data = try? await pickerItem.loadTransferable(type: Data.self) else { continue }
                if let imported = await Task.detached(priority: .userInitiated, operation: {
                    WidgetFacadeImageProcessor.importSingleImage(fromRawData: data, intoDirectory: directoryURL)
                }).value {
                    added.append(imported)
                }
            }
            finishPhotoImport(WidgetFacadeImageImportResult(addedItems: added, errorMessage: nil))
        }
    }
    #endif

    #if targetEnvironment(macCatalyst)
    private func importFromFileURLs(_ urls: [URL]) {
        let slots = remainingPhotoSlots
        guard slots > 0 else { return }
        let targetURLs = Array(urls.prefix(slots))
        let targetAlbumID = album.id
        isImportingPhotos = true

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                guard let directoryURL = try? WidgetFacadeStore.ensureAlbumDirectoryURL(for: targetAlbumID) else {
                    return WidgetFacadeImageImportResult(
                        addedItems: [],
                        errorMessage: String(localized: "无法访问小组件共享存储空间，请重试。")
                    )
                }
                var added: [WidgetFacadePhotoItem] = []
                for url in targetURLs {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessed {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }
                    if let data = try? Data(contentsOf: url),
                       let imported = WidgetFacadeImageProcessor.importSingleImage(fromRawData: data, intoDirectory: directoryURL) {
                        added.append(imported)
                    }
                }
                return WidgetFacadeImageImportResult(addedItems: added, errorMessage: nil)
            }.value
            finishPhotoImport(result)
        }
    }
    #endif

    private struct VaultPhotoImportSnapshot: Sendable {
        let relativePath: String
        let space: VaultSpaceKind
    }

    private func importFromVaultItems(_ items: [VaultItem]) {
        let slots = remainingPhotoSlots
        guard slots > 0 else { return }
        let snapshots = items.prefix(slots).map {
            VaultPhotoImportSnapshot(relativePath: $0.relativePath, space: space)
        }
        let targetAlbumID = album.id
        isImportingPhotos = true

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                guard let directoryURL = try? WidgetFacadeStore.ensureAlbumDirectoryURL(for: targetAlbumID) else {
                    return WidgetFacadeImageImportResult(
                        addedItems: [],
                        errorMessage: String(localized: "无法访问小组件共享存储空间，请重试。")
                    )
                }
                var added: [WidgetFacadePhotoItem] = []
                for snapshot in snapshots {
                    if let decrypted = try? VaultFileStorageService.shared.decryptedData(
                        for: snapshot.relativePath,
                        space: snapshot.space
                    ), let imported = WidgetFacadeImageProcessor.importSingleImage(fromRawData: decrypted, intoDirectory: directoryURL) {
                        added.append(imported)
                    }
                }
                return WidgetFacadeImageImportResult(addedItems: added, errorMessage: nil)
            }.value
            finishPhotoImport(result)
        }
    }

    private func finishPhotoImport(_ result: WidgetFacadeImageImportResult) {
        isImportingPhotos = false
        guard !didDeleteAlbum else {
            for added in result.addedItems {
                removeFiles(for: added)
            }
            return
        }
        if !result.addedItems.isEmpty {
            let available = max(0, QuickEntryConstants.maxPhotosPerFacadeAlbum - album.photos.count)
            let accepted = Array(result.addedItems.prefix(available))
            let rejected = result.addedItems.dropFirst(available)
            for extra in rejected {
                removeFiles(for: extra)
            }
            album.photos.append(contentsOf: accepted)
            imageRevision = UUID()
            persistAlbumChanges()
        }
        if let errorMessage = result.errorMessage {
            importErrorMessage = errorMessage
        } else if result.addedItems.isEmpty {
            importErrorMessage = String(localized: "未能读取所选图片，请重试。")
        }
    }
}
