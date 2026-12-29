# PrivyGallery Architecture

**English (UK)** · [简体中文](ARCHITECTURE.zh-Hans.md)

See [PRODUCT.md](PRODUCT.md) for product behaviour and [AGENTS.md](AGENTS.md) for build and regression commands.

## Tech stack & targets

- Xcode project `SecurityFolder.xcodeproj` with main target/scheme `SecurityFolder` (product name PrivyGallery) and two embedded extensions: `Share` (share extension) and `Widgets` (Home Screen widgets and Control Centre control).
- All three targets deploy to iOS 18.0+, with Mac Catalyst enabled on the main app; Swift 5 language mode, built with Xcode 26 or newer.
- The main app enables `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, whereas `Share` and `Widgets` do not; background work and cross-target shared code must explicitly use `nonisolated` and pass value snapshots across concurrency boundaries.
- SwiftUI handles screen structure; UIKit handles the media grid, zoom, transitions, and viewer; AVFoundation handles video; CryptoKit / Keychain / LocalAuthentication handle encryption and authentication; Photos / PhotosUI handle the system library; StoreKit handles the one-time Pro purchase.
- `tools/vault-unpacker/` is a standalone Go module (Go 1.26.4+) using Apple's LZFSE reference implementation via cgo.

## Module responsibilities

| Directory | Responsibility |
| --- | --- |
| `SecurityFolder/App/` | Session state, active space, authentication lifecycle, and window-level privacy cover |
| `SecurityFolder/Core/Models/` | Models for spaces, albums, media, sorting, biometric routing, and quick entry |
| `SecurityFolder/Core/Services/` | Encryption, file/metadata persistence, thumbnails, duplicate scanning, import/export, and backup/restore |
| `SecurityFolder/Features/` | UI and feature coordination for Authentication, Camera, Library, MediaViewer, and Settings |
| `SecurityFolder/Shared/` | Shared UI components, adaptive layout helpers, and notification names |
| `Share/` | App Group shared import queue and share extension UI |
| `Widgets/` | Home Screen facade album widget, Control Centre control, and neutral quick-entry protocol shared with the main app |
| `tools/tests/` | Lightweight Python-driven Swift regression scripts compiling source files directly |
| `tools/vault-unpacker/` | Standalone CLI to decrypt and extract `.vault` backups without the app |

The project uses file-system synchronised groups; `Share/SharedImportSupport.swift` and `Widgets/QuickEntryShared.swift` are compiled into both their extension and the main app. Verify target membership and exclusion rules in `project.pbxproj` whenever adding shared files.

## Data & persistence

`VaultItem` and `VaultAlbum` are UUID-identified reference models with many-to-many album membership. Album colours belong to albums; a Live Photo's still image and companion video belong to the same `VaultItem`.

`EncryptedMetadataStore` persists each space's albums, items, and memberships as an independently encrypted JSON manifest, rebuilding object graphs on load. SwiftData is not used; the retained `default.store` cleanup code only removes legacy files from earlier versions. Encrypted media files are managed by `VaultFileStorageService` and `VaultCryptoService`; preferences live in `UserDefaults`.

## Key boundaries & topic docs

| Area | Topic reference & entry points |
| --- | --- |
| Passcodes, biometrics, locking, screen privacy | [Authentication & Privacy](docs/auth-and-privacy.md); `AppSessionViewModel`, `AppLockService`, `VaultCryptoService` |
| Albums, search, photo transitions, viewer, camera | [Media Library & Viewer](docs/media-library-and-viewer.md); `MediaLibraryViewModel`, `AlbumDetailView`, `MediaViewerController` |
| System import, share extension, backup & restore | [Import, Backup & Restore](docs/backup-and-restore.md); `SharedImportSupport`, `VaultExportService`, `VaultImportService` |
| Backup byte layout & cross-platform unpacking | [`.vault` Format Specification](docs/vault-format.md); `VaultExportService`, `VaultImportService`, `tools/vault-unpacker/vault.go` |
| Cloud sync (planning only, unimplemented) | [iCloud Sync Audit (zh-Hans)](docs/icloud-sync-audit.md) |

- Dual spaces isolate media, metadata, and keys; regular media and strongly protected media keep separate display, search, and action paths.
- Search runs solely over the active space's decrypted in-memory metadata with no persistent index.
- The share extension stages pending items in the App Group (potentially plaintext) until the main app unlocks the target space and encrypts them; facade widget photos are stored in the App Group as EXIF/GPS-stripped display copies and excluded from `.vault` backups.
- `.vault` backups derive their key from a separate export password and never store a space DEK.

## Verification boundaries

There is no XCTest target or repository-wide linter. Four Python scripts cover authentication, metadata, search, and player geometry, and Go tests cover the unpacker; they do not substitute for on-device testing of biometrics, system permission prompts, privacy covers, and multi-size / Dynamic Type UI. Historical reviews live in `docs/archive/`.
