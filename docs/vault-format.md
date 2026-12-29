# PrivyGallery `.vault` Backup Format

**English (UK)** · [简体中文](vault-format.zh-Hans.md)

Specification of the `.vault` format read and written by `VaultExportService` / `VaultImportService`, intended for cross-platform inspection and recovery tools. Reference implementation: [`tools/vault-unpacker/vault.go`](../tools/vault-unpacker/vault.go).

## 1. Overview

A `.vault` file has two layers:

1. **Outer container (`SVEX`)**: cleartext JSON header + chunked AES-GCM encrypted body.
2. **Inner archive (`SVAR`)**: obtained by decrypting the outer body; holds the JSON manifest and media blobs.

Conventions:

- All integers are **big-endian**.
- JSON is UTF-8; timestamps are ISO 8601.
- Large backups split into multiple `.vault` parts, each a complete, independently restorable file.

## 2. Outer container `SVEX`

| Field | Length | Description |
| --- | --- | --- |
| magic | 4 | ASCII `SVEX` |
| containerVersion | 1 | Fixed `2` |
| headerLength | 4 | `UInt32`, byte length of header JSON |
| header | headerLength | Cleartext JSON (see below) |
| chunk records | to EOF | See §2.2 |

### 2.1 Header JSON

```json
{
  "appName": "PrivyGallery",
  "archiveByteCount": 123456789,
  "archiveEncoding": "chunked-lzfse-v1",
  "chunkSize": 8388608,
  "cipher": "aes-gcm-chunked-archive",
  "exportedAt": "2026-09-14T10:00:00Z",
  "formatVersion": 3,
  "kdf": {
    "algorithm": "pbkdf2-sha256",
    "rounds": 600000,
    "saltBase64": "..."
  },
  "partIndex": 0,
  "totalParts": 2
}
```

- `formatVersion`: `2` or `3`; see §5.
- `kdf`: derives a 32-byte AES key via `PBKDF2-HMAC-SHA256(password, salt, rounds)` with a 32-byte random salt.
- `chunkSize`: maximum plaintext length per outer chunk (currently 8 MiB).
- `archiveByteCount`: total plaintext byte length of the inner archive.

### 2.2 Chunk record

Sequential from `chunkIndex = 0` to EOF:

| Field | Length | Description |
| --- | --- | --- |
| chunkIndex | 4 | `UInt32`, must equal previous + 1 |
| plaintextLength | 8 | `UInt64` |
| ciphertextLength | 8 | `UInt64` |
| nonceLength | 4 | `UInt32`, currently 12 |
| nonce | nonceLength | |
| tagLength | 4 | `UInt32`, currently 16 |
| tag | tagLength | |
| ciphertext | ciphertextLength | |

Each chunk is sealed independently with AES-GCM using UTF-8 associated authenticated data (AAD):

```text
SVEX-v2|{partIndex}|{totalParts}|{chunkIndex}|{archiveByteCount}
```

The AAD prefix remains `SVEX-v2` even when `formatVersion` is `3`. Concatenating all decrypted chunks in order must total `archiveByteCount` bytes to yield the inner archive.

## 3. Inner archive `SVAR`

| Field | Length | Description |
| --- | --- | --- |
| magic | 4 | ASCII `SVAR` |
| archiveVersion | 1 | Fixed `1` |
| manifestLength | 8 | `UInt64` |
| manifest | manifestLength | JSON with alphabetically sorted keys (see §4) |
| blobCount | 4 | `UInt32` |
| blobs | — | `blobCount` entries (see §3.1) |

### 3.1 Blob

| Field | Length | Description |
| --- | --- | --- |
| pathLength | 4 | `UInt32` |
| path | pathLength | UTF-8, matches `blobEntries[].relativePath` |
| sourceDomain | 1 | Blob category (see §3.2) |
| byteCount | 8 | `UInt64`, total plaintext length of this file |
| data chunks | — | Repeated until accumulated plaintext equals `byteCount` |

Each data chunk:

| Field | Length | Description |
| --- | --- | --- |
| codec | 1 | `0` = raw, `1` = LZFSE compressed |
| plaintextLength | 4 | `UInt32` |
| payloadLength | 4 | `UInt32` |
| payload | payloadLength | Equals `plaintextLength` when `codec == 0` |

Blob payloads are **original plaintext files** (decrypted from internal app storage during export), with each chunk's plaintext capped at 1 MiB.

### 3.2 `sourceDomain`

