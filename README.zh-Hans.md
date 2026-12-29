<p align="center">
  <img src="Materials/images/app-icon.png" alt="PrivyGallery" width="120" />
</p>

<div align="center">

# Privy Gallery

[English](README.md) · **简体中文**

*用于私密照片与视频的本地加密空间。*

[![官网](https://img.shields.io/badge/%E5%AE%98%E7%BD%91-007AFF?style=for-the-badge)](https://privygallery.cinmou.uk)
[![隐私](https://img.shields.io/badge/%E9%9A%90%E7%A7%81-0A1317?style=for-the-badge)](PRIVACY.md#简体中文)
[![安全](https://img.shields.io/badge/%E5%AE%89%E5%85%A8-31A24C?style=for-the-badge)](SECURITY.md#简体中文)
[![备份格式](https://img.shields.io/badge/%E5%A4%87%E4%BB%BD%E6%A0%BC%E5%BC%8F-5D6C7B?style=for-the-badge)](docs/vault-format.zh-Hans.md)
[![解包器](https://img.shields.io/badge/%E8%A7%A3%E5%8C%85%E5%99%A8-B89B5E?style=for-the-badge)](tools/vault-unpacker/README.zh-Hans.md)

</div>

<p align="center">
  <a href="https://apps.apple.com/cn/app/id6765981187">
    <img src="https://developer.apple.com/assets/elements/badges/download-on-the-app-store.svg" alt="在 App Store 下载" height="56" />
  </a>
</p>

---

## 概述

PrivyGallery 是面向 iPhone、iPad 与 Mac Catalyst 的本地加密照片与视频保险箱——无需账户，无后端服务器，不自动上传媒体。

- **独立双空间**：两个完全隔离的空间，各自独立密码与密钥，支持分时段 Face ID / Touch ID 路由、防试错冷却锁定、后台隐私遮罩与胁迫密码紧急抹除。
- **导入、拍摄与伪装**：支持从系统照片、文件或共享扩展导入，以及在 iPhone / iPad 应用内直接加密拍摄；可选相机伪装、多款主题图标、桌面门面小组件与控制中心快捷入口。
- **媒体库与强保护**：用相册、归档与回收站整理照片、Live Photo 与视频，支持本地搜索、重复项清理，以及强保护媒体的独立内存解密预览路径。
- **加密备份与恢复**：生成密码加密的多分片 `.vault` 备份（先保存在应用内，需另存或分享副本以在卸载后保留），也可通过独立的 [vault-unpacker](tools/vault-unpacker/README.zh-Hans.md) 脱离 App 恢复原文件。

## 截图

![PrivyGallery — iPhone, iPad and Duo](Materials/AppStore/Creative/Search-zh-Hans.png)

[商店素材与可编辑源文件](Materials/AppStore/Creative/README.md)

## 构建与文档

使用 Xcode 26 或更新版本打开 `SecurityFolder.xcodeproj`。主应用、共享扩展与小组件部署目标均为 iOS 18+，主应用同时支持 Mac Catalyst；真机构建前配置自己的签名团队与 Bundle ID。

- [PRODUCT.zh-Hans.md](PRODUCT.zh-Hans.md) · [ARCHITECTURE.zh-Hans.md](ARCHITECTURE.zh-Hans.md) · [AGENTS.md](AGENTS.md)
- 专题：[认证与隐私](docs/auth-and-privacy.zh-Hans.md)、[媒体库与播放器](docs/media-library-and-viewer.zh-Hans.md)、[备份与恢复](docs/backup-and-restore.zh-Hans.md)、[`.vault` 格式](docs/vault-format.zh-Hans.md)。

基于 CryptoKit、Keychain 与 LocalAuthentication（尚未经过正式第三方安全审计），安全边界与数据处理见 [SECURITY.md](SECURITY.md#简体中文) 与 [PRIVACY.md](PRIVACY.md#简体中文)。

## 本地化

英语、英国英语、简体中文、繁体中文（台湾 / 香港）、德语、西班牙语、法语、意大利语、日语、韩语与俄语。

## 许可协议

代码采用 [Apache License 2.0](LICENSE) 协议许可。
