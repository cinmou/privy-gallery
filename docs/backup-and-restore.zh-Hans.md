# 导入、备份与恢复

[English (UK)](backup-and-restore.md) · **简体中文**

本专题记录导入队列、备份导出与恢复的流程及边界。字节级格式见 [vault-format.zh-Hans.md](vault-format.zh-Hans.md)，独立恢复工具见 [vault-unpacker](../tools/vault-unpacker/README.zh-Hans.md)。

## 媒体导入与共享扩展

- 系统照片与文件先经 `VaultFileStorageService` 加密入库，再写入元数据与相册归属；Live Photo 静态图与配对视频分别存储并关联为同一媒体项。
- 系统照片导入统一命名为 `Imported Media N`（编号接续当前空间已有英文名，不随界面语言改变）；已有媒体名与用户改名保持不变，文件导入保留原文件名。批量导入取消或失败时保留已完成加密的媒体；开启「导入后删除」后在导入结束时按系统照片权限请求删除原件。普通导入不做内容去重。
- 共享扩展将待导入文件与队列条目暂存于 App Group（可能为明文），主应用解锁对应空间后再加密入库并清理队列。`Share/SharedImportSupport.swift` 为两端共用协议，变更时须同时检查读写与清理逻辑。

## 生成与分享备份

- 导出前需验证当前空间密码并设置/确认独立备份密码。`VaultExportService` 读取快照与媒体流式构建归档并分块加密；大空间按容量拆分为多个可独立恢复的 `.vault` 分片。
- 成品由 `VaultBackupFileStore` 保存在 `Application Support/BackupFiles`，生成后不自动弹出分享，由用户在「当前备份文件」页手动分享、另存或删除。Mac 通过系统文件选择器一次保存一个或多个分片（需保留 Mac 用户选定文件读写权限），iOS / iPadOS 使用系统分享面板；关闭面板后保留本地备份文件，删除备份不影响媒体库。仅存于应用内的备份会随卸载丢失。

## 恢复到当前空间

- 恢复前验证当前空间密码并输入备份密码。`VaultImportService` 校验并解密归档，使用目标空间 DEK 重新加密媒体并追加到当前空间元数据（不替换现有内容）。
- 一次选择多个分片时共用会话映射以合并跨分片相册与封面；恢复始终创建新的本地对象与存储路径，同名相册自动改名，重复恢复同一备份不自动跳过已有媒体。Live Photo 配对视频、封面与强保护状态按格式版本恢复。

## 格式与临时文件边界

- 外层容器版本固定为 `2`，header 中的 `formatVersion` 为 `2` 或 `3`（`3` 表示分片含 Live Photo 配对视频或相册封面 blob），两者语义不可混淆。备份密钥由导出密码经 PBKDF2-HMAC-SHA256 派生，空间 DEK 不写入 `.vault`。
- 导入导出的中间归档可能含明文，写于临时目录并在完成后清理；`BackupOperationRecoveryService` 记录未完成操作供下次启动清理残留。临时清理严禁删除 `Application Support/BackupFiles` 下已保存的 `.vault` 备份。

## 验证重点

模型或记录变更运行 `test_media_metadata.py`；格式变更同时验证 App 导入导出与 `tools/vault-unpacker/` Go 测试（命令见 [AGENTS.md](../AGENTS.md)）。需覆盖错误密码、跨分片相册、Live Photo、封面、强保护状态与分享后文件保留；大文件内存与中断恢复须实机验证。
