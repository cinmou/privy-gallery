# PrivyGallery 架构

[English (UK)](ARCHITECTURE.md) · **简体中文**

产品行为见 [PRODUCT.zh-Hans.md](PRODUCT.zh-Hans.md)，构建与回归命令见 [AGENTS.md](AGENTS.md)。

## 技术栈与目标

- 工程为 `SecurityFolder.xcodeproj`，主应用目标与 scheme 为 `SecurityFolder`（产品名 PrivyGallery），内嵌 `Share`（共享扩展）与 `Widgets`（桌面小组件与控制中心按钮）两个扩展目标。
- 三个目标部署目标均为 iOS 18.0，主应用启用 Mac Catalyst；Swift 语言模式 5.0，使用 Xcode 26 或更新 SDK 构建。
- 主应用启用 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`，扩展目标未启用；后台任务与跨目标共享代码须显式标注 `nonisolated` 并传递值快照。
- SwiftUI 组织页面，UIKit 负责媒体网格、缩放、转场与播放器，AVFoundation 处理视频，CryptoKit / Keychain / LocalAuthentication 负责加密与认证，Photos / PhotosUI 处理系统图库，StoreKit 处理买断会员。
- `tools/vault-unpacker/` 为独立 Go 模块（Go 1.26.4+），经 cgo 使用 LZFSE 解压。

## 模块职责

| 目录 | 职责 |
| --- | --- |
| `SecurityFolder/App/` | 会话、当前空间、认证生命周期与窗口级隐私遮罩 |
| `SecurityFolder/Core/Models/` | 空间、相册、媒体、排序、生物识别路由与快捷入口配置模型 |
| `SecurityFolder/Core/Services/` | 加密、文件与元数据持久化、缩略图、查重、导入导出与备份恢复 |
| `SecurityFolder/Features/` | Authentication、Camera、Library、MediaViewer、Settings 的界面与业务协调 |
| `SecurityFolder/Shared/` | 跨功能视图组件、自适应布局与通知名 |
| `Share/` | App Group 共享导入队列及共享扩展界面 |
| `Widgets/` | 桌面门面相册小组件、控制中心按钮及与主应用共用的中性快捷协议 |
| `tools/tests/` | 直接编译 Swift 源码或提取声明运行的轻量回归脚本 |
| `tools/vault-unpacker/` | 不依赖 App 的 `.vault` 备份解密与原文件提取工具 |

工程使用文件系统同步目录，`Share/SharedImportSupport.swift` 与 `Widgets/QuickEntryShared.swift` 同时被主应用编译；新增共享文件时须核对 `project.pbxproj` 的目标归属与排除规则。

## 数据与持久化

`VaultItem` 与 `VaultAlbum` 为以 UUID 标识的可变引用模型；媒体与相册为多对多关系，相册颜色归属相册，Live Photo 静态图与配对视频归属同一媒体项。

`EncryptedMetadataStore` 将每空间的相册、媒体与归属关系保存为独立加密 JSON manifest，加载时重建对象关系；当前不使用 SwiftData，应用内 `default.store` 清理代码仅用于清除旧版遗留文件。媒体文件由 `VaultFileStorageService` 与 `VaultCryptoService` 管理，偏好设置使用 `UserDefaults`。

## 关键边界与专题入口

| 涉及范围 | 专题与入口 |
| --- | --- |
| 密码、生物识别、锁定、屏幕隐私 | [认证与隐私](docs/auth-and-privacy.zh-Hans.md)；`AppSessionViewModel`、`AppLockService`、`VaultCryptoService` |
| 相册、搜索、照片转场、视频、相机 | [媒体库与播放器](docs/media-library-and-viewer.zh-Hans.md)；`MediaLibraryViewModel`、`AlbumDetailView`、`MediaViewerController` |
| 系统导入、共享扩展、备份与恢复 | [导入、备份与恢复](docs/backup-and-restore.zh-Hans.md)；`SharedImportSupport`、`VaultExportService`、`VaultImportService` |
| 备份字节格式与跨平台解包 | [`.vault` 格式规范](docs/vault-format.zh-Hans.md)；`VaultExportService`、`VaultImportService`、`tools/vault-unpacker/vault.go` |
| 云同步（规划，未实现） | [iCloud 同步审计](docs/icloud-sync-audit.md) |

- 双空间各自隔离媒体、元数据与密钥；普通媒体与强保护媒体使用独立的展示、搜索与操作路径。
- 搜索仅在当前空间已解密的内存元数据中执行，不建立持久化索引。
- 共享导入队列在 App Group 中暂存（可为明文），主应用解锁对应空间后再加密入库；门面小组件照片作为去 EXIF/GPS 的独立展示副本存于 App Group，不计入 `.vault` 备份。
- `.vault` 备份使用独立导出密码派生密钥，不写入空间 DEK。

## 验证边界

仓库没有 XCTest 目标或统一 lint 配置。4 个 Python 脚本覆盖认证、元数据、搜索与播放器几何，Go 测试覆盖解包器；它们无法替代真机生物识别、系统权限、隐私遮罩及多尺寸界面检查。历史评审保存在 `docs/archive/`。
