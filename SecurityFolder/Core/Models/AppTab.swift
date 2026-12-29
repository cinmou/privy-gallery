import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case media
    case lock
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .media: String(localized: "媒体库")
        case .lock: String(localized: "锁定")
        case .settings: String(localized: "设置")
        }
    }

    var systemImage: String {
        switch self {
        case .media: "photo.on.rectangle.angled.fill"
        case .lock: "lock.circle.fill"
        case .settings: "gearshape.fill"
        }
    }
}
