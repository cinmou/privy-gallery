import Foundation

enum VaultSpaceKind: String, Codable, CaseIterable, Identifiable {
    case spaceA
    case spaceB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spaceA: String(localized: "空间 A")
        case .spaceB: String(localized: "空间 B")
        }
    }
}
