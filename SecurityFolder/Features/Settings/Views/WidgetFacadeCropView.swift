import SwiftUI
import UIKit

/// 从当前空间选择普通照片 Sheet。
struct VaultFacadePhotoPickerSheet: View {
    @ObservedObject var library: MediaLibraryViewModel
    let maxSelectionCount: Int
    let onConfirm: ([VaultItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: [UUID] = []

    private var candidateItems: [VaultItem] {
        library.items.filter { item in
            (item.mediaKind == .photo || item.mediaKind == .livePhoto)
                && !item.isStrongProtected
                && !item.isInTrash
        }
    }

    private let columns = [
        GridItem(.adaptive(minimum: 100, maximum: 150), spacing: 4)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if candidateItems.isEmpty {
                    ContentUnavailableView(
                        String(localized: "当前空间暂无可选照片"),
                        systemImage: "photo.on.rectangle.angled",
                        description: Text(String(localized: "仅支持选择当前空间中未移入回收站的普通照片与实况照片。"))
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(candidateItems, id: \.id) { item in
                                let selectedIndex = selectedIDs.firstIndex(of: item.id)
                                let isSelected = selectedIndex != nil
                                let isDisabled = !isSelected && selectedIDs.count >= maxSelectionCount

                                Button {
                                    toggleSelection(item.id)
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        MediaThumbnailView(item: item)
                                            .opacity(isDisabled ? 0.45 : 1.0)

                                        if let selectedIndex {
                                            Text("\(selectedIndex + 1)")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 24, height: 24)
                                                .background(Color.accentColor, in: Circle())
                                                .overlay {
                                                    Circle().stroke(.white, lineWidth: 1.5)
                                                }
                                                .padding(6)
                                        } else {
                                            Circle()
                                                .stroke(.white.opacity(0.85), lineWidth: 1.5)
                                                .background(Circle().fill(.black.opacity(0.22)))
                                                .frame(width: 24, height: 24)
                                                .padding(6)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(isDisabled)
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .navigationTitle(
                String.localizedStringWithFormat(
                    String(localized: "选择照片（%1$lld / %2$lld）"),
                    selectedIDs.count,
                    maxSelectionCount
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "添加")) {
                        let byID = Dictionary(uniqueKeysWithValues: candidateItems.map { ($0.id, $0) })
                        let ordered = selectedIDs.compactMap { byID[$0] }
                        dismiss()
                        onConfirm(ordered)
                    }
                    .disabled(selectedIDs.isEmpty)
                }
            }
        }
    }

    private func toggleSelection(_ id: UUID) {
        if let idx = selectedIDs.firstIndex(of: id) {
            selectedIDs.remove(at: idx)
        } else if selectedIDs.count < maxSelectionCount {
            selectedIDs.append(id)
        }
    }
}

/// 单张照片裁剪与调整位置编辑器。
struct WidgetFacadeCropView: View {
    let albumID: UUID
    let photoItem: WidgetFacadePhotoItem
    let onConfirm: (WidgetFacadePhotoItem) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var sourceImage: UIImage?
    @State private var scale: CGFloat
    @State private var accumulatedScale: CGFloat
    @State private var normalizedOffset: CGSize
    @State private var accumulatedNormalizedOffset: CGSize
    @State private var isSaving = false
    @State private var saveErrorMessage: String?

    private let minScale: CGFloat = 1.0
    private let maxScale: CGFloat = 4.0
    private let mediumAspectRatio: CGFloat = 2.1

    init(
        albumID: UUID,
        photoItem: WidgetFacadePhotoItem,
        onConfirm: @escaping (WidgetFacadePhotoItem) -> Void
    ) {
        self.albumID = albumID
        self.photoItem = photoItem
        self.onConfirm = onConfirm
        let clampedScale = max(1.0, min(4.0, CGFloat(photoItem.cropScale)))
        _scale = State(initialValue: clampedScale)
        _accumulatedScale = State(initialValue: clampedScale)
        let initialOffset = CGSize(width: photoItem.cropOffsetX, height: photoItem.cropOffsetY)
        _normalizedOffset = State(initialValue: initialOffset)
        _accumulatedNormalizedOffset = State(initialValue: initialOffset)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let cropSide = max(160, min(proxy.size.width - 40, proxy.size.height - 170))
                let mediumHeight = cropSide / mediumAspectRatio

                ZStack {
                    Color.black.ignoresSafeArea()

                    if let sourceImage {
                        let baseSize = WidgetFacadeImageProcessor.aspectFillSize(
                            for: sourceImage.size,
                            inSquareSide: cropSide
                        )
                        let clampedOffset = WidgetFacadeImageProcessor.clampedNormalizedOffset(
                            normalizedOffset,
                            imageSize: sourceImage.size,
                            scale: scale
                        )

                        Image(uiImage: sourceImage)
                            .resizable()
                            .frame(width: baseSize.width * scale, height: baseSize.height * scale)
                            .offset(
                                x: clampedOffset.width * cropSide,
                                y: clampedOffset.height * cropSide
                            )
                            .frame(width: cropSide, height: cropSide)
                            .clipped()
                            .contentShape(Rectangle())
                            .gesture(
                                dragGesture(cropSide: cropSide, imageSize: sourceImage.size)
                                    .simultaneously(with: magnificationGesture(imageSize: sourceImage.size))
                            )

                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(.white, lineWidth: 2)
                                .frame(width: cropSide, height: cropSide)

                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(
                                    Color.white.opacity(0.75),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                                )
                                .frame(width: cropSide, height: mediumHeight)
                                .overlay(alignment: .topTrailing) {
                                    Text(String(localized: "横向比例"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.black.opacity(0.5), in: Capsule())
                                        .padding(6)
                                }
                        }
                        .allowsHitTesting(false)
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 12) {
                        Text(String(localized: "拖动或缩放调整画面；外框为方形比例，虚线框为横向比例。"))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)

                        #if targetEnvironment(macCatalyst)
                        if let sourceImage {
                            HStack(spacing: 10) {
                                Image(systemName: "minus.magnifyingglass")
                                    .foregroundStyle(.white.opacity(0.8))
                                Slider(
                                    value: Binding(
                                        get: { Double(scale) },
                                        set: { newValue in
                                            let nextScale = max(minScale, min(maxScale, CGFloat(newValue)))
                                            scale = nextScale
                                            accumulatedScale = nextScale
                                            normalizedOffset = WidgetFacadeImageProcessor.clampedNormalizedOffset(
                                                normalizedOffset,
                                                imageSize: sourceImage.size,
                                                scale: nextScale
                                            )
                                            accumulatedNormalizedOffset = normalizedOffset
                                        }
                                    ),
                                    in: Double(minScale)...Double(maxScale)
                                )
                                .frame(maxWidth: 220)
                                Image(systemName: "plus.magnifyingglass")
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .padding(.horizontal, 24)
                        }
                        #endif

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                scale = 1.0
                                accumulatedScale = 1.0
                                normalizedOffset = .zero
                                accumulatedNormalizedOffset = .zero
                            }
                        } label: {
                            Label(String(localized: "重置"), systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .disabled(isSaving)
                    }
                    .padding(.bottom, 22)
                }
            }
            .navigationTitle(String(localized: "比例"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.black.opacity(0.85), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消")) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "完成")) {
                        commitCrop()
                    }
                    .disabled(sourceImage == nil || isSaving)
                }
            }
        }
        .task {
            let targetAlbumID = albumID
            let filename = photoItem.sourceFilename
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let url = WidgetFacadeStore.photoSourceFileURL(albumID: targetAlbumID, filename: filename),
                      let data = try? Data(contentsOf: url) else {
                    return nil
                }
                return UIImage(data: data)
            }.value
            sourceImage = loaded
        }
        .alert(
            String(localized: "保存失败"),
            isPresented: Binding(
                get: { saveErrorMessage != nil },
                set: { if !$0 { saveErrorMessage = nil } }
            )
        ) {
            Button(String(localized: "好"), role: .cancel) {
                saveErrorMessage = nil
            }
        } message: {
            Text(saveErrorMessage ?? "")
        }
    }

    private func dragGesture(cropSide: CGFloat, imageSize: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let candidate = CGSize(
                    width: accumulatedNormalizedOffset.width + value.translation.width / cropSide,
                    height: accumulatedNormalizedOffset.height + value.translation.height / cropSide
                )
                normalizedOffset = WidgetFacadeImageProcessor.clampedNormalizedOffset(
                    candidate,
                    imageSize: imageSize,
                    scale: scale
                )
            }
            .onEnded { _ in
                accumulatedNormalizedOffset = normalizedOffset
            }
    }

    private func magnificationGesture(imageSize: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let nextScale = max(minScale, min(maxScale, accumulatedScale * value))
                scale = nextScale
                normalizedOffset = WidgetFacadeImageProcessor.clampedNormalizedOffset(
                    normalizedOffset,
                    imageSize: imageSize,
                    scale: nextScale
                )
            }
            .onEnded { _ in
                accumulatedScale = scale
                accumulatedNormalizedOffset = normalizedOffset
            }
    }

    private func commitCrop() {
        guard let sourceImage else { return }
        isSaving = true
        let clampedOffset = WidgetFacadeImageProcessor.clampedNormalizedOffset(
            normalizedOffset,
            imageSize: sourceImage.size,
            scale: scale
        )
        let finalScale = Double(scale)
        let finalOffsetX = Double(clampedOffset.width)
        let finalOffsetY = Double(clampedOffset.height)
        let targetAlbumID = albumID
        let originalItem = photoItem

        Task {
            let updatedItem = await Task.detached(priority: .userInitiated) { () -> WidgetFacadePhotoItem? in
                guard let renderedData = WidgetFacadeImageProcessor.renderDisplayJPEGData(
                    from: sourceImage,
                    cropScale: finalScale,
                    cropOffsetX: finalOffsetX,
                    cropOffsetY: finalOffsetY
                ),
                      let directoryURL = try? WidgetFacadeStore.ensureAlbumDirectoryURL(for: targetAlbumID) else {
                    return nil
                }
                let displayURL = directoryURL.appendingPathComponent(originalItem.displayFilename, isDirectory: false)
                do {
                    try WidgetFacadeImageProcessor.writeWidgetFile(data: renderedData, to: displayURL)
                } catch {
                    return nil
                }
                return WidgetFacadePhotoItem(
                    id: originalItem.id,
                    sourceFilename: originalItem.sourceFilename,
                    displayFilename: originalItem.displayFilename,
                    cropScale: finalScale,
                    cropOffsetX: finalOffsetX,
                    cropOffsetY: finalOffsetY
                )
            }.value

            isSaving = false
            if let updatedItem {
                onConfirm(updatedItem)
                dismiss()
            } else {
                saveErrorMessage = String(localized: "保存裁剪结果失败，请重试。")
            }
        }
    }
}
