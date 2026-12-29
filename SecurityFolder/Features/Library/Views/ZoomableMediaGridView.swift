import GameController
import SwiftUI
import UIKit

struct ZoomableMediaGridView: UIViewControllerRepresentable {
    let items: [VaultItem]
    @Binding var columnCount: Int
    let contentInsetBottom: CGFloat
    let renderToken: Int
    let currentAlbumID: UUID
    let photoTransitionSource: PhotoPreviewTransitionSource
    let allItems: () -> [VaultItem]
    let onRevealItems: (Int) -> Void
    let selectedItemIDs: Set<UUID>
    let isSelecting: Bool
    let onReachEnd: (VaultItem) -> Void
    let onOpenItem: (UUID) -> Void
    let onSelectionChanged: (Set<UUID>) -> Void
    let onSelectionModeChanged: (Bool) -> Void
    let footerText: ((VaultItem) -> String?)?
    let onContextMenuForItem: ((VaultItem) -> UIMenu?)?
    let onDragItem: ((VaultItem, Bool) -> NSItemProvider?)?
    let onDragActivityChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(columnCount: $columnCount)
    }

    func makeUIViewController(context: Context) -> ZoomableMediaGridViewController {
        let controller = ZoomableMediaGridViewController()
        controller.currentAlbumID = currentAlbumID
        controller.items = items
        controller.columnCount = columnCount
        controller.contentInsetBottom = contentInsetBottom
        controller.renderToken = renderToken
        controller.selectedItemIDs = selectedItemIDs
        controller.isSelecting = isSelecting
        controller.onReachEnd = onReachEnd
        controller.onOpenItem = onOpenItem
        controller.onSelectionChanged = onSelectionChanged
        controller.onSelectionModeChanged = onSelectionModeChanged
        controller.footerText = footerText
        controller.onContextMenuForItem = onContextMenuForItem
        controller.onDragItem = onDragItem
        controller.onDragActivityChanged = onDragActivityChanged
        configureTransitionSource(controller)
        controller.onColumnCountChanged = { nextValue in
            DispatchQueue.main.async {
                context.coordinator.columnCount.wrappedValue = nextValue
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: ZoomableMediaGridViewController, context: Context) {
        context.coordinator.columnCount = $columnCount
        let previousSelectedItemIDs = controller.selectedItemIDs
        let previousIsSelecting = controller.isSelecting
        controller.currentAlbumID = currentAlbumID
        controller.items = items
        controller.columnCount = columnCount
        controller.contentInsetBottom = contentInsetBottom
        controller.renderToken = renderToken
        controller.selectedItemIDs = selectedItemIDs
        controller.isSelecting = isSelecting
        controller.onReachEnd = onReachEnd
        controller.onOpenItem = onOpenItem
        controller.onSelectionChanged = onSelectionChanged
        controller.onSelectionModeChanged = onSelectionModeChanged
        controller.footerText = footerText
        controller.onContextMenuForItem = onContextMenuForItem
        controller.onDragItem = onDragItem
        controller.onDragActivityChanged = onDragActivityChanged
        configureTransitionSource(controller)
        controller.onColumnCountChanged = { nextValue in
            DispatchQueue.main.async {
                context.coordinator.columnCount.wrappedValue = nextValue
            }
        }
        let didReload = controller.reloadKeepingPositionIfNeeded()
        if !didReload {
            controller.reconfigureSelectionChanges(from: previousSelectedItemIDs, previousIsSelecting: previousIsSelecting)
        }
    }

    private func configureTransitionSource(_ controller: ZoomableMediaGridViewController) {
        let allItems = allItems
        let onRevealItems = onRevealItems
        photoTransitionSource.thumbnailView = { [weak controller] itemID, reveal in
            guard let controller else { return nil }
            // The preview can page beyond the grid's first loaded batch. Reveal its
            // destination synchronously so UIKit can find a real return thumbnail.
            if reveal, !controller.items.contains(where: { $0.id == itemID }) {
                let availableItems = allItems()
                guard let index = availableItems.firstIndex(where: { $0.id == itemID }) else { return nil }
                let requiredCount = max(controller.items.count, index + 1)
                onRevealItems(requiredCount)
                controller.items = Array(availableItems.prefix(requiredCount))
                controller.reloadKeepingPositionIfNeeded()
            }
            return controller.thumbnailView(for: itemID, revealIfNeeded: reveal)
        }
    }

    final class Coordinator {
        var columnCount: Binding<Int>

        init(columnCount: Binding<Int>) {
            self.columnCount = columnCount
        }
    }
}

final class ZoomableMediaGridViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
    var items: [VaultItem] = []
    var currentAlbumID: UUID?
    var columnCount: Int = 5 {
        didSet {
            guard columnCount != oldValue else { return }
            effectiveColumnCount = CGFloat(columnCount)
            updateLayout(animated: false)
        }
    }
    /// macOS Catalyst drag-out: provides an NSItemProvider for a given vault item.
    /// Set by ZoomableMediaGridView; nil means drag-out is disabled.
    var onDragItem: ((VaultItem, Bool) -> NSItemProvider?)?
    var onDragActivityChanged: ((Bool) -> Void)?
    var contentInsetBottom: CGFloat = 0 {
        didSet {
            collectionView.contentInset.bottom = contentInsetBottom
            collectionView.verticalScrollIndicatorInsets.bottom = contentInsetBottom
        }
    }
    var renderToken: Int = 0
    var selectedItemIDs: Set<UUID> = []
    var isSelecting = false
    var onReachEnd: ((VaultItem) -> Void)?
    var onOpenItem: ((UUID) -> Void)?
    var onSelectionChanged: ((Set<UUID>) -> Void)?
    var onSelectionModeChanged: ((Bool) -> Void)?
    var onColumnCountChanged: ((Int) -> Void)?
    var footerText: ((VaultItem) -> String?)?
    var onContextMenuForItem: ((VaultItem) -> UIMenu?)?

    private let layout = UICollectionViewFlowLayout()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var effectiveColumnCount: CGFloat = 5
    private let snapColumnCounts: [Int] = [2, 3, 4, 5, 6, 7, 8, 9]

    private var platformBackgroundColor: UIColor {
        #if targetEnvironment(macCatalyst)
        .systemBackground
        #else
        .systemGroupedBackground
        #endif
    }
    private let spacing: CGFloat = 4
    private let sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
    private var pinchStartColumnCount: CGFloat = 5
    private var pinchAnchorItemID: UUID?
    private var pinchAnchorScreenOriginY: CGFloat = 0
    private var cellRegistration: UICollectionView.CellRegistration<MediaGridCell, VaultItem>!
    private weak var pinchGesture: UIPinchGestureRecognizer?
    private var lastRenderedItemIDs: [UUID] = []
    private var lastRenderToken: Int = 0
    private var reconfigureGeneration: Int = 0
    private var autoScrollDisplayLink: CADisplayLink?
    private var autoScrollDirection: AutoScrollDirection?
    private var autoScrollSpeed: CGFloat = 0
    private var isDragSelecting = false
    private var dragStartItemID: UUID?
    private var dragBaselineSelectedItemIDs = Set<UUID>()
    private var dragSelectionMode: DragSelectionMode = .select
    private var lastDragLocation: CGPoint?
    private var thumbnailPrefetchTasks: [UUID: Task<Void, Never>] = [:]
    private var pendingPreheatWorkItem: DispatchWorkItem?
    private var preheatBatchTask: Task<Void, Never>?
    private var lastPreheatRangeKey: String?
    private weak var dragSelectGesture: UILongPressGestureRecognizer?
    #if targetEnvironment(macCatalyst)
    private weak var marqueePanGesture: UIPanGestureRecognizer?
    private weak var backgroundTapGesture: UITapGestureRecognizer?
    private let marqueeSelectionView: UIView = {
        let view = UIView()
        view.backgroundColor = UIColor.tintColor.withAlphaComponent(0.14)
        view.layer.borderColor = UIColor.tintColor.cgColor
        view.layer.borderWidth = 1.5
        view.layer.cornerRadius = 4
        view.isUserInteractionEnabled = false
        view.isHidden = true
        return view
    }()
    private var isMarqueeSelecting = false
    private var marqueeStartPoint: CGPoint = .zero
    private var marqueeBaselineSelectedIDs = Set<UUID>()
    private var marqueePreviewSelectedIDs: Set<UUID>?
    private var marqueeModifierFlags: UIKeyModifierFlags = []
    private let externalDragHint: UIStackView = {
        let label = UILabel()
        label.text = String(localized: "文件太大，拖出请使用「导出」。")
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textAlignment = .center

        let hint = UIStackView(arrangedSubviews: [label])
        hint.isLayoutMarginsRelativeArrangement = true
        hint.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        hint.backgroundColor = .secondarySystemBackground
        hint.layer.cornerRadius = 8
        hint.isUserInteractionEnabled = false
        hint.isHidden = true
        hint.translatesAutoresizingMaskIntoConstraints = false
        return hint
    }()
    private var hideExternalDragHintTask: Task<Void, Never>?
    #endif
    private var isDraggingGrid = false
    private var isDeceleratingGrid = false
    private var isPinchingGrid = false
    private var isFastScrolling = false
    private var thumbnailLoadingSuspended = false
    private var lastScrollVelocityY: CGFloat = 0
    private var resumeThumbnailWorkItem: DispatchWorkItem?
    private let fastScrollVelocityThreshold: CGFloat = 1500
    private let idleVelocityThreshold: CGFloat = 300
    private let thumbnailIdleResumeDelay: TimeInterval = 0.15
    private let idleVisibleReconfigureBatchSize = 16
    private let idlePreheatBatchSize = 2

    private enum AutoScrollDirection {
        case up
        case down
    }

    private enum DragSelectionMode {
        case select
        case deselect
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = platformBackgroundColor
        configureCollectionView()
        setThumbnailLoadingSuspended(true, reason: "initial")
        #if targetEnvironment(macCatalyst)
        // Enable Finder drag-out on macOS Catalyst. The delegate is implemented
        // in the extension below; it decrypts to a temp file on demand.
        collectionView.dragDelegate = self
        collectionView.dragInteractionEnabled = true
        view.addSubview(externalDragHint)
        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            externalDragHint.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 12),
            externalDragHint.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
            externalDragHint.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor, constant: 12)
        ])
        #endif
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if collectionView.frame != view.bounds {
            let sizeChanged = collectionView.frame.size != view.bounds.size
            collectionView.frame = view.bounds
            if sizeChanged {
                updateLayout(animated: false)
            }
        }
        scheduleResumeThumbnailLoadingAfterScrollSettles()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        #if targetEnvironment(macCatalyst)
        updateExternalDragHint(isOversized: false)
        finishMarqueeSelection(commit: false)
        #endif
        collectionView.isScrollEnabled = true
        isDragSelecting = false
        stopNativeAutoScroll()
        cancelPendingPreheat()
        cancelPreheatBatch()
        resumeThumbnailWorkItem?.cancel()
        resumeThumbnailWorkItem = nil
        setThumbnailLoadingSuspended(false, reason: "viewWillDisappear")
    }

    deinit {
        stopNativeAutoScroll()
        cancelPendingPreheat()
        cancelPreheatBatch()
        resumeThumbnailWorkItem?.cancel()
        DispatchQueue.main.async {
            VisibleThumbnailRequestCoordinator.shared.setSuspended(false, reason: "deinit")
        }
        thumbnailPrefetchTasks.values.forEach { $0.cancel() }
    }

    @discardableResult
    func reloadKeepingPositionIfNeeded() -> Bool {
        let nextItemIDs = items.map(\.id)
        guard nextItemIDs != lastRenderedItemIDs else {
            if renderToken != lastRenderToken {
                lastRenderToken = renderToken
                let visible = collectionView.indexPathsForVisibleItems.filter { $0.item < items.count }
                collectionView.reconfigureItems(at: visible)
            }
            scheduleResumeThumbnailLoadingAfterScrollSettles()
            return false
        }

        let firstVisible = collectionView.indexPathsForVisibleItems.sorted().first
        let firstVisibleID = firstVisible.flatMap { lastRenderedItemIDs[safe: $0.item] }
        let previousY = firstVisible.flatMap { collectionView.layoutAttributesForItem(at: $0)?.frame.minY }.map { $0 - collectionView.contentOffset.y }

        lastRenderedItemIDs = nextItemIDs
        lastRenderToken = renderToken
        reconfigureGeneration &+= 1
        lastPreheatRangeKey = nil
        collectionView.reloadData()
        updateLayout(animated: false)

        if let firstVisibleID,
           let index = items.firstIndex(where: { $0.id == firstVisibleID }),
           let previousY {
            let indexPath = IndexPath(item: index, section: 0)
            collectionView.layoutIfNeeded()
            if let attributes = collectionView.layoutAttributesForItem(at: indexPath) {
                collectionView.contentOffset.y = clampedOffsetY(attributes.frame.minY - previousY)
            }
        }
        scheduleResumeThumbnailLoadingAfterScrollSettles()
        return true
    }

    func thumbnailView(for itemID: UUID, revealIfNeeded: Bool) -> UIView? {
        guard let index = items.firstIndex(where: { $0.id == itemID }) else { return nil }
        let indexPath = IndexPath(item: index, section: 0)
        if revealIfNeeded, collectionView.cellForItem(at: indexPath) == nil {
            collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
            collectionView.layoutIfNeeded()
        }
        return (collectionView.cellForItem(at: indexPath) as? MediaGridCell)?.transitionThumbnailView
    }

    func reconfigureSelectionChanges(from previousSelectedItemIDs: Set<UUID>, previousIsSelecting: Bool) {
        let changedIDs: Set<UUID>
        if previousIsSelecting != displaysSelection {
            changedIDs = Set(items.map(\.id))
        } else {
            changedIDs = previousSelectedItemIDs.symmetricDifference(displayedSelectedItemIDs)
        }

        let indexPaths = collectionView.indexPathsForVisibleItems.filter { indexPath in
            guard let item = items[safe: indexPath.item] else { return false }
            return changedIDs.contains(item.id)
        }

        guard !indexPaths.isEmpty else {
            return
        }
        collectionView.reconfigureItems(at: indexPaths)
    }

    private func stopNativeAutoScroll() {
        autoScrollDisplayLink?.invalidate()
        autoScrollDisplayLink = nil
        autoScrollDirection = nil
        autoScrollSpeed = 0
    }

    @objc private func handleNativeAutoScrollTick() {
        #if targetEnvironment(macCatalyst)
        let isSelectingWithAutoScroll = isDragSelecting || isMarqueeSelecting
        #else
        let isSelectingWithAutoScroll = isDragSelecting
        #endif
        guard isSelectingWithAutoScroll, let autoScrollDirection else {
            stopNativeAutoScroll()
            return
        }
        let delta = autoScrollSpeed * (autoScrollDirection == .down ? 1 : -1)
        collectionView.contentOffset.y = clampedOffsetY(collectionView.contentOffset.y + delta)
        if var lastDragLocation {
            // Gesture locations are in the collection view content coordinate
            // space, so keep the stored finger point aligned with auto-scroll.
            lastDragLocation.y += delta
            self.lastDragLocation = lastDragLocation
            #if targetEnvironment(macCatalyst)
            if isMarqueeSelecting {
                updateMarqueeSelection(to: lastDragLocation)
            } else {
                selectRange(at: lastDragLocation)
            }
            #else
            selectRange(at: lastDragLocation)
            #endif
        }
        trimPrefetchTasksToCurrentRange()
    }

    private func configureCollectionView() {
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = spacing
        layout.minimumInteritemSpacing = spacing
        layout.sectionInset = sectionInset

        collectionView.backgroundColor = platformBackgroundColor
        collectionView.dataSource = self
        collectionView.prefetchDataSource = self
        collectionView.delegate = self
        collectionView.allowsSelection = true
        collectionView.allowsMultipleSelection = false
        collectionView.alwaysBounceVertical = true
        collectionView.contentInset.bottom = contentInsetBottom
        collectionView.verticalScrollIndicatorInsets.bottom = contentInsetBottom
        view.addSubview(collectionView)

        cellRegistration = UICollectionView.CellRegistration<MediaGridCell, VaultItem> { [weak self] cell, _, item in
            guard let self else { return }
            cell.configure(
                item: item,
                isSelected: displayedSelectedItemIDs.contains(item.id),
                isSelecting: displaysSelection,
                footerText: footerText?(item),
                currentAlbumID: currentAlbumID
            )
        }

        let pinchGesture = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinchGesture.delegate = self
        collectionView.addGestureRecognizer(pinchGesture)
        self.pinchGesture = pinchGesture

        let dragSelectGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleDragSelection(_:)))
        dragSelectGesture.minimumPressDuration = 0.3
        dragSelectGesture.cancelsTouchesInView = true
        #if targetEnvironment(macCatalyst)
        dragSelectGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        #endif
        dragSelectGesture.delegate = self
        collectionView.addGestureRecognizer(dragSelectGesture)
        self.dragSelectGesture = dragSelectGesture

        #if targetEnvironment(macCatalyst)
        collectionView.addSubview(marqueeSelectionView)
        let marqueePanGesture = UIPanGestureRecognizer(target: self, action: #selector(handleMarqueeSelection(_:)))
        marqueePanGesture.maximumNumberOfTouches = 1
        marqueePanGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        marqueePanGesture.allowedScrollTypesMask = []
        marqueePanGesture.delegate = self
        collectionView.addGestureRecognizer(marqueePanGesture)
        self.marqueePanGesture = marqueePanGesture

        let backgroundTapGesture = UITapGestureRecognizer(target: self, action: #selector(clearSelectionFromBackgroundTap))
        backgroundTapGesture.allowedTouchTypes = marqueePanGesture.allowedTouchTypes
        backgroundTapGesture.cancelsTouchesInView = false
        backgroundTapGesture.delegate = self
        backgroundTapGesture.require(toFail: marqueePanGesture)
        collectionView.addGestureRecognizer(backgroundTapGesture)
        self.backgroundTapGesture = backgroundTapGesture
        #endif
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let item = items[indexPath.item]
        return collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: item)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard !isSelecting,
              let indexPath = indexPaths.first,
              let item = items[safe: indexPath.item] else { return nil }
        return UIContextMenuConfiguration(identifier: indexPath as NSIndexPath, previewProvider: nil) { [weak self] _ in
            self?.onContextMenuForItem?(item)
        }
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        let prefetchStartIndex = max(0, items.count - max(columnCount * 2, 10))
        guard indexPath.item >= prefetchStartIndex else { return }
        onReachEnd?(items[indexPath.item])
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let item = items[safe: indexPath.item] else { return }
        collectionView.deselectItem(at: indexPath, animated: false)
        if isSelecting {
            toggleSelection(for: item.id)
        } else {
            onOpenItem?(item.id)
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldBeginMultipleSelectionInteractionAt indexPath: IndexPath) -> Bool {
        // Pinch zoom owns two-finger gestures in the media grid. Continuous
        // selection is handled by the custom long-press drag recognizer below.
        false
    }

    func collectionView(_ collectionView: UICollectionView, didBeginMultipleSelectionInteractionAt indexPath: IndexPath) {
        setSelectionMode(true)
        if let item = items[safe: indexPath.item], !selectedItemIDs.contains(item.id) {
            applySelection(selectedItemIDs.union([item.id]))
        }
    }

    func collectionViewDidEndMultipleSelectionInteraction(_ collectionView: UICollectionView) {
        finishDragSelection()
    }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard !isGridScrollingOrSuspended else { return }
        resumePreheatAfterIdle()
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            guard let item = items[safe: indexPath.item] else { continue }
            thumbnailPrefetchTasks[item.id]?.cancel()
            thumbnailPrefetchTasks.removeValue(forKey: item.id)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let velocityY = scrollView.panGestureRecognizer.velocity(in: scrollView).y
        lastScrollVelocityY = velocityY

        trimPrefetchTasksToCurrentRange()

        if scrollView.isDragging {
            isDraggingGrid = true
            setThumbnailLoadingSuspended(true, reason: "dragging")
            cancelIdleThumbnailResume()
            pausePreheatForScrolling(reason: "scrolling")
        }

        if abs(velocityY) > fastScrollVelocityThreshold {
            setFastScrolling(true, velocityY: velocityY)
            setThumbnailLoadingSuspended(true, reason: "fastScrolling")
            cancelIdleThumbnailResume()
            pausePreheatForScrolling(reason: "scrolling")
            return
        }

        if !isActivelyScrolling {
            setFastScrolling(false, velocityY: velocityY)
            scheduleResumeThumbnailLoadingAfterScrollSettles()
            return
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isDraggingGrid = true
        setThumbnailLoadingSuspended(true, reason: "dragging")
        cancelIdleThumbnailResume()
        pausePreheatForScrolling(reason: "scrolling")
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        isDraggingGrid = false
        isDeceleratingGrid = decelerate
        if decelerate {
            setThumbnailLoadingSuspended(true, reason: "decelerating")
            pausePreheatForScrolling(reason: "scrolling")
        } else {
            scheduleResumeThumbnailLoadingAfterScrollSettles()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        isDeceleratingGrid = false
        scheduleResumeThumbnailLoadingAfterScrollSettles()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        isDraggingGrid = false
        isDeceleratingGrid = false
        scheduleResumeThumbnailLoadingAfterScrollSettles()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let availableWidth = collectionView.bounds.width - sectionInset.left - sectionInset.right - spacing * max(effectiveColumnCount - 1, 0)
        let itemWidth = floor(availableWidth / max(effectiveColumnCount, 1))
        return CGSize(width: itemWidth, height: itemWidth)
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard !isDragSelecting else { return }
        let location = gesture.location(in: collectionView)
        switch gesture.state {
        case .began:
            isPinchingGrid = true
            setThumbnailLoadingSuspended(true, reason: "pinching")
            pausePreheatForScrolling(reason: "pinching")
            cancelIdleThumbnailResume()
            pinchStartColumnCount = effectiveColumnCount
            capturePinchAnchor(at: location)
        case .changed:
            let nextColumns = min(max(pinchStartColumnCount / max(gesture.scale, 0.2), CGFloat(snapColumnCounts.first ?? 3)), CGFloat(snapColumnCounts.last ?? 7))
            effectiveColumnCount = nextColumns
            updateLayout(animated: false)
            preservePinchAnchor()
            trimPrefetchTasksToCurrentRange()
        case .ended, .cancelled, .failed:
            isPinchingGrid = false
            let snapped = nearestColumnCount(to: effectiveColumnCount)
            effectiveColumnCount = CGFloat(snapped)
            columnCount = snapped
            onColumnCountChanged?(snapped)
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.updateLayout(animated: false)
                self.collectionView.layoutIfNeeded()
                self.preservePinchAnchor()
            } completion: { _ in
                self.scheduleResumeThumbnailLoadingAfterScrollSettles()
            }
        default:
            break
        }
    }

    private func capturePinchAnchor(at location: CGPoint) {
        if let indexPath = collectionView.indexPathForItem(at: location),
           let item = items[safe: indexPath.item],
           let attributes = collectionView.layoutAttributesForItem(at: indexPath) {
            pinchAnchorItemID = item.id
            pinchAnchorScreenOriginY = attributes.frame.minY - collectionView.contentOffset.y
            return
        }

        let visibleIndexPaths = collectionView.indexPathsForVisibleItems
        let nearest = visibleIndexPaths.min { lhs, rhs in
            let leftDistance = collectionView.layoutAttributesForItem(at: lhs).map { abs($0.frame.midY - location.y) } ?? .greatestFiniteMagnitude
            let rightDistance = collectionView.layoutAttributesForItem(at: rhs).map { abs($0.frame.midY - location.y) } ?? .greatestFiniteMagnitude
            return leftDistance < rightDistance
        }

        if let nearest,
           let item = items[safe: nearest.item],
           let attributes = collectionView.layoutAttributesForItem(at: nearest) {
            pinchAnchorItemID = item.id
            pinchAnchorScreenOriginY = attributes.frame.minY - collectionView.contentOffset.y
        }
    }

    private func preservePinchAnchor() {
        guard let pinchAnchorItemID,
              let index = items.firstIndex(where: { $0.id == pinchAnchorItemID }) else {
            return
        }
        collectionView.layoutIfNeeded()
        let indexPath = IndexPath(item: index, section: 0)
        guard let attributes = collectionView.layoutAttributesForItem(at: indexPath) else { return }
        collectionView.contentOffset.y = clampedOffsetY(attributes.frame.minY - pinchAnchorScreenOriginY)
    }

    private func updateLayout(animated: Bool) {
        layout.invalidateLayout()
        if animated {
            collectionView.performBatchUpdates(nil)
        }
    }

    @objc private func handleDragSelection(_ gesture: UILongPressGestureRecognizer) {
        let location = gesture.location(in: collectionView)

        switch gesture.state {
        case .began:
            guard let indexPath = collectionView.indexPathForItem(at: location),
                  let item = items[safe: indexPath.item] else { return }
            setSelectionMode(true)
            isDragSelecting = true
            setThumbnailLoadingSuspended(true, reason: "dragSelecting")
            pausePreheatForScrolling(reason: "dragSelecting")
            collectionView.isScrollEnabled = false
            pinchGesture?.isEnabled = false
            dragStartItemID = item.id
            dragBaselineSelectedItemIDs = selectedItemIDs
            dragSelectionMode = selectedItemIDs.contains(item.id) ? .deselect : .select
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectRange(to: item.id)
            updateAutoScroll(for: location)
        case .changed:
            guard isDragSelecting else { return }
            lastDragLocation = location
            selectRange(at: location)
            updateAutoScroll(for: location)
        case .ended, .cancelled, .failed:
            finishDragSelection()
        default:
            break
        }
    }

    private func finishDragSelection() {
        isDragSelecting = false
        dragStartItemID = nil
        dragBaselineSelectedItemIDs.removeAll()
        dragSelectionMode = .select
        lastDragLocation = nil
        collectionView.isScrollEnabled = true
        pinchGesture?.isEnabled = true
        stopNativeAutoScroll()
        scheduleResumeThumbnailLoadingAfterScrollSettles()
    }

    private func setSelectionMode(_ enabled: Bool) {
        guard isSelecting != enabled else { return }
        isSelecting = enabled
        DispatchQueue.main.async { [onSelectionModeChanged] in
            onSelectionModeChanged?(enabled)
        }
        reconfigureSelectionChanges(from: selectedItemIDs, previousIsSelecting: !enabled)
    }

    private func toggleSelection(for itemID: UUID) {
        var nextSelection = selectedItemIDs
        if nextSelection.contains(itemID) {
            nextSelection.remove(itemID)
        } else {
            nextSelection.insert(itemID)
        }
        applySelection(nextSelection)
    }

    private func applySelection(_ nextSelection: Set<UUID>) {
        let previousSelection = selectedItemIDs
        selectedItemIDs = nextSelection
        DispatchQueue.main.async { [onSelectionChanged] in
            onSelectionChanged?(nextSelection)
        }
        reconfigureSelectionChanges(from: previousSelection, previousIsSelecting: isSelecting)
    }

    private func selectRange(at location: CGPoint) {
        guard let indexPath = collectionView.indexPathForItem(at: location),
              let item = items[safe: indexPath.item] else { return }
        selectRange(to: item.id)
    }

    private func selectRange(to itemID: UUID) {
        guard let startItemID = dragStartItemID,
              let startIndex = items.firstIndex(where: { $0.id == startItemID }),
              let endIndex = items.firstIndex(where: { $0.id == itemID }) else {
            return
        }

        let lowerBound = min(startIndex, endIndex)
        let upperBound = max(startIndex, endIndex)
        let rangeIDs = Set(items[lowerBound...upperBound].map(\.id))
        switch dragSelectionMode {
        case .select:
            applySelection(dragBaselineSelectedItemIDs.union(rangeIDs))
        case .deselect:
            applySelection(dragBaselineSelectedItemIDs.subtracting(rangeIDs))
        }
    }

    private func updateAutoScroll(for location: CGPoint) {
        lastDragLocation = location
        #if targetEnvironment(macCatalyst)
        let isSelectingWithAutoScroll = isDragSelecting || isMarqueeSelecting
        #else
        let isSelectingWithAutoScroll = isDragSelecting
        #endif
        guard isSelectingWithAutoScroll else {
            stopNativeAutoScroll()
            return
        }

        // Measure distances from the actual visible content boundaries rather than
        // the raw frame edges. adjustedContentInset accounts for navigation bar
        // top inset and tab-bar / contentInsetBottom at the bottom, so the trigger
        // zone is consistent regardless of the surrounding chrome. The threshold is
        // 160 pt to make edge-scroll reliable in the 3-column /
        // largest-zoom layout where cells are ~122 pt tall.
        let threshold: CGFloat = 160
        let inset = collectionView.adjustedContentInset
        let screenY = location.y - collectionView.bounds.minY
        let topDistance = screenY - inset.top
        let bottomDistance = (collectionView.bounds.maxY - collectionView.bounds.minY) - inset.bottom - screenY

        let nextDirection: AutoScrollDirection?
        let edgeDistance: CGFloat
        if topDistance < threshold {
            nextDirection = .up
            edgeDistance = threshold - max(topDistance, 0)
        } else if bottomDistance < threshold {
            nextDirection = .down
            edgeDistance = threshold - max(bottomDistance, 0)
        } else {
            nextDirection = nil
            edgeDistance = 0
        }

        guard let nextDirection else {
            stopNativeAutoScroll()
            return
        }

        autoScrollDirection = nextDirection
        autoScrollSpeed = max(2, pow(edgeDistance / threshold, 1.35) * 18)
        guard autoScrollDisplayLink == nil else { return }
        let proxy = WeakDisplayLinkTarget { [weak self] in
            self?.handleNativeAutoScrollTick()
        }
        let displayLink = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkTarget.tick))
        displayLink.add(to: .main, forMode: .common)
        autoScrollDisplayLink = displayLink
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil {
            stopNativeAutoScroll()
        }
    }

    private func schedulePreheatAroundVisibleItems(delay: TimeInterval) {
        guard !isGridScrollingOrSuspended else { return }
        cancelPendingPreheat()
        let workItem = DispatchWorkItem { [weak self] in
            self?.preheatAroundVisibleItems()
        }
        pendingPreheatWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelPendingPreheat() {
        pendingPreheatWorkItem?.cancel()
        pendingPreheatWorkItem = nil
    }

    private func cancelPreheatBatch() {
        preheatBatchTask?.cancel()
        preheatBatchTask = nil
    }

    private func trimPrefetchTasksToCurrentRange() {
        guard let range = currentPreheatRange() else { return }
        cancelPrefetchTasks(outside: range.keepIDs)
        if !isDragSelecting || isGridScrollingOrSuspended {
            cancelPreheatBatch()
        }
    }

    private func preheatAroundVisibleItems() {
        guard !isGridScrollingOrSuspended else { return }
        guard let range = currentPreheatRange() else { return }
        let rangeKey = "\(range.startIndex)-\(range.endIndex)-\(Int(round(effectiveColumnCount)))-\(items.count)"
        guard rangeKey != lastPreheatRangeKey else { return }
        lastPreheatRangeKey = rangeKey
        cancelPrefetchTasks(outside: range.keepIDs)

        let side = MediaThumbnailService.gridThumbnailSide
        let size = CGSize(width: side, height: side)
        let targetItems = items[range.startIndex...range.endIndex].filter { item in
            thumbnailPrefetchTasks[item.id] == nil &&
            MediaThumbnailService.shared.cachedThumbnailInMemory(for: item.id, size: size) == nil
        }
        startBatchedThumbnailPrefetch(for: Array(targetItems), size: size)
    }

    private func currentPreheatRange() -> (startIndex: Int, endIndex: Int, keepIDs: Set<UUID>)? {
        guard !items.isEmpty else { return nil }
        let visibleIndexPaths = collectionView.indexPathsForVisibleItems
        guard let firstVisible = visibleIndexPaths.map(\.item).min(),
              let lastVisible = visibleIndexPaths.map(\.item).max() else { return nil }

        let columns = max(1, Int(round(effectiveColumnCount)))
        let rowBuffer = columns
        let startIndex = max(0, firstVisible - rowBuffer)
        let endIndex = min(items.count - 1, lastVisible + rowBuffer)
        let keepIDs = Set(items[startIndex...endIndex].map(\.id))
        return (startIndex, endIndex, keepIDs)
    }

    private func cancelPrefetchTasks(outside keepIDs: Set<UUID>) {
        let removableTaskIDs = thumbnailPrefetchTasks.keys.filter { !keepIDs.contains($0) }
        for itemID in removableTaskIDs {
            guard let task = thumbnailPrefetchTasks[itemID] else { continue }
            task.cancel()
            thumbnailPrefetchTasks.removeValue(forKey: itemID)
        }
    }

    private func startThumbnailPrefetch(for item: VaultItem, size: CGSize) {
        guard !isGridScrollingOrSuspended else { return }
        thumbnailPrefetchTasks[item.id] = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            guard await MainActor.run(body: { !self.isGridScrollingOrSuspended }) else {
                _ = await MainActor.run {
                    self.thumbnailPrefetchTasks.removeValue(forKey: item.id)
                }
                return
            }
            _ = await MediaThumbnailService.shared.thumbnail(for: item, size: size, priority: .utility)
            guard !Task.isCancelled else { return }
            _ = await MainActor.run {
                self.thumbnailPrefetchTasks.removeValue(forKey: item.id)
            }
        }
    }

    private func startBatchedThumbnailPrefetch(for targetItems: [VaultItem], size: CGSize) {
        cancelPreheatBatch()
        guard !targetItems.isEmpty, !isGridScrollingOrSuspended else { return }

        let batchSize = idlePreheatBatchSize
        preheatBatchTask = Task { [weak self] in
            var index = 0
            while index < targetItems.count && !Task.isCancelled {
                let upperBound = min(index + batchSize, targetItems.count)
                let batch = Array(targetItems[index..<upperBound])
                await MainActor.run {
                    guard let self, !self.isGridScrollingOrSuspended else { return }
                    for item in batch {
                        guard self.thumbnailPrefetchTasks[item.id] == nil,
                              MediaThumbnailService.shared.cachedThumbnailInMemory(for: item.id, size: size) == nil else { continue }
                        self.startThumbnailPrefetch(for: item, size: size)
                    }
                }
                index = upperBound
                try? await Task.sleep(nanoseconds: 32_000_000)
            }
        }
    }

    private func setThumbnailLoadingSuspended(_ suspended: Bool, reason: String) {
        guard thumbnailLoadingSuspended != suspended else { return }
        thumbnailLoadingSuspended = suspended
        VisibleThumbnailRequestCoordinator.shared.setSuspended(suspended, reason: reason)
        if suspended {
            lastPreheatRangeKey = nil
            cancelPendingPreheat()
            cancelPreheatBatch()
            thumbnailPrefetchTasks.values.forEach { $0.cancel() }
            thumbnailPrefetchTasks.removeAll()
        }
    }

    private var isActivelyScrolling: Bool {
        collectionView.isDragging ||
            collectionView.isDecelerating ||
            isPinchingGrid ||
            isDragSelecting ||
            abs(lastScrollVelocityY) > fastScrollVelocityThreshold
    }

    private var isGridScrollingOrSuspended: Bool {
        thumbnailLoadingSuspended || isActivelyScrolling
    }

    private func cancelIdleThumbnailResume() {
        resumeThumbnailWorkItem?.cancel()
        resumeThumbnailWorkItem = nil
    }

    private func pausePreheatForScrolling(reason: String) {
        lastPreheatRangeKey = nil
        cancelPendingPreheat()
        cancelPreheatBatch()
        thumbnailPrefetchTasks.values.forEach { $0.cancel() }
        thumbnailPrefetchTasks.removeAll()
    }

    private func resumePreheatAfterIdle() {
        guard !isGridScrollingOrSuspended else { return }
        schedulePreheatAroundVisibleItems(delay: 0.25)
    }

    private func reconfigureVisibleItemsAfterIdleInBatches() {
        let visibleIndexPaths = collectionView.indexPathsForVisibleItems.sorted()
        guard !visibleIndexPaths.isEmpty else {
            resumePreheatAfterIdle()
            return
        }
        reconfigureGeneration &+= 1
        reconfigureVisibleItemsAfterIdleInBatches(visibleIndexPaths, startIndex: 0, generation: reconfigureGeneration)
    }

    private func reconfigureVisibleItemsAfterIdleInBatches(_ visibleIndexPaths: [IndexPath], startIndex: Int, generation: Int) {
        guard generation == reconfigureGeneration else { return }
        guard !isGridScrollingOrSuspended else { return }
        guard startIndex < visibleIndexPaths.count else {
            resumePreheatAfterIdle()
            return
        }

        let itemLimit = min(items.count, collectionView.numberOfItems(inSection: 0))
        let endIndex = min(startIndex + idleVisibleReconfigureBatchSize, visibleIndexPaths.count)
        let batch = visibleIndexPaths[startIndex..<endIndex].filter { $0.section == 0 && $0.item >= 0 && $0.item < itemLimit }
        if !batch.isEmpty {
            VisibleThumbnailRequestCoordinator.shared.performVisibleRequestPass {
                collectionView.reconfigureItems(at: batch)
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.024) { [weak self] in
            self?.reconfigureVisibleItemsAfterIdleInBatches(visibleIndexPaths, startIndex: endIndex, generation: generation)
        }
    }

    private func scheduleResumeThumbnailLoadingAfterScrollSettles() {
        cancelIdleThumbnailResume()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let velocityY = self.collectionView.panGestureRecognizer.velocity(in: self.collectionView).y
            if self.collectionView.isDragging || self.collectionView.isDecelerating || self.isPinchingGrid || self.isDragSelecting || abs(velocityY) > self.idleVelocityThreshold {
                self.scheduleResumeThumbnailLoadingAfterScrollSettles()
                return
            }
            self.isDraggingGrid = false
            self.isDeceleratingGrid = false
            self.setFastScrolling(false, velocityY: velocityY)
            self.setThumbnailLoadingSuspended(false, reason: "idle")
            self.reconfigureVisibleItemsAfterIdleInBatches()
        }
        resumeThumbnailWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + thumbnailIdleResumeDelay, execute: workItem)
    }

    private func setFastScrolling(_ fastScrolling: Bool, velocityY: CGFloat) {
        guard isFastScrolling != fastScrolling else { return }
        isFastScrolling = fastScrolling
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === dragSelectGesture {
            let location = gestureRecognizer.location(in: collectionView)
            return collectionView.indexPathForItem(at: location) != nil
        }
        #if targetEnvironment(macCatalyst)
        if gestureRecognizer === backgroundTapGesture {
            return isSelecting && !isMarqueeSelecting
                && collectionView.indexPathForItem(at: gestureRecognizer.location(in: collectionView)) == nil
        }
        if gestureRecognizer === marqueePanGesture {
            return !isDragSelecting && !isPinchingGrid
        }
        #endif
        if gestureRecognizer === pinchGesture {
            return !isDragSelecting
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === dragSelectGesture || otherGestureRecognizer === dragSelectGesture {
            return false
        }
        #if targetEnvironment(macCatalyst)
        if gestureRecognizer === marqueePanGesture || otherGestureRecognizer === marqueePanGesture {
            return false
        }
        #endif
        if gestureRecognizer === pinchGesture || otherGestureRecognizer === pinchGesture {
            return !isDragSelecting
        }
        return true
    }

    #if targetEnvironment(macCatalyst)
    @objc private func clearSelectionFromBackgroundTap() {
        guard !isMarqueeSelecting else { return }
        applySelection([])
        setSelectionMode(false)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === marqueePanGesture else { return true }
        let startPoint = touch.location(in: collectionView)
        guard collectionView.indexPathForItem(at: startPoint) == nil else { return false }
        marqueeStartPoint = startPoint
        return true
    }

    @objc private func handleMarqueeSelection(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: collectionView)

        switch gesture.state {
        case .began:
            isMarqueeSelecting = true
            marqueeModifierFlags = gesture.modifierFlags
            let keepsExistingSelection = marqueeModifierFlags.contains(.command) || marqueeModifierFlags.contains(.shift)
            marqueeBaselineSelectedIDs = keepsExistingSelection ? selectedItemIDs : []
            marqueeSelectionView.frame = CGRect(origin: location, size: .zero)
            marqueeSelectionView.isHidden = false
            collectionView.bringSubviewToFront(marqueeSelectionView)
            updateMarqueeSelection(to: location)
            updateAutoScroll(for: location)
        case .changed:
            guard isMarqueeSelecting else { return }
            updateMarqueeSelection(to: location)
            updateAutoScroll(for: location)
        case .ended:
            finishMarqueeSelection(commit: true)
        case .cancelled, .failed:
            finishMarqueeSelection(commit: false)
        default:
            break
        }
    }

    private func updateMarqueeSelection(to location: CGPoint) {
        let rect = CGRect(
            x: min(marqueeStartPoint.x, location.x),
            y: min(marqueeStartPoint.y, location.y),
            width: abs(location.x - marqueeStartPoint.x),
            height: abs(location.y - marqueeStartPoint.y)
        )
        marqueeSelectionView.frame = rect

        let hitAttributes = collectionView.collectionViewLayout.layoutAttributesForElements(in: rect) ?? []
        let hitIDs = Set(
            hitAttributes
                .filter { $0.representedElementCategory == .cell }
                .compactMap { items[safe: $0.indexPath.item]?.id }
        )

        let nextSelection: Set<UUID>
        if marqueeModifierFlags.contains(.command) {
            nextSelection = marqueeBaselineSelectedIDs.symmetricDifference(hitIDs)
        } else {
            nextSelection = marqueeBaselineSelectedIDs.union(hitIDs)
        }
        let previousIDs = displayedSelectedItemIDs
        let previousIsSelecting = displaysSelection
        marqueePreviewSelectedIDs = nextSelection
        reconfigureSelectionChanges(from: previousIDs, previousIsSelecting: previousIsSelecting)
    }

    private func finishMarqueeSelection(commit: Bool) {
        guard isMarqueeSelecting else { return }
        let previewIDs = displayedSelectedItemIDs
        marqueePreviewSelectedIDs = nil
        isMarqueeSelecting = false
        lastDragLocation = nil
        stopNativeAutoScroll()
        marqueeSelectionView.isHidden = true
        marqueeSelectionView.frame = .zero
        marqueeBaselineSelectedIDs.removeAll()
        marqueeModifierFlags = []
        if commit {
            applySelection(previewIDs)
            setSelectionMode(!previewIDs.isEmpty)
        }
        reconfigureSelectionChanges(from: previewIDs, previousIsSelecting: true)
    }
    #endif

    private var displayedSelectedItemIDs: Set<UUID> {
        #if targetEnvironment(macCatalyst)
        marqueePreviewSelectedIDs ?? selectedItemIDs
        #else
        selectedItemIDs
        #endif
    }

    private var displaysSelection: Bool {
        #if targetEnvironment(macCatalyst)
        isSelecting || marqueePreviewSelectedIDs != nil
        #else
        isSelecting
        #endif
    }

    private func nearestColumnCount(to value: CGFloat) -> Int {
        snapColumnCounts.min { lhs, rhs in
            abs(CGFloat(lhs) - value) < abs(CGFloat(rhs) - value)
        } ?? 5
    }

    private func clampedOffsetY(_ proposedY: CGFloat) -> CGFloat {
        let minY = -collectionView.adjustedContentInset.top
        let maxY = max(
            minY,
            collectionView.contentSize.height - collectionView.bounds.height + collectionView.adjustedContentInset.bottom
        )
        return min(max(proposedY, minY), maxY)
    }
}


