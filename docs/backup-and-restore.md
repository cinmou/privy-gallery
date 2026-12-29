# Import, Backup & Restore

**English (UK)** · [简体中文](backup-and-restore.zh-Hans.md)

Flows and boundaries for import queues, encrypted backup export, and restore. See [vault-format.md](vault-format.md) for the byte-level container layout and [vault-unpacker](../tools/vault-unpacker/README.md) for standalone recovery.

## Media import & share extension

- Photos and Files imports encrypt media via `VaultFileStorageService` first, then persist metadata and album memberships; a Live Photo's still image and companion video are stored separately and linked to the same `VaultItem`.
- System Photos imports use the uniform name `Imported Media N` (continuing from existing English-numbered items in the space, independent of UI language); existing item names and user renames remain untouched, whilst Files imports keep original filenames. Cancelling or failing mid-batch preserves items already encrypted; when "Delete After Import" is on, deletion of originals is requested via Photos permissions once import finishes. Regular imports do not deduplicate by content.
- The share extension stages pending files and queue records in the App Group (potentially plaintext) until the main app unlocks the target space, encrypts them into storage, and clears the queue. `Share/SharedImportSupport.swift` is shared by both targets; check both readers and writers whenever modifying it.

## Creating & sharing backups

- Exporting requires verifying the active space passcode and setting/confirming an independent backup password. `VaultExportService` reads a snapshot and streams media into chunk-encrypted archives; large spaces split into multiple independently restorable `.vault` parts.
- Completed backups are stored by `VaultBackupFileStore` under `Application Support/BackupFiles` without auto-opening a share sheet; users share, save, or delete parts manually from Saved Backups. Mac saves one or more parts via the system file exporter (requiring user-selected file read/write entitlement), whilst iOS / iPadOS uses the system share sheet; dismissing the sheet retains local backup files, and deleting backups never affects the media library. Backups kept only inside the app are lost on uninstall.

## Restoring into the active space

- Restoring requires verifying the active space passcode and entering the backup password. `VaultImportService` verifies and decrypts the archive, re-encrypts each blob under the target space DEK, and appends to current space metadata without replacing existing items.
- Selecting multiple parts together shares a session map to merge cross-part albums and covers; restoring always creates fresh local IDs and storage paths, automatically renames colliding albums, and does not skip duplicates when restoring the same backup again. Live Photo companion videos, covers, and strong-protection flags restore according to format version.

## Format & temporary file boundaries

- Outer container version is fixed at `2`, whilst header `formatVersion` is `2` or `3` (`3` indicates the part carries Live Photo companion video or album cover blobs) — never conflate the two. Backup keys derive from the export password via PBKDF2-HMAC-SHA256; space DEKs are never written into `.vault`.
- Intermediate archives during export/import may hold plaintext in the temporary directory and are cleaned up on completion; `BackupOperationRecoveryService` tracks interrupted operations for next-launch cleanup. Temporary cleanup must never remove saved `.vault` backups under `Application Support/BackupFiles`.

## Verification focus

Run `test_media_metadata.py` on model or record changes; verify both in-app export/restore and `tools/vault-unpacker/` Go tests on format changes (commands in [AGENTS.md](../AGENTS.md)). Cover wrong passwords, cross-part albums, Live Photos, covers, strong-protection flags, and post-share retention; verify large-file memory use and interrupted-operation recovery on physical devices.
