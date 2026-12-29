# vault-unpacker

**English** · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md)

Cross-platform CLI that decrypts and extracts PrivyGallery `.vault` backups without the app (macOS, Linux, Windows). It derives the key via PBKDF2-HMAC-SHA256, stream-decrypts AES-GCM chunks without writing an intermediate plaintext archive temp file, decompresses LZFSE/raw media chunks, and never modifies input `.vault` files. Format specification: [`docs/vault-format.md`](../../docs/vault-format.md).

## Build

Requires [Go](https://go.dev/dl/) 1.26.4+ and a C compiler for Apple's LZFSE reference implementation via cgo (`xcode-select --install` on macOS, `gcc` on Linux, mingw-w64 with `CGO_ENABLED=1` on Windows):

```bash
cd tools/vault-unpacker
go build -o vault-unpacker .
```

## Usage

```text
vault-unpacker [options] <file-or-directory>...
  -o string   output directory (default "vault-unpacked")
  -p string   backup password (omit for hidden prompt; also supports VAULT_PASSWORD)
  -l          list contents only without extracting
```

Examples:

```bash
vault-unpacker "PrivyGallery Backup.vault"          # extract to ./vault-unpacked
vault-unpacker -o ./restored ~/Backups              # unpack multi-part backup or folder
vault-unpacker -l "PrivyGallery Backup.vault"       # list contents only
```

Extracted files use their original filenames (collisions append ` (2)`, ` (3)`, …). Trashed items go into `_Trash/`, Live Photo companion videos sit beside their still image (`IMG_0001.HEIC` + `IMG_0001.MOV`), and custom album covers go into `_AlbumCovers/`.

## Test

```bash
go test -mod=readonly ./...
```
