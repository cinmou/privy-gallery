# vault-unpacker

[English](README.md) · **简体中文** · [繁體中文](README.zh-Hant.md)

跨平台命令行工具，可在不依赖 App 的情况下解密并提取 PrivyGallery 的 `.vault` 备份（支持 macOS、Linux、Windows）。工具使用 PBKDF2-HMAC-SHA256 派生密钥，流式校验并解密 AES-GCM 分块（不落地明文中间归档文件），解压 LZFSE/原始数据块，且不修改输入备份。格式规范见 [`docs/vault-format.md`](../../docs/vault-format.md)。

## 构建

需要 [Go](https://go.dev/dl/) 1.26.4+ 及 C 编译器（通过 cgo 调用 Apple 的 LZFSE 参考实现：macOS 安装 `xcode-select --install`，Linux 安装 `gcc`，Windows 使用 mingw-w64 并设置 `CGO_ENABLED=1`）：

```bash
cd tools/vault-unpacker
go build -o vault-unpacker .
```

## 用法

```text
vault-unpacker [选项] <文件或目录>...
  -o string   输出目录（默认 "vault-unpacked"）
  -p string   备份密码（省略则隐藏提示输入，也支持 VAULT_PASSWORD 环境变量）
  -l          仅列出内容，不提取文件
```

示例：

```bash
vault-unpacker "PrivyGallery Backup.vault"          # 解包到 ./vault-unpacked
vault-unpacker -o ./restored ~/Backups              # 解包多分片备份或整个目录
vault-unpacker -l "PrivyGallery Backup.vault"       # 仅查看内容列表
```

提取文件保留原始文件名（重名自动追加 ` (2)`、` (3)`……）。回收站项目输出到 `_Trash/`，Live Photo 配对视频与静态图同名存放（`IMG_0001.HEIC` + `IMG_0001.MOV`），自定义相册封面输出到 `_AlbumCovers/`。

## 测试

```bash
go test -mod=readonly ./...
```
