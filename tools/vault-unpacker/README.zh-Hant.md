# vault-unpacker

[English](README.md) · [简体中文](README.zh-Hans.md) · **繁體中文**

跨平台命令列工具，可在不依賴 App 的情況下解密並擷取 PrivyGallery 的 `.vault` 備份（支援 macOS、Linux、Windows）。工具以 PBKDF2-HMAC-SHA256 衍生金鑰，串流驗證並解密 AES-GCM 區塊（不落地明文暫存封存檔），解壓縮 LZFSE/原始資料塊，且不修改輸入備份。格式規範見 [`docs/vault-format.md`](../../docs/vault-format.md)。

## 建置

需要 [Go](https://go.dev/dl/) 1.26.4+ 與 C 編譯器（透過 cgo 呼叫 Apple 的 LZFSE 參考實作：macOS 安裝 `xcode-select --install`，Linux 安裝 `gcc`，Windows 使用 mingw-w64 並設定 `CGO_ENABLED=1`）：

```bash
cd tools/vault-unpacker
go build -o vault-unpacker .
```

## 用法

```text
vault-unpacker [選項] <檔案或目錄>...
  -o string   輸出目錄（預設 "vault-unpacked"）
  -p string   備份密碼（省略則隱藏提示輸入，亦支援 VAULT_PASSWORD 環境變數）
  -l          僅列出內容，不擷取檔案
```

範例：

```bash
vault-unpacker "PrivyGallery Backup.vault"          # 解包至 ./vault-unpacked
vault-unpacker -o ./restored ~/Backups              # 解包多分卷備份或整個目錄
vault-unpacker -l "PrivyGallery Backup.vault"       # 僅檢視內容列表
```

擷取檔案保留原始檔名（同名自動附加 ` (2)`、` (3)`……）。垃圾桶項目輸出至 `_Trash/`，Live Photo 配對影片與靜態圖同名存放（`IMG_0001.HEIC` + `IMG_0001.MOV`），自訂相簿封面輸出至 `_AlbumCovers/`。

## 測試

```bash
go test -mod=readonly ./...
```
