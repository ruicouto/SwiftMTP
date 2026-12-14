import Foundation
import AppKit

final class LocalFileService {
    static let shared = LocalFileService()
    private let fm = FileManager.default

    private init() {}

    func listDirectory(at url: URL, showHidden: Bool) throws -> [FileItem] {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isPackageKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .isHiddenKey
        ]
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let contents = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: options)

        return contents.compactMap { itemURL in
            let values = try? itemURL.resourceValues(forKeys: Set(keys))
            let isDir = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
            let size = isDir ? 0 : Int64(values?.fileSize ?? 0)
            let parentPath = itemURL.deletingLastPathComponent().path

            return FileItem(
                id: itemURL.path,
                name: itemURL.lastPathComponent,
                path: itemURL.path,
                parentPath: parentPath,
                isFolder: isDir,
                size: size,
                dateModified: values?.contentModificationDate,
                fileExtension: itemURL.pathExtension,
                objectHandle: nil,
                parentHandle: nil,
                source: .local
            )
        }
    }

    func createDirectory(named name: String, in parentURL: URL) throws -> URL {
        let newURL = parentURL.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: newURL, withIntermediateDirectories: false)
        return newURL
    }

    func renameItem(at path: String, to newName: String) throws -> URL {
        let sourceURL = URL(fileURLWithPath: path)
        let destURL = sourceURL.deletingLastPathComponent().appendingPathComponent(newName)
        try fm.moveItem(at: sourceURL, to: destURL)
        return destURL
    }

    func moveToTrash(paths: [String]) async throws {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.recycle(urls) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func openItem(at path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func revealInFinder(paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func freeSpaceString(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let available = values.volumeAvailableCapacityForImportantUsage else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
    }
}
