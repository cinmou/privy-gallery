<p align="center">
  <img src="Materials/images/app-icon.png" alt="PrivyGallery" width="120" />
</p>

<h1 align="center">PrivyGallery</h1>

<p align="center">
  <strong>雙空間保險箱</strong> —— 用於私密照片與影片的本機加密空間。
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="README.zh-Hans.md">简体中文</a> ·
  <strong>繁體中文</strong>
</p>

<p align="center">
  <a href="https://privygallery.cinmou.uk">宣傳頁</a> ·
  <a href="tools/vault-unpacker/">.vault 解包器</a> ·
  <a href="docs/vault-format.md">備份格式</a> ·
  <a href="SECURITY.md">安全</a> ·
  <a href="PRIVACY.md">隱私</a>
</p>

<p align="center">
  <a href="https://apps.apple.com/hk/app/id6765981187">
    <img src="https://developer.apple.com/assets/elements/badges/download-on-the-app-store.svg" alt="在 App Store 下載" height="56" />
  </a>
</p>

---

## 概述

PrivyGallery 是面向 iPhone、iPad 與 Mac Catalyst 的本機加密照片與影片保險箱——無需帳號，無後端伺服器，不自動上傳媒體。

- **獨立雙空間**：兩個完全隔離的空間，各自獨立密碼與金鑰，支援分時段 Face ID / Touch ID 路由、防試錯冷卻鎖定、背景隱私遮罩與脅迫密碼緊急清除。
- **匯入、拍攝與偽裝**：支援從系統照片、檔案或分享延伸功能匯入，以及在 iPhone / iPad 應用內直接加密拍攝；可選相機偽裝、多款主題圖示、桌面門面小工具與控制中心快捷入口。
- **媒體庫與強保護**：以相簿、封存與垃圾桶整理照片、Live Photo 與影片，支援本機搜尋、重複項清理，以及強保護媒體的獨立記憶體解密預覽路徑。
- **加密備份與還原**：建立密碼加密的多分卷 `.vault` 備份（先儲存在應用程式內，需另存或分享副本以在解除安裝後保留），亦可透過獨立的 [vault-unpacker](tools/vault-unpacker/README.zh-Hant.md) 脫離 App 還原原檔。

## 截圖

![PrivyGallery — iPhone, iPad and Duo](Materials/AppStore/Creative/Search-en.png)

[商店素材與可編輯來源檔](Materials/AppStore/Creative/README.md)

## 建置與文件

使用 Xcode 26 或更新版本開啟 `SecurityFolder.xcodeproj`。主應用程式、分享延伸功能與小工具部署目標皆為 iOS 18+，主應用程式同時支援 Mac Catalyst；實機建置前設定自己的簽署團隊與 Bundle ID。

- [PRODUCT.md](PRODUCT.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [AGENTS.md](AGENTS.md)
- 專題：[認證與隱私](docs/auth-and-privacy.md)、[媒體庫與播放器](docs/media-library-and-viewer.md)、[備份與還原](docs/backup-and-restore.md)、[`.vault` 格式](docs/vault-format.md)。

基於 CryptoKit、Keychain 與 LocalAuthentication（尚未經過正式第三方安全性稽核），安全邊界與資料處理見 [SECURITY.md](SECURITY.md) 與 [PRIVACY.md](PRIVACY.md)。

## 本地化

英語、英國英語、簡體中文、繁體中文（台灣 / 香港）、德語、西班牙語、法語、義大利語、日語、韓語與俄語。

## 授權

[Apache License 2.0](LICENSE)。
