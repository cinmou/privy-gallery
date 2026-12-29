# 认证与隐私

[English (UK)](auth-and-privacy.md) · **简体中文**

本专题记录密码、生物识别、锁定生命周期、隐私遮罩与强保护预览的技术约定。产品表现见 [PRODUCT.zh-Hans.md](../PRODUCT.zh-Hans.md)，备份密码见 [备份与恢复](backup-and-restore.zh-Hans.md)。

## 会话与认证生命周期

- `AppSessionViewModel` 协调当前空间、认证请求、自动锁定与交互计时；`AppLockService` 处理密码校验与锁定状态；`VaultCryptoService` 管理密钥与加解密。认证成功与密钥安装到会话为独立步骤。
- 生物识别请求由会话持有 `LAContext`、进行中状态与请求 ID；需要系统认证的 Keychain 读取必须在后台线程执行，异步返回仅在仍匹配当前请求时生效。锁定、进后台或密码解锁立即令旧认证失效，密码错误冷却锁定期同样在服务层与会话层阻断自动和手动生物识别；修改相关逻辑时核对完整链路，不额外叠加自动认证入口。

## 空间密码、密钥与空间删除

- 每个空间拥有独立随机 256-bit DEK（用于媒体与加密 manifest），由带空间标识的 SHA-256 派生包裹密钥经 AES-GCM 包裹后存入 Keychain（`WhenUnlockedThisDeviceOnly`）。密码验证通过尝试解包完成，不保存明文密码；具体编码见 [`VaultCryptoService.swift`](../SecurityFolder/Core/Services/VaultCryptoService.swift)。
- Face ID / Touch ID 使用另一份 `biometryCurrentSet` 保护的 DEK 副本；修改密码仅重包裹 DEK，不重加密媒体。胁迫密码以摘要匹配并触发紧急抹除。本地空间密钥方案与备份 PBKDF2 方案独立维护。
- 进入「隐私与安全」需验证当前空间密码（首次进入延迟弹一次功能总览提示，收到 `.vaultDidLock` 立即关闭），子页「密码管理」与「空间管理」沿用该次验证。动态生物识别路由（分时段按星期/跨午夜前一日匹配，Duo 区分内外屏）生效时系统生物识别弹窗使用中性文案。
- **删除当前空间**（需验证当前空间密码）：
  - 单空间：清除密钥、媒体目录、应用内 `BackupFiles` 与 `BackupRecovery`、小组件相册与共享队列（保留已购会员），非 Catalyst 端关闭相机伪装后回到首次引导。
  - 双空间删第二空间：仅移除其密钥与目录，复位生物识别与小组件归属（保留 `BackupFiles`）。
  - 双空间删主空间：将第二空间包裹 DEK 与磁盘目录直接晋升为主空间（保留 `BackupFiles`），首次解锁以主空间盐值透明重包裹，加载 manifest 时规范化路径前缀，无需重加密媒体。
- **图标、伪装相机与快捷入口隔离**：
  - 会员失效或关闭临时会员时自动关闭相机伪装并将已选会员图标恢复为默认图标（保留免费换色经典图标）。
  - 门面相册展示图经去 EXIF/GPS 处理存于 App Group，不计入 `.vault` 备份，紧急抹除时一并清除；扩展侧字段与描述保持中性，不暴露空间标识或双空间概念。门面相册与空间映射、控制中心目标空间仅存于主应用本地配置。
  - `SecurityFolder/Info.plist` 声明 `privygallery://` URL Scheme（与 `GENERATE_INFOPLIST_FILE = YES` 合并），相机/麦克风权限描述保持中性。点击已有照片的门面相册或控制中心按钮切换空间时，先锁定当前空间再以中性提示触发目标空间认证，绕过相机伪装且不修改默认解锁空间；会员点未选/空相册在 iOS / iPadOS 直接锁定并进入伪装相机（未开全局伪装时左上角提供返回按钮，后台切出同样使用纯黑相机遮罩）。

## 屏幕隐私与强保护边界

- 截屏通知触发锁定由 `screenPrivacyProtectionEnabled` 控制；「翻转朝下时锁定」（仅 iPhone / iPad，默认关闭）仅在前台已解锁时监听 `UIDevice` 姿态并按非 `.faceDown` → `.faceDown` 边沿锁定（不自动重试生物识别），备份导出/恢复期间抑制翻转锁定。
- 「合上屏幕时锁定」（仅 Duo 检测到铰链时显示，默认关闭）由 `AppRootView` 监听 `onHingeChange`，按展开 → 合上边沿锁定（忽略瞬时 `hinge == nil`）；锁屏等待生物识别且开启「区分内外屏」时切换内外屏会取消旧请求并按新屏幕重新发起。
- `hideContentDuringCapture`（默认开启）控制前台录屏/投屏遮罩，关闭不影响后台遮罩与截屏锁定。`ScreenPrivacyCover` 使用当前 scene 的非 key `UIWindow` 覆盖 SwiftUI 与 UIKit 呈现，且在 `.fullScreen` / `.fullScreenCover` 临时移出底层视图时不注销场景监听（仅在 scene 断开或卸载时清理）。
- 锁屏系统认证或 `AppIconCoordinator.applyAlternateIconName(_:)` 系统改图标弹窗引起的短暂场景失活不触发遮罩；实际进入后台时立即清标并加遮罩锁定。`.vaultDidLock` 通知负责关闭原生照片预览。
- 「受保护媒体库」（持久化键 `advancedDataProtectionEnabled`）采用内存解密预览，不落原始文件明文临时文件；强保护媒体保持独立展示与播放路径，不能合并到普通预览。
- 手动解锁的 0.3 秒图标动画等待为已确认产品决定，见 [PRODUCT.zh-Hans.md](../PRODUCT.zh-Hans.md)。

## Duo 引导布局

仅在 `onHingeChange` 报告设备铰链时启用 Duo 适配：密码输入与确认页的继续按钮固定在底部安全区，输入与错误说明可滚动；按水平尺寸类别复用宽屏居中与紧凑布局，不按铰链角度算布局（依据 Apple [Duo 适配说明](https://developer.apple.com/videos/play/tech-talks/111461/) 与 [DeviceHinge](https://developer.apple.com/documentation/swiftui/devicehinge)）。普通 iPhone、iPad 与 Catalyst 保持原有布局。

## 验证重点

运行 [AGENTS.md](../AGENTS.md) 中的 `test_app_lock.py` 并编译受影响平台。涉及认证或生命周期时需检查自动认证、手动密码、取消认证、前后台切换与锁定时关闭预览；真实生物识别、截屏与录屏表现须在真机验证。
