# PrivyGallery 项目指南

PrivyGallery 是本地加密媒体保险箱，支持 iPhone、iPad 与 Mac Catalyst（SwiftUI、UIKit、AVFoundation、CryptoKit、Keychain、LocalAuthentication），另含独立 Go 备份解包工具。

## 文档与目录入口

- [PRODUCT.zh-Hans.md](PRODUCT.zh-Hans.md) / [PRODUCT.md](PRODUCT.md)：产品行为、交互约定与已确认的设计决定。
- [ARCHITECTURE.zh-Hans.md](ARCHITECTURE.zh-Hans.md) / [ARCHITECTURE.md](ARCHITECTURE.md)：模块边界、数据结构与专题文档索引。
- 专题文档（均提供英式英语 `.md` 与简体中文 `.zh-Hans.md`）：[认证与隐私](docs/auth-and-privacy.zh-Hans.md)、[媒体库与播放器](docs/media-library-and-viewer.zh-Hans.md)、[导入、备份与恢复](docs/backup-and-restore.zh-Hans.md)、[`.vault` 格式规范](docs/vault-format.zh-Hans.md)。
- `SecurityFolder/`：主应用（`App/`、`Core/`、`Features/`、`Shared/`）。
- `Share/`：共享扩展；`Share/SharedImportSupport.swift` 同时被主应用编译。
- `Widgets/`：桌面相册小组件与控制中心按钮；`Widgets/QuickEntryShared.swift` 同时被主应用编译。
- `tools/tests/`：通过 Python 调用 Swift 编译器的回归脚本。
- `tools/vault-unpacker/`：独立 Go 备份恢复工具。

`docs/archive/` 仅在排查历史来源或兼容问题时阅读。

## 项目硬约束

- `SecurityFolder`、`Share`、`Widgets` 部署目标为 iOS 18，主应用启用 Mac Catalyst；界面按可用空间与 Apple 平台规范适配。
- 主应用启用 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`，`Share` 与 `Widgets` 未启用：耗时加解密与文件 I/O 须使用 `nonisolated` 离开主线程，跨并发边界传递值快照而非可变引用模型；跨目标共享源码须显式标注 `nonisolated`。
- 保持双空间的数据与密钥隔离，以及普通媒体与强保护媒体的展示、搜索和操作边界；修改数据模型或持久化时须检查旧 manifest 与 `.vault` 备份兼容性。
- 元数据由 `EncryptedMetadataStore` 以每空间独立加密 manifest 持久化；应用内保留的 `default.store` 清理代码仅为旧 SwiftData 遗留，不要另建存储体系。
- 修改共享导入协议（`Share/SharedImportSupport.swift`）或快捷入口协议（`Widgets/QuickEntryShared.swift`）时同时检查扩展与主应用的读写双方。
- 用户可见文案使用对应目标的 `.xcstrings` 并维护已有本地化。
- 修改架构、公共接口或用户行为时，同步更新对应中英文文档。

## 构建与验证

从仓库根目录执行 App 编译检查（关闭签名仅用于编译验证）：

```sh
xcodebuild -project SecurityFolder.xcodeproj -scheme SecurityFolder -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/PrivyGallery-iOS CODE_SIGNING_ALLOWED=NO build
xcodebuild -project SecurityFolder.xcodeproj -scheme SecurityFolder -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath /private/tmp/PrivyGallery-Catalyst CODE_SIGNING_ALLOWED=NO build
```

安装到模拟器并测试 Keychain 时保留临时签名，避免返回 `errSecMissingEntitlement`：

```sh
xcodebuild -project SecurityFolder.xcodeproj -scheme SecurityFolder -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/PrivyGallery-Simulator CODE_SIGN_IDENTITY=- build
```

按改动范围选择回归脚本：

- 解锁、空间删除、小组件渲染与会员缓存：`python3 tools/tests/test_app_lock.py`
- 元数据、相册关系与备份记录：`python3 tools/tests/test_media_metadata.py`
- 搜索：`python3 tools/tests/test_media_search.py`
- 播放器布局：`python3 tools/tests/test_player_layout.py`

Go 解包器要求 Go 1.26.4+ 与 C 编译器，在 `tools/vault-unpacker/` 下运行：

```sh
go build -mod=readonly -o /private/tmp/privygallery-vault-unpacker .
go test -mod=readonly ./...
```

App 改动影响双端时同时编译 iOS 与 Mac Catalyst；纯文档修改不要求构建 App。脚本与编译不能替代真机生物识别、系统权限、隐私遮罩及多尺寸/大字体 UI 验证。
