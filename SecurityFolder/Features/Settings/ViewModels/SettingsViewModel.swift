import Foundation

nonisolated enum SettingsOptions {
    static let trashRetentionOptions = [7, 15, 30, 60, 90]
    static let autoLockTimeoutOptions = [30, 60, 120, 180, 300, 0]

    static func autoLockTitle(for seconds: Int) -> String {
        switch seconds {
        case 0:
            return String(localized: "无")
        case 30:
            return String(localized: "30 秒")
        case 60:
            return String(localized: "1 分钟")
        default:
            return String.localizedStringWithFormat(String(localized: "%lld 分钟"), Int64(seconds / 60))
        }
    }
}
