import CryptoKit
import Foundation

nonisolated enum DuplicateMediaScan {
    struct Candidate: Sendable {
        let id: UUID
        let path: String
        let companionPath: String?
        let isLivePhoto: Bool
        let isPhoto: Bool
    }

    struct Group: Sendable {
        let ids: [UUID]
        let isApproximate: Bool
    }

    struct Result: Sendable {
        let groups: [Group]
        let exactGroups: [[UUID]]
        let skippedCount: Int
    }

    private struct Fingerprint: Hashable {
        let primary: SHA256.Digest
        let companion: SHA256.Digest?
    }

    private struct SizeBucketKey: Hashable {
        let isLivePhoto: Bool
        let primaryBytes: Int64
        let companionBytes: Int64?
    }

    private static let maxNearPhotoBytes = 64 * 1024 * 1024

    static func scan(_ candidates: [Candidate], space: VaultSpaceKind, includeNearPhotos: Bool) throws -> Result {
        var matches: [Fingerprint: [UUID]] = [:]
        var order: [Fingerprint] = []
        var nearPhotoCandidates: [(fingerprint: Fingerprint, photo: NearDuplicatePhoto)] = []
        var skippedCount = 0

        #if DEBUG
        print("[DuplicateScan] started count=\(candidates.count) nearPhotos=\(includeNearPhotos)")
        #endif

        // For exact-only scans, files with a unique encrypted size cannot share identical plaintext.
        // Note: SVLT adds fixed 9-byte header + 32 bytes per chunk, so identical plaintext always
        // produces identical encrypted byteCount on disk.
        let candidatesToHash: [Candidate]
        if includeNearPhotos {
            candidatesToHash = candidates
        } else {
            let storage = VaultFileStorageService.shared
            var countBySize: [SizeBucketKey: Int] = [:]
            var keyed: [(Candidate, SizeBucketKey?)] = []
            keyed.reserveCapacity(candidates.count)
            for candidate in candidates {
                let primaryBytes = storage.byteCount(for: candidate.path)
                guard primaryBytes > 0 else {
                    keyed.append((candidate, nil))
                    continue
                }
                let companionBytes: Int64?
                if candidate.isLivePhoto {
                    guard let companionPath = candidate.companionPath else {
                        skippedCount += 1
                        continue
                    }
                    companionBytes = storage.byteCount(for: companionPath)
                } else {
                    companionBytes = nil
                }
                let key = SizeBucketKey(
                    isLivePhoto: candidate.isLivePhoto,
                    primaryBytes: primaryBytes,
                    companionBytes: companionBytes
                )
                countBySize[key, default: 0] += 1
                keyed.append((candidate, key))
            }
            candidatesToHash = keyed.compactMap { candidate, key in
                guard let key else { return candidate }
                return (countBySize[key] ?? 0) > 1 ? candidate : nil
            }
        }

        for candidate in candidatesToHash {
            try Task.checkCancellation()
            do {
                let primary: SHA256.Digest
                var bufferedPhotoData: Data?
                if includeNearPhotos, candidate.isPhoto, !candidate.isLivePhoto {
                    let result = try digestAndOptionalBuffer(path: candidate.path, space: space, maxBufferBytes: maxNearPhotoBytes)
                    primary = result.digest
                    bufferedPhotoData = result.data
                } else {
                    primary = try digest(path: candidate.path, space: space)
                }

                defer {
                    if var data = bufferedPhotoData {
                        if !data.isEmpty { data.resetBytes(in: 0..<data.count) }
                        data.removeAll(keepingCapacity: false)
                        bufferedPhotoData = nil
                    }
                }

                var companion: SHA256.Digest?
                if candidate.isLivePhoto {
                    guard let path = candidate.companionPath else {
                        skippedCount += 1
                        continue
                    }
                    companion = try digest(path: path, space: space)
                }

                let fingerprint = Fingerprint(primary: primary, companion: companion)
                let isFirstOccurrence = matches[fingerprint] == nil
                if isFirstOccurrence {
                    order.append(fingerprint)
                }
                matches[fingerprint, default: []].append(candidate.id)

                if includeNearPhotos, candidate.isPhoto, !candidate.isLivePhoto, isFirstOccurrence {
                    guard let photoData = bufferedPhotoData else {
                        skippedCount += 1
                        continue
                    }
                    do {
                        let photo = try autoreleasepool {
                            try NearDuplicatePhoto(data: photoData)
                        }
                        nearPhotoCandidates.append((fingerprint, photo))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        skippedCount += 1
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch VaultCryptoError.keyUnavailable {
                throw VaultCryptoError.keyUnavailable
            } catch {
                skippedCount += 1
            }
        }

        #if DEBUG
        print("[DuplicateScan] exact pass complete, photo candidates=\(nearPhotoCandidates.count)")
        #endif

        var approximateGroups: [[(fingerprint: Fingerprint, photo: NearDuplicatePhoto)]] = []
        for entry in nearPhotoCandidates {
            try Task.checkCancellation()
            var matchingGroup: Int?
            for index in approximateGroups.indices {
                try Task.checkCancellation()
                var allMatch = true
                for member in approximateGroups[index] {
                    try Task.checkCancellation()
                    if !member.photo.matches(entry.photo) {
                        allMatch = false
                        break
                    }
                }
                if allMatch {
                    matchingGroup = index
                    break
                }
            }

            if let matchingGroup {
                approximateGroups[matchingGroup].append(entry)
            } else {
                approximateGroups.append([entry])
            }
        }

        var combinedFingerprints = Set<Fingerprint>()
        let nearMatches = approximateGroups.compactMap { group -> Group? in
            guard group.count > 1 else { return nil }
            combinedFingerprints.formUnion(group.map(\.fingerprint))
            return Group(ids: group.flatMap { matches[$0.fingerprint] ?? [] }, isApproximate: true)
        }
        let exactGroups = order.compactMap { fingerprint -> (fingerprint: Fingerprint, ids: [UUID])? in
            guard let ids = matches[fingerprint], ids.count > 1 else { return nil }
            return (fingerprint, ids)
        }
        let exactMatches = exactGroups
            .filter { !combinedFingerprints.contains($0.fingerprint) }
            .map { Group(ids: $0.ids, isApproximate: false) }
        #if DEBUG
        print("[DuplicateScan] finished exactGroups=\(exactMatches.count) nearGroups=\(nearMatches.count) skipped=\(skippedCount)")
        #endif
        return Result(groups: exactMatches + nearMatches, exactGroups: exactGroups.map(\.ids), skippedCount: skippedCount)
    }

    private static func digestAndOptionalBuffer(
        path: String,
        space: VaultSpaceKind,
        maxBufferBytes: Int
    ) throws -> (digest: SHA256.Digest, data: Data?) {
        let url = VaultFileStorageService.shared.fileURL(for: path)
        var hash = SHA256()
        var buffer: Data? = Data()
        try VaultCryptoService.shared.streamPlaintextChunks(fromEncryptedFileAt: url, space: space) { chunk in
            try Task.checkCancellation()
            hash.update(data: chunk)
            if var current = buffer {
                if chunk.count <= maxBufferBytes - current.count {
                    current.append(chunk)
                    buffer = current
                } else {
                    if !current.isEmpty { current.resetBytes(in: 0..<current.count) }
                    buffer = nil
                }
            }
        }
        return (hash.finalize(), buffer)
    }

    private static func digest(path: String, space: VaultSpaceKind) throws -> SHA256.Digest {
        let url = VaultFileStorageService.shared.fileURL(for: path)
        var hash = SHA256()
        try VaultCryptoService.shared.streamPlaintextChunks(fromEncryptedFileAt: url, space: space) { chunk in
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return hash.finalize()
    }
}