#if targetEnvironment(macCatalyst)
extension ZoomableMediaGridViewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard let item = items[safe: indexPath.item] else { return [] }
        return makeDragItems(startingWith: item)
    }

    private func makeDragItems(startingWith item: VaultItem) -> [UIDragItem] {
        guard let onDragItem else { return [] }
        let targets = mediaDragTargets(startingWith: item, items: items, selecting: isSelecting, selectedItemIDs: selectedItemIDs)
        // Finder can wait synchronously for the URL. Larger batches use the export sheet.
        var remainingBytes = Int64(10 * 1024 * 1024)
        var isOversized = false
        let allowsExport = targets.allSatisfy { !$0.isInTrash && !$0.isStrongProtected }
        let offersExternalFiles = allowsExport && targets.allSatisfy { item in
            let bytes = VaultFileStorageService.shared.byteCount(for: item.relativePath)
            guard bytes > 0 else { return false }
            guard bytes <= remainingBytes else {
                isOversized = true
                return false
            }
            remainingBytes -= bytes
            return true
        }
        updateExternalDragHint(isOversized: isOversized)
        return targets.compactMap { onDragItem($0, offersExternalFiles).map { UIDragItem(itemProvider: $0) } }
    }

    private func updateExternalDragHint(isOversized: Bool) {
        hideExternalDragHintTask?.cancel()
        externalDragHint.isHidden = !isOversized
        guard isOversized else { return }
        let deadline = ContinuousClock.now + .seconds(4)
        hideExternalDragHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.externalDragHint.isHidden = true
        }
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionWillBegin session: UIDragSession) {
        onDragActivityChanged?(true)
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionDidEnd session: UIDragSession) {
        onDragActivityChanged?(false)
    }

    /// Round-rect preview that matches the cell corner radius.
    func collectionView(
        _ collectionView: UICollectionView,
        dragPreviewParametersForItemAt indexPath: IndexPath
    ) -> UIDragPreviewParameters? {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return nil }
        let params = UIDragPreviewParameters()
        params.backgroundColor = .clear
        params.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: 10)
        return params
    }
}
#endif
