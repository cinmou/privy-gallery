import UIKit

final class MediaGridCell: UICollectionViewCell {
    var transitionThumbnailView: UIView { thumbnailImageView }
    private let thumbnailImageView: UIImageView = {
        let v = UIImageView()
        v.contentMode = .scaleAspectFill
        v.clipsToBounds = true
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return v
    }()

    private let placeholderView: UIView = {
        let v = UIView()
        v.backgroundColor = UIColor.secondarySystemFill
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return v
    }()

    private let placeholderIconView: UIImageView = {
        let v = UIImageView()
        v.contentMode = .center
        v.tintColor = .secondaryLabel
        v.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()

    private let livePhotoBadgeView: UIImageView = {
        let view = UIImageView(image: UIImage(systemName: "livephoto"))
        view.contentMode = .center
        view.tintColor = .white
        view.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.6
        view.layer.shadowRadius = 2
        view.layer.shadowOffset = CGSize(width: 0, height: 1)
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let durationLabel: UILabel = {
        let label = UILabel()
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        label.textAlignment = .center
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        label.layer.cornerRadius = 4
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }()

    private let albumColorsView = MediaAlbumColorsView()

    private let selectionRing: UIView = {
        let v = UIView()
        v.layer.cornerRadius = 10
        v.layer.borderWidth = 3
        v.layer.borderColor = UIColor.clear.cgColor
        v.isUserInteractionEnabled = false
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return v
    }()

    private let selectionBadgeContainer: UIView = {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.isHidden = true
        return v
    }()

    private let selectionCircleView: UIView = {
        let v = UIView()
        v.layer.cornerRadius = 12
        v.frame = CGRect(origin: .zero, size: CGSize(width: 24, height: 24))
        return v
    }()

    private let selectionCheckmarkView: UIImageView = {
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        let v = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: cfg))
        v.tintColor = .white
        v.contentMode = .center
        v.frame = CGRect(origin: .zero, size: CGSize(width: 24, height: 24))
        v.isHidden = true
        return v
    }()

    private let footerPillView: UIView = {
        let v = UIView()
        v.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        v.isHidden = true
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }()

    private let footerLabel: UILabel = {
        let l = UILabel()
        l.textColor = .white
        l.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        l.numberOfLines = 1
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }()

    private(set) var currentItemID: UUID?
    private var pendingRequestID: UUID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupViews() {
        contentView.clipsToBounds = true
        contentView.layer.cornerRadius = 10

        placeholderView.frame = contentView.bounds
        contentView.addSubview(placeholderView)

        placeholderView.addSubview(placeholderIconView)

        thumbnailImageView.frame = contentView.bounds
        contentView.addSubview(thumbnailImageView)

        selectionRing.frame = contentView.bounds
        contentView.addSubview(selectionRing)

        contentView.addSubview(livePhotoBadgeView)
        contentView.addSubview(durationLabel)
        albumColorsView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(albumColorsView)
        contentView.addSubview(selectionBadgeContainer)
        selectionBadgeContainer.addSubview(selectionCircleView)
        selectionBadgeContainer.addSubview(selectionCheckmarkView)

        footerPillView.addSubview(footerLabel)
        contentView.addSubview(footerPillView)

        NSLayoutConstraint.activate([
            placeholderIconView.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            placeholderIconView.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),

            durationLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            durationLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            durationLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -4),
            durationLabel.heightAnchor.constraint(equalToConstant: 18),
            albumColorsView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            albumColorsView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),

            livePhotoBadgeView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            livePhotoBadgeView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            livePhotoBadgeView.widthAnchor.constraint(equalToConstant: 20),
            livePhotoBadgeView.heightAnchor.constraint(equalToConstant: 20),

            selectionBadgeContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            selectionBadgeContainer.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            selectionBadgeContainer.widthAnchor.constraint(equalToConstant: 24),
            selectionBadgeContainer.heightAnchor.constraint(equalToConstant: 24),

            footerPillView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            footerPillView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -28),

            footerLabel.topAnchor.constraint(equalTo: footerPillView.topAnchor, constant: 4),
            footerLabel.bottomAnchor.constraint(equalTo: footerPillView.bottomAnchor, constant: -4),
            footerLabel.leadingAnchor.constraint(equalTo: footerPillView.leadingAnchor, constant: 7),
            footerLabel.trailingAnchor.constraint(equalTo: footerPillView.trailingAnchor, constant: -7),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        footerPillView.layer.cornerRadius = footerPillView.bounds.height / 2
    }

    func configure(item: VaultItem, isSelected: Bool, isSelecting: Bool, footerText: String?, currentAlbumID: UUID?) {
        let itemChanged = currentItemID != item.id
        currentItemID = item.id

        if itemChanged {
            cancelPendingRequest()
            thumbnailImageView.image = nil
            placeholderIconView.image = UIImage(systemName: item.mediaKind.symbolName)
            placeholderView.isHidden = false
        }

        livePhotoBadgeView.isHidden = item.mediaKind != .livePhoto
        durationLabel.isHidden = item.mediaKind != .video
        durationLabel.text = " \(item.videoDurationText) "
        albumColorsView.configure(item: item, currentAlbumID: currentAlbumID, isSelecting: isSelecting)

        selectionBadgeContainer.isHidden = !isSelecting
        selectionRing.layer.borderColor = isSelected ? UIColor.tintColor.cgColor : UIColor.clear.cgColor
        selectionCircleView.backgroundColor = isSelected ? .tintColor : UIColor.white.withAlphaComponent(0.2)
        selectionCircleView.layer.borderWidth = isSelected ? 0 : 1.5
        selectionCircleView.layer.borderColor = UIColor.white.cgColor
        selectionCheckmarkView.isHidden = !isSelected

        if let text = footerText {
            footerLabel.text = text
            footerPillView.isHidden = false
        } else {
            footerPillView.isHidden = true
        }

        let side = MediaThumbnailService.gridThumbnailSide
        let size = CGSize(width: side, height: side)
        if let cached = MediaThumbnailService.shared.cachedThumbnailInMemory(for: item.id, size: size) {
            thumbnailImageView.image = cached
            placeholderView.isHidden = true
            return
        }

        if VisibleThumbnailRequestCoordinator.shared.allowsVisibleRequests {
            enqueueThumbnailRequest(item: item, size: size)
        }
    }

    func enqueueThumbnailRequest(item: VaultItem, size: CGSize) {
        guard currentItemID == item.id else { return }
        cancelPendingRequest()
        let reqID = VisibleThumbnailRequestCoordinator.shared.enqueue(item: item, size: size) { [weak self] requestID, itemID, image in
            guard let self,
                  self.pendingRequestID == requestID,
                  self.currentItemID == itemID,
                  let image else { return }
            self.pendingRequestID = nil
            UIView.transition(with: self.thumbnailImageView, duration: 0.16, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.thumbnailImageView.image = image
                self.placeholderView.isHidden = true
            }
        }
        pendingRequestID = reqID
    }

    func cancelPendingRequest() {
        guard let id = pendingRequestID else { return }
        VisibleThumbnailRequestCoordinator.shared.cancel(id)
        pendingRequestID = nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelPendingRequest()
    }
}

final class WeakDisplayLinkTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func tick() {
        handler()
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
