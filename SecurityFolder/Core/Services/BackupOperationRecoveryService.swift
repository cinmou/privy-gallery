import Foundation

/// 记录导出 / 导入过程中的“半成品”路径。
/// 如果应用在处理中意外退出、崩溃或被系统杀掉，下次启动时会优先清理这些残留。
nonisolated final class BackupOperationRecoveryService: @unchecked Sendable {
    static let shared = BackupOperationRecoveryService()

    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "com.securityfolder.backup-recovery")
    private var cachedRecord: BackupOperationRecord?
    private var cachedRecoveryDirectoryURL: URL?

    private init() {}

    func beginExport(partialArchiveURL: URL) {
        queue.sync {
            let record = BackupOperationRecord(
                kind: .export,
                phase: .writingArchive,
                cleanupPaths: [partialArchiveURL.path(percentEncoded: false)],
                startedAt: .now
            )
            removeCleanupLog()
            persist(record)
        }
    }

    func beginImport(stagingDirectoryURL: URL) {
        queue.sync {
            let record = BackupOperationRecord(
                kind: .importOperation,
                phase: .restoringFiles,
                cleanupPaths: [stagingDirectoryURL.path(percentEncoded: false)],
                startedAt: .now
            )
            removeCleanupLog()
            persist(record)
        }
    }

    func registerExportedFilesForCleanup(_ fileURLs: [URL]) {
        guard !fileURLs.isEmpty else { return }
        queue.sync {
            guard let record = loadRecord(), record.kind == .export else { return }
            appendCleanupPaths(fileURLs.map { $0.path(percentEncoded: false) })
        }
    }

    func registerImportedFileForCleanup(_ fileURL: URL) {
        queue.sync {
            guard let record = loadRecord(), record.kind == .importOperation else { return }
            appendCleanupPaths([fileURL.path(percentEncoded: false)])
        }
    }

    func markImportEnteringMetadataSave() {
        queue.sync {
            guard var record = loadRecord(), record.kind == .importOperation else { return }
            record.phase = .savingMetadata
            persist(record)
        }
    }

    func revertImportToRestoringFiles() {
        queue.sync {
            guard var record = loadRecord(), record.kind == .importOperation else { return }
            record.phase = .restoringFiles
            persist(record)
        }
    }

    func complete() {
        queue.sync {
            removeRecord()
            removeCleanupLog()
        }
    }

    func abortAndCleanup() {
        queue.sync {
            guard let record = loadRecord() else {
                removeCleanupLog()
                return
            }
            cleanup(paths: allCleanupPaths(for: record))
            removeRecord()
            removeCleanupLog()
        }
    }

    /// 启动时调用，清理未完成导出/导入留下的半成品与临时目录。
    func recoverIfNeeded() {
        queue.sync {
            cleanupStaleTemporaryDirectories()

            guard let record = loadRecord() else {
                removeCleanupLog()
                return
            }
            let trackedPaths = allCleanupPaths(for: record)

            if shouldSilentlyDiscard(record, trackedPaths: trackedPaths) {
                removeRecord()
                removeCleanupLog()
                return
            }

            cleanup(paths: trackedPaths)
            removeRecord()
            removeCleanupLog()
        }
    }

    private func cleanupStaleTemporaryDirectories() {
        let temporaryRoot = fileManager.temporaryDirectory
        let staleDirectories = [
            temporaryRoot.appendingPathComponent("VaultExports", isDirectory: true),
            temporaryRoot.appendingPathComponent("VaultImports", isDirectory: true)
        ]

        staleDirectories.forEach { directoryURL in
            guard fileManager.fileExists(atPath: directoryURL.path(percentEncoded: false)) else { return }
            let contents = (try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)) ?? []
            for url in contents {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private func cleanup(paths: [String]) {
        for path in Set(paths).sorted(by: { $0.count > $1.count }) {
            guard isAllowedCleanupPath(path) else { continue }
            try? fileManager.removeItem(atPath: path)
        }
    }

    private func isAllowedCleanupPath(_ path: String) -> Bool {
        guard !path.isEmpty,
              path.hasPrefix("/"),
              !path.contains("\n"),
              !path.contains("\r"),
              !path.contains("\0") else {
            return false
        }

        let rawURL = URL(fileURLWithPath: path)
        let leaf = rawURL.lastPathComponent
        guard !leaf.isEmpty, leaf != ".", leaf != ".." else {
            return false
        }

        // Resolve symlinks on the parent directory (e.g. /var -> /private/var) without following a leaf symlink.
        let canonicalParent = rawURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let canonicalCandidate = canonicalParent.appendingPathComponent(leaf).standardizedFileURL.path

        var allowedRoots: [String] = [
            fileManager.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        ]
        if let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            allowedRoots.append(documentsURL.resolvingSymlinksInPath().standardizedFileURL.path)
        }
        if let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let backupFilesURL = appSupportURL.appendingPathComponent("BackupFiles", isDirectory: true)
            allowedRoots.append(backupFilesURL.resolvingSymlinksInPath().standardizedFileURL.path)
        }

        return allowedRoots.contains { root in
            let prefix = root.hasSuffix("/") ? root : root + "/"
            return canonicalCandidate.hasPrefix(prefix)
        }
    }

    private func shouldSilentlyDiscard(_ record: BackupOperationRecord, trackedPaths: [String]) -> Bool {
        switch (record.kind, record.phase) {
        case (.importOperation, .savingMetadata):
            return true
        case (.export, _), (.importOperation, .restoringFiles), (.importOperation, .writingArchive):
            return trackedPaths.allSatisfy { !fileManager.fileExists(atPath: $0) }
        }
    }

    private var recoveryDirectoryURL: URL? {
        if let cachedRecoveryDirectoryURL,
           fileManager.fileExists(atPath: cachedRecoveryDirectoryURL.path(percentEncoded: false)) {
            return cachedRecoveryDirectoryURL
        }
        guard let applicationSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }

        var directoryURL = applicationSupportURL.appendingPathComponent("BackupRecovery", isDirectory: true)
        if !fileManager.fileExists(atPath: directoryURL.path(percentEncoded: false)) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
        try? fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directoryURL.path(percentEncoded: false))
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? directoryURL.setResourceValues(resourceValues)
        cachedRecoveryDirectoryURL = directoryURL
        return directoryURL
    }

    private var recordURL: URL? {
        recoveryDirectoryURL?.appendingPathComponent("active-operation.json")
    }

    private var cleanupLogURL: URL? {
        recoveryDirectoryURL?.appendingPathComponent("cleanup-paths.log")
    }

    private func persist(_ record: BackupOperationRecord) {
        cachedRecord = record
        guard let recordURL else { return }
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: recordURL, options: [.atomic, .completeFileProtection])
        }
    }

    private func loadRecord() -> BackupOperationRecord? {
        if let cachedRecord {
            return cachedRecord
        }
        guard let recordURL, let data = try? Data(contentsOf: recordURL),
              let record = try? JSONDecoder().decode(BackupOperationRecord.self, from: data) else {
            return nil
        }
        cachedRecord = record
        return record
    }

    private func removeRecord() {
        cachedRecord = nil
        guard let recordURL, fileManager.fileExists(atPath: recordURL.path(percentEncoded: false)) else { return }
        try? fileManager.removeItem(at: recordURL)
    }

    private func appendCleanupPaths(_ paths: [String]) {
        guard let cleanupLogURL else { return }
        let safePaths = paths.filter { !$0.isEmpty && !$0.contains("\n") && !$0.contains("\r") && !$0.contains("\0") }
        guard !safePaths.isEmpty else { return }
        let payload = safePaths.joined(separator: "\n") + "\n"
        guard let data = payload.data(using: .utf8) else { return }
        if !fileManager.fileExists(atPath: cleanupLogURL.path(percentEncoded: false)) {
            try? data.write(to: cleanupLogURL, options: [.atomic, .completeFileProtection])
            return
        }
        guard let handle = try? FileHandle(forWritingTo: cleanupLogURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    private func allCleanupPaths(for record: BackupOperationRecord) -> [String] {
        var paths = record.cleanupPaths
        if let cleanupLogURL,
           let content = try? String(contentsOf: cleanupLogURL, encoding: .utf8) {
            let logged = content.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
            paths.append(contentsOf: logged)
        }
        return paths
    }

    private func removeCleanupLog() {
        guard let cleanupLogURL, fileManager.fileExists(atPath: cleanupLogURL.path(percentEncoded: false)) else { return }
        try? fileManager.removeItem(at: cleanupLogURL)
    }
}

nonisolated private struct BackupOperationRecord: Codable {
    let kind: BackupOperationKind
    var phase: BackupOperationPhase
    var cleanupPaths: [String]
    let startedAt: Date
}

nonisolated private enum BackupOperationKind: String, Codable {
    case export
    case importOperation
}

nonisolated private enum BackupOperationPhase: String, Codable {
    case writingArchive
    case restoringFiles
    case savingMetadata
}