| Value | Meaning | Matching manifest path |
| --- | --- | --- |
| 1 | Primary media (photo / video / Live Photo still) | `items[].relativePath` |
| 2 | Live Photo companion video | `items[].livePhotoCompanionRelativePath` |
| 3 | Custom album cover image | `albums[].coverImageRelativePath` |

Within a part, each companion video immediately follows its still image, and cover images sit at the end of the part.

## 4. Manifest JSON

```json
{
  "exportedAt": "ISO8601",
  "spaceRawValue": "spaceA",
  "partIndex": 0,
  "totalParts": 2,
  "albums": [],
  "items": [],
  "blobEntries": []
}
```

### 4.1 `albums[]`

| Field | Type | Description |
| --- | --- | --- |
| id | String (UUID) | Album ID at export time, consistent across parts |
| name | String | |
| kindRawValue | String | `allPhotos` / `allVideos` / `custom` / `secureLibrary` / `secureCustom` / `trash` / `archive` |
| coverItemIDRawValue | String? | Cover item ID; present only if that item is in this part |
| coverImageRelativePath | String? | Custom cover path; present only if the matching domain 3 blob is included |
| coverSymbolName | String? | SF Symbol cover |
| sortOptionRawValue | String | |
| customOrderedItemIDs | [String] | Contains only items present in this part |
| showsCover | Bool | |
| libraryOrderIndex | Int | |
| colorRawValue | String? | Album colour as `#RRGGBB` |

### 4.2 `items[]`

| Field | Type | Description |
| --- | --- | --- |
| id | String (UUID) | |
| name | String | In-app display name |
| createdAt / importedAt / updatedAt | Date | |
| lastExportedAt / originalCapturedAt | Date? | |
| trashedAt | Date? | Timestamp when moved to trash |
| videoDuration | Double? | Video duration in seconds |
| mediaKindRawValue | String | `photo` / `video` / `livePhoto` |
| isInTrash / isArchived / isStrongProtected | Bool | |
| relativePath | String | Matches domain 1 blob |
| livePhotoCompanionRelativePath | String? | Matches domain 2 blob |
| originalFilename | String | |
| contentTypeIdentifier | String | UTI |
| locationLatitude / locationLongitude | Double? | |
| albumIDs | [String] | |

Paths such as `relativePath` exist solely to match blobs within the archive; restoring allocates fresh local paths.

### 4.3 `blobEntries[]`

```json
{ "relativePath": "VaultStorage/Space_A/Active/xxx.heic", "sourceDomain": 1, "byteCount": 1234567 }
```

`byteCount` is the plaintext size.

## 5. Versioning & compatibility

- **`formatVersion = 2`**: contains domain 1 blobs only; restorable by all app versions supporting v2.
- **`formatVersion = 3`**: part contains domain 2 or domain 3 blobs; byte layout is otherwise identical to v2. Older app versions that do not recognise v3 report an unsupported format instead of file corruption.
- Evaluated per part during export: parts without Live Photo companion videos or custom covers are still written as v2.
- Newly added JSON fields are optional; readers should ignore unknown keys.

## 6. Splitting rules

- Each part holds at most 700 items and splits once plaintext exceeds ~2 GiB.
- Album records appear in every part referencing them; empty custom albums go in part 0.
- Each cover image is written once, in the first part referencing its album.
- System albums (`allPhotos`, etc.) are serialised in the manifest but not recreated as custom albums on restore.

## 7. App restore behaviour

- Recreates only `custom` / `secureCustom` albums, renaming automatically on name collision.
- Restoring multiple parts in one session merges albums by `id`: cross-part albums are created once and populated across subsequent parts.
- All blobs are re-encrypted under the target space DEK: media and companion videos write to `Active` / `Trash`, covers to `AlbumCovers`.
- When `trashedAt` is absent, trashed items fall back to `updatedAt`.
- Strong protection state restores from `isStrongProtected`.

## 8. Minimal parsing flow

1. Verify `SVEX` and container version `2`, read header JSON, and check `formatVersion` is `2` or `3`.
2. Derive the AES key via PBKDF2-HMAC-SHA256.
3. Decrypt each chunk record in order (verifying AAD) to reconstruct or stream the inner archive.
4. Verify `SVAR` and version `1`, then read the manifest.
5. Read each blob in order, decompressing chunks by `codec`, and map output filenames via `sourceDomain` and the manifest; drain the outer stream to EOF so any trailing corrupted chunks are rejected.

See [Authentication & Privacy](auth-and-privacy.md) for local space passcodes and key management.
