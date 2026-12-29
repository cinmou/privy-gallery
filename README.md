<p align="center">
  <img src="Materials/images/app-icon.png" alt="PrivyGallery" width="120" />
</p>

<h1 align="center">PrivyGallery</h1>

<p align="center">
  <strong>Dual Space Vault</strong> — a local-first, encrypted home for the photos and videos you'd rather keep private.
</p>

<p align="center">
  <strong>English</strong> ·
  <a href="README.zh-Hans.md">简体中文</a> ·
  <a href="README.zh-Hant.md">繁體中文</a>

  [![Website](https://img.shields.io/badge/Website-007AFF?style=for-the-badge)]([https://micago.cinmou.uk](https://privygallery.cinmou.uk))
  [![Privacy](https://img.shields.io/badge/Getting_started-0A1317?style=for-the-badge)](PRIVACY.md)
  [![Security](https://img.shields.io/badge/Security_model-31A24C?style=for-the-badge)](SECURITY.md)
  [![Backup Format](https://img.shields.io/badge/Remote_access-5D6C7B?style=for-the-badge)](docs/vault-format.md)
  [![Unpacker](https://img.shields.io/badge/Releases-B89B5E?style=for-the-badge)](tools/vault-unpacker/)

</p>

<p align="center">
  <a href="https://apps.apple.com/us/app/id6765981187">
    <img src="https://developer.apple.com/assets/elements/badges/download-on-the-app-store.svg" alt="Download on the App Store" height="56" />
  </a>
</p>

---

## Overview

PrivyGallery is a local-first encrypted photo and video vault for iPhone, iPad, and Mac Catalyst — no accounts, no backend server, and no automatic cloud upload.

- **Dual spaces**: two isolated spaces with independent passcodes and keys, scheduled Face ID / Touch ID routing, lockout throttling, background privacy cover, and a coercion passcode for emergency erasure.
- **Import, capture & disguise**: import from Photos, Files, or the share extension; capture photos and videos directly into encrypted storage on iPhone / iPad; optional camera disguise, custom icons, facade widgets, and Control Center quick entry.
- **Library & protection**: organize photos, Live Photos, and videos across albums, archive, and trash, with local search, duplicate cleanup, and a separate in-memory preview path for strongly protected media.
- **Encrypted backups**: export password-encrypted multi-part `.vault` backups stored inside the app first (save or share a copy externally to keep it after uninstalling), recoverable anytime with the standalone [vault-unpacker](tools/vault-unpacker/).

## Screenshots

![PrivyGallery — iPhone, iPad and Duo](Materials/AppStore/Creative/Search-en.png)

[App Store artwork and editable sources](Materials/AppStore/Creative/README.md)

## Build and documentation

Open `SecurityFolder.xcodeproj` in Xcode 26 or newer. The app, share extension, and widgets target iOS 18+, with Mac Catalyst enabled on the main app. Set your own signing team and bundle identifiers for device builds.

- [PRODUCT.md](PRODUCT.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [AGENTS.md](AGENTS.md)
- Topic references: [authentication and privacy](docs/auth-and-privacy.md), [media library and viewer](docs/media-library-and-viewer.md), [backup and restore](docs/backup-and-restore.md), and [`.vault` format](docs/vault-format.md).

Built on CryptoKit, Keychain, and LocalAuthentication (no formal third-party security audit). See [SECURITY.md](SECURITY.md) and [PRIVACY.md](PRIVACY.md) for security scope and data handling.

## Localization

English, British English, Simplified Chinese, Traditional Chinese (Taiwan / Hong Kong), German, Spanish, French, Italian, Japanese, Korean, and Russian.

## License

[Apache License 2.0](LICENSE).
