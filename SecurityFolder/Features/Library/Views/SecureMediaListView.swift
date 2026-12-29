import GameController
import SwiftUI
import UIKit

struct SecureMediaListView: UIViewControllerRepresentable {
    let items: [VaultItem]
    let currentAlbumID: UUID
    let renderToken: Int
    let albumKind: MediaAlbumKind?
    let selectedItemIDs: Set<UUID>
    let isSelecting: Bool
    let contentInsetBottom: CGFloat
    let footerText: (VaultItem) -> String?
    let onReachEnd: (VaultItem) -> Void
    let onOpenItem: (UUID) -> Void
    let onSelectionChanged: (Set<UUID>) -> Void
    let onSelectionModeChanged: (Bool) -> Void
    let onRenameItem: (VaultItem) -> Void
    let onShowDetails: (VaultItem) -> Void
    let onManageAlbums: (VaultItem) -> Void
    let onRemoveFromStrongProtection: (VaultItem) -> Void
    let onDeleteItem: (VaultItem) -> Void
    let onPermanentDeleteItem: (VaultItem) -> Void
    let onDragItem: (VaultItem) -> NSItemProvider?
    let onDragActivityChanged: (Bool) -> Void

    func makeUIViewController(context: Context) -> SecureMediaListViewController {
        let controller = SecureMediaListViewController()
        controller.items = items
        controller.currentAlbumID = currentAlbumID
        controller.renderToken = renderToken
        controller.albumKind = albumKind
        controller.selectedItemIDs = selectedItemIDs
        controller.isSelecting = isSelecting
        controller.contentInsetBottom = contentInsetBottom
        controller.footerText = footerText
        controller.onReachEnd = onReachEnd
        controller.onOpenItem = onOpenItem
        controller.onSelectionChanged = onSelectionChanged
        controller.onSelectionModeChanged = onSelectionModeChanged
        controller.onRenameItem = onRenameItem
        controller.onShowDetails = onShowDetails
        controller.onManageAlbums = onManageAlbums
        controller.onRemoveFromStrongProtection = onRemoveFromStrongProtection
        controller.onDeleteItem = onDeleteItem
        controller.onPermanentDeleteItem = onPermanentDeleteItem
        controller.onDragItem = onDragItem
        controller.onDragActivityChanged = onDragActivityChanged
        return controller
    }

    func updateUIViewController(_ controller: SecureMediaListViewController, context: Context) {
        let previousSelectedItemIDs = controller.selectedItemIDs
        let previousIsSelecting = controller.isSelecting
        controller.currentAlbumID = currentAlbumID
        controller.renderToken = renderToken
        controller.albumKind = albumKind
        controller.contentInsetBottom = contentInsetBottom
        controller.footerText = footerText
        controller.onReachEnd = onReachEnd
        controller.onOpenItem = onOpenItem
        controller.onSelectionChanged = onSelectionChanged
        controller.onSelectionModeChanged = onSelectionModeChanged
        controller.onRenameItem = onRenameItem
        controller.onShowDetails = onShowDetails
        controller.onManageAlbums = onManageAlbums
        controller.onRemoveFromStrongProtection = onRemoveFromStrongProtection
        controller.onDeleteItem = onDeleteItem
        controller.onPermanentDeleteItem = onPermanentDeleteItem
        controller.onDragItem = onDragItem
        controller.onDragActivityChanged = onDragActivityChanged
        controller.selectedItemIDs = selectedItemIDs
        controller.isSelecting = isSelecting
        controller.updateItems(items)
        controller.reconfigureSelectionChanges(from: previousSelectedItemIDs, previousIsSelecting: previousIsSelecting)
    }
}

final class SecureMediaListViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    var items: [VaultItem] = []
    var currentAlbumID: UUID?
    var renderToken = 0
    private var lastRenderToken = -1
    var albumKind: MediaAlbumKind?
    var selectedItemIDs: Set<UUID> = []
    var isSelecting = false
    var contentInsetBottom: CGFloat = 0 {
        didSet {
            tableView.contentInset.bottom = contentInsetBottom
            tableView.verticalScrollIndicatorInsets.bottom = contentInsetBottom
        }
    }
    var footerText: ((VaultItem) -> String?)?
    var onReachEnd: ((VaultItem) -> Void)?
    var onOpenItem: ((UUID) -> Void)?
    var onSelectionChanged: ((Set<UUID>) -> Void)?
    var onSelectionModeChanged: ((Bool) -> Void)?
    var onRenameItem: ((VaultItem) -> Void)?
    var onShowDetails: ((VaultItem) -> Void)?
    var onManageAlbums: ((VaultItem) -> Void)?
    var onRemoveFromStrongProtection: ((VaultItem) -> Void)?
    var onDeleteItem: ((VaultItem) -> Void)?
    var onPermanentDeleteItem: ((VaultItem) -> Void)?
    var onDragItem: ((VaultItem) -> NSItemProvider?)?
    var onDragActivityChanged: ((Bool) -> Void)?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastRenderedItemIDs: [UUID] = []
    private var dragSelectGesture: UILongPressGestureRecognizer?
    private var isDragSelecting = false
    private var dragVisitedItemIDs = Set<UUID>()
    private var lastDragLocation: CGPoint?
    private var autoScrollDisplayLink: CADisplayLink?
    private var autoScrollDirection: AutoScrollDirection?
    private var autoScrollSpeed: CGFloat = 0

    private enum AutoScrollDirection {
        case up
        case down
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isOpaque = true
        view.backgroundColor = platformBackgroundColor
        configureTableView()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tableView.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        finishDragSelection()
    }

    deinit {
        stopAutoScroll()
    }

    func updateItems(_ nextItems: [VaultItem]) {
        let nextIDs = nextItems.map(\.id)
        let shouldReloadAll = nextIDs != lastRenderedItemIDs || renderToken != lastRenderToken
        lastRenderToken = renderToken
        items = nextItems
        guard shouldReloadAll else { return }
        lastRenderedItemIDs = nextIDs
        tableView.reloadData()
    }

    func reconfigureSelectionChanges(from previousSelectedItemIDs: Set<UUID>, previousIsSelecting: Bool) {
        let changedIDs: Set<UUID>
        if previousIsSelecting != isSelecting {
            changedIDs = Set(items.map(\.id))
        } else {
            changedIDs = previousSelectedItemIDs.symmetricDifference(selectedItemIDs)
        }
        reloadVisibleRows(matching: changedIDs)
    }

    private func configureTableView() {
        tableView.isOpaque = true
        tableView.backgroundColor = platformBackgroundColor
        tableView.backgroundView = UIView()
        tableView.backgroundView?.backgroundColor = platformBackgroundColor
        tableView.tableHeaderView = UIView(frame: .zero)
        tableView.tableFooterView = UIView(frame: .zero)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 52, bottom: 0, right: 16)
        tableView.sectionHeaderTopPadding = 0
        tableView.contentInset.bottom = contentInsetBottom
        tableView.verticalScrollIndicatorInsets.bottom = contentInsetBottom
        tableView.allowsSelection = true
        tableView.allowsMultipleSelection = false
        tableView.allowsMultipleSelectionDuringEditing = false
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "SecureMediaRowCell")
        view.addSubview(tableView)

        #if targetEnvironment(macCatalyst)
        tableView.dragDelegate = self
        tableView.dragInteractionEnabled = true
        #endif
        let dragSelectGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleDragSelection(_:)))
        dragSelectGesture.minimumPressDuration = 0.35
        dragSelectGesture.cancelsTouchesInView = false
        dragSelectGesture.delaysTouchesBegan = false
        #if targetEnvironment(macCatalyst)
        dragSelectGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        #endif
        dragSelectGesture.delegate = self
        tableView.addGestureRecognizer(dragSelectGesture)
        self.dragSelectGesture = dragSelectGesture
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SecureMediaRowCell", for: indexPath)
        configure(cell, with: items[indexPath.row])
        return cell
    }

    private var platformBackgroundColor: UIColor {
        #if targetEnvironment(macCatalyst)
        .systemBackground
        #else
        .systemGroupedBackground
        #endif
    }

    private var platformCellBackgroundColor: UIColor {
        #if targetEnvironment(macCatalyst)
        .secondarySystemBackground
        #else
        .secondarySystemGroupedBackground
        #endif
    }

    private func configure(_ cell: UITableViewCell, with item: VaultItem) {
        cell.selectionStyle = isSelecting ? .default : .none
        cell.backgroundColor = platformCellBackgroundColor
        var backgroundConfiguration = UIBackgroundConfiguration.listCell()
        backgroundConfiguration.backgroundColor = platformCellBackgroundColor
        cell.backgroundConfiguration = backgroundConfiguration
        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.name
        content.secondaryText = secureRowSubtitle(for: item)
        content.image = UIImage(systemName: item.mediaKind.symbolName)
        content.imageProperties.tintColor = .secondaryLabel
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.textProperties.color = .label
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0)
        cell.contentConfiguration = content

        cell.accessoryView = nil
        if isSelecting {
            cell.accessoryType = selectedItemIDs.contains(item.id) ? .checkmark : .none
            cell.tintColor = .systemBlue
        } else {
            cell.accessoryType = .disclosureIndicator
            let colors = MediaAlbumColorsView()
            colors.configure(item: item, currentAlbumID: currentAlbumID, isSelecting: false)
            if !colors.isHidden {
                // A custom accessoryView replaces accessoryType, so draw the chevron alongside the colors.
                let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
                chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .default)
                    .applying(UIImage.SymbolConfiguration(weight: .semibold))
                chevron.tintColor = .tertiaryLabel
                chevron.contentMode = .center
                let accessory = UIStackView(arrangedSubviews: [colors, chevron])
                accessory.axis = .horizontal
                accessory.alignment = .center
                accessory.spacing = 8
                accessory.isUserInteractionEnabled = false
                accessory.frame.size = accessory.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
                cell.accessoryView = accessory
            }
        }
    }

    private func secureRowSubtitle(for item: VaultItem) -> String {
        if let footer = footerText?(item), !footer.isEmpty {
            return footer
        }
        return item.mediaKind == .video ? item.videoDurationText : ""
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard indexPath.row == items.count - 1 else { return }
        onReachEnd?(items[indexPath.row])
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard let item = items[safe: indexPath.row] else { return }
        if isSelecting {
            toggleSelection(for: item.id)
        } else {
            onOpenItem?(item.id)
        }
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let item = items[safe: indexPath.row] else { return nil }
        let title = albumKind == .secureCustom
            ? String(localized: "移出相册")
            : String(localized: "永久删除")
        let iconName = albumKind == .secureCustom ? "folder.badge.minus" : "trash"
        let delete = UIContextualAction(style: .destructive, title: title) { [weak self] _, _, completion in
            self?.onDeleteItem?(item)
            completion(true)
        }
        delete.image = UIImage(systemName: iconName)
        return UISwipeActionsConfiguration(actions: [delete])
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let item = items[safe: indexPath.row] else { return nil }
        let edit = UIContextualAction(style: .normal, title: String(localized: "编辑")) { [weak self] _, _, completion in
            self?.enterSelectionMode(selecting: item.id)
            completion(true)
        }
        edit.image = UIImage(systemName: "pencil")
        edit.backgroundColor = .systemBlue
        return UISwipeActionsConfiguration(actions: [edit])
    }

    func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSelecting else {
            return nil
        }
        guard let item = items[safe: indexPath.row] else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            self?.contextMenu(for: item) ?? UIMenu()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dragSelectGesture || otherGestureRecognizer === dragSelectGesture else {
            return false
        }
        // Before the long press actually begins, let the table view keep its
        // native pan/swipe handling. Once drag-selecting starts, we own touch
        // movement until the finger lifts.
        return !isDragSelecting
    }

    @objc private func handleDragSelection(_ gesture: UILongPressGestureRecognizer) {
        let location = gesture.location(in: tableView)
        switch gesture.state {
        case .began:
            guard let indexPath = tableView.indexPathForRow(at: location),
                  let item = items[safe: indexPath.row] else { return }
            if !isSelecting {
                setSelectionMode(true)
                applySelection(selectedItemIDs.union([item.id]))
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                return
            }
            guard isSelecting else {
                return
            }
            isDragSelecting = true
            tableView.isScrollEnabled = false
            dragVisitedItemIDs.removeAll()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            toggleDragSelection(for: item.id)
            updateAutoScroll(for: location)
        case .changed:
            guard isDragSelecting else { return }
            lastDragLocation = location
            if let indexPath = tableView.indexPathForRow(at: location),
               let item = items[safe: indexPath.row] {
                toggleDragSelection(for: item.id)
            }
            updateAutoScroll(for: location)
        case .ended, .cancelled, .failed:
            finishDragSelection()
        default:
            break
        }
    }

    private func contextMenu(for item: VaultItem) -> UIMenu {
        let select = UIAction(title: String(localized: "选择"), image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in
            self?.enterSelectionMode(selecting: item.id)
        }
        let rename = UIAction(title: String(localized: "重命名"), image: UIImage(systemName: "pencil")) { [weak self] _ in
            self?.onRenameItem?(item)
        }
        let details = UIAction(title: String(localized: "显示详情"), image: UIImage(systemName: "info.circle")) { [weak self] _ in
            self?.onShowDetails?(item)
        }

        var actions: [UIMenuElement] = [select, rename, details]
        switch albumKind {
        case .secureLibrary:
            actions.append(UIAction(title: String(localized: "管理相册"), image: UIImage(systemName: "lock.rectangle.stack")) { [weak self] _ in
                self?.onManageAlbums?(item)
            })
            actions.append(UIAction(title: String(localized: "移出强加密媒体库"), image: UIImage(systemName: "lock.open"), attributes: .destructive) { [weak self] _ in
                self?.onRemoveFromStrongProtection?(item)
            })
            actions.append(UIAction(title: String(localized: "永久删除"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.onPermanentDeleteItem?(item)
            })
        case .secureCustom:
            actions.append(UIAction(title: String(localized: "管理相册"), image: UIImage(systemName: "lock.rectangle.stack")) { [weak self] _ in
                self?.onManageAlbums?(item)
            })
            actions.append(UIAction(title: String(localized: "移出相册"), image: UIImage(systemName: "minus.circle"), attributes: .destructive) { [weak self] _ in
                self?.onDeleteItem?(item)
            })
            actions.append(UIAction(title: String(localized: "永久删除"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.onPermanentDeleteItem?(item)
            })
        default:
            actions.append(UIAction(title: String(localized: "永久删除"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.onDeleteItem?(item)
            })
        }
        return UIMenu(children: actions)
    }

    private func enterSelectionMode(selecting itemID: UUID) {
        setSelectionMode(true)
        applySelection([itemID])
    }

    private func setSelectionMode(_ enabled: Bool) {
        guard isSelecting != enabled else { return }
        let previousIsSelecting = isSelecting
        isSelecting = enabled
        if !enabled {
            finishDragSelection()
        }
        DispatchQueue.main.async { [onSelectionModeChanged] in
            onSelectionModeChanged?(enabled)
        }
        reconfigureSelectionChanges(from: selectedItemIDs, previousIsSelecting: previousIsSelecting)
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

    private func toggleDragSelection(for itemID: UUID) {
        guard !dragVisitedItemIDs.contains(itemID) else { return }
        dragVisitedItemIDs.insert(itemID)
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
        reloadVisibleRows(matching: previousSelection.symmetricDifference(nextSelection))
    }

    private func reloadVisibleRows(matching changedIDs: Set<UUID>) {
        guard !changedIDs.isEmpty else { return }
        let indexPaths = tableView.indexPathsForVisibleRows?.filter { indexPath in
            guard let item = items[safe: indexPath.row] else { return false }
            return changedIDs.contains(item.id)
        } ?? []
        guard !indexPaths.isEmpty else { return }
        UIView.performWithoutAnimation {
            tableView.reloadRows(at: indexPaths, with: .none)
        }
    }

    private func updateAutoScroll(for location: CGPoint) {
        lastDragLocation = location
        guard isDragSelecting else {
            stopAutoScroll()
            return
        }
        let threshold: CGFloat = 96
        let topDistance = location.y - tableView.contentOffset.y
        let bottomDistance = tableView.contentOffset.y + tableView.bounds.height - location.y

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
            stopAutoScroll()
            return
        }
        autoScrollDirection = nextDirection
        autoScrollSpeed = max(2, pow(edgeDistance / threshold, 1.35) * 16)
        guard autoScrollDisplayLink == nil else { return }
        let proxy = WeakDisplayLinkTarget { [weak self] in
            self?.handleAutoScrollTick()
        }
        let displayLink = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkTarget.tick))
        displayLink.add(to: .main, forMode: .common)
        autoScrollDisplayLink = displayLink
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil {
            stopAutoScroll()
        }
    }

    @objc private func handleAutoScrollTick() {
        guard isDragSelecting, let autoScrollDirection else {
            stopAutoScroll()
            return
        }
        let delta = autoScrollSpeed * (autoScrollDirection == .down ? 1 : -1)
        let nextOffset = clampedOffsetY(tableView.contentOffset.y + delta)
        let appliedDelta = nextOffset - tableView.contentOffset.y
        guard abs(appliedDelta) > 0.1 else {
            stopAutoScroll()
            return
        }
        tableView.contentOffset.y = nextOffset
        if var lastDragLocation {
            lastDragLocation.y += appliedDelta
            self.lastDragLocation = lastDragLocation
            if let indexPath = tableView.indexPathForRow(at: lastDragLocation),
               let item = items[safe: indexPath.row] {
                toggleDragSelection(for: item.id)
            }
            updateAutoScroll(for: lastDragLocation)
        }
    }

    private func finishDragSelection() {
        guard isDragSelecting || autoScrollDisplayLink != nil else { return }
        isDragSelecting = false
        tableView.isScrollEnabled = true
        dragVisitedItemIDs.removeAll()
        lastDragLocation = nil
        stopAutoScroll()
    }

    private func stopAutoScroll() {
        autoScrollDisplayLink?.invalidate()
        autoScrollDisplayLink = nil
        autoScrollDirection = nil
        autoScrollSpeed = 0
    }

    private func clampedOffsetY(_ proposedY: CGFloat) -> CGFloat {
        let minY = -tableView.adjustedContentInset.top
        let maxY = max(minY, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        return min(max(proposedY, minY), maxY)
    }
}

#if targetEnvironment(macCatalyst)
extension SecureMediaListViewController: UITableViewDragDelegate {
    func tableView(_ tableView: UITableView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        guard let item = items[safe: indexPath.row], let onDragItem else { return [] }
        return mediaDragTargets(startingWith: item, items: items, selecting: isSelecting, selectedItemIDs: selectedItemIDs)
            .compactMap { onDragItem($0).map { UIDragItem(itemProvider: $0) } }
    }

    func tableView(_ tableView: UITableView, dragSessionWillBegin session: UIDragSession) {
        onDragActivityChanged?(true)
    }

    func tableView(_ tableView: UITableView, dragSessionDidEnd session: UIDragSession) {
        onDragActivityChanged?(false)
    }
}

func mediaDragTargets(
    startingWith item: VaultItem,
    items: [VaultItem],
    selecting: Bool,
    selectedItemIDs: Set<UUID>
) -> [VaultItem] {
    selecting && selectedItemIDs.contains(item.id)
        ? items.filter { selectedItemIDs.contains($0.id) }
        : [item]
}

#endif
