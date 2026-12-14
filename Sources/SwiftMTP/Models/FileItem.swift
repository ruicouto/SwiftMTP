import Foundation
import AppKit
import UniformTypeIdentifiers

enum PaneSide: String, Codable, Hashable {
    case local
    case device
}

enum ViewMode: String, CaseIterable, Codable, Identifiable {
    case list
    case grid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: return "List"
        case .grid: return "Grid"
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

struct FileItem: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let parentPath: String
    let isFolder: Bool
    let size: Int64
    let dateModified: Date?
    let fileExtension: String
    let objectHandle: UInt32?
    let parentHandle: UInt32?
    let source: PaneSide

    var formattedSize: String {
        if isFolder { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var kindDescription: String {
        if isFolder { return "Folder" }
        if !fileExtension.isEmpty,
           let utType = UTType(filenameExtension: fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))),
           let desc = utType.localizedDescription {
            return desc
        }
        return fileExtension.isEmpty ? "Document" : "\(fileExtension.uppercased()) File"
    }

    var icon: NSImage {
        if source == .local {
            return NSWorkspace.shared.icon(forFile: path)
        }
        if isFolder {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: utType)
        }
        return NSWorkspace.shared.icon(for: .data)
    }
}

struct StorageDevice: Identifiable, Hashable {
    let id: UInt32
    let name: String
    let maxCapacity: UInt64
    let freeSpaceInBytes: UInt64
    let storageType: UInt16

    var usedSpaceInBytes: UInt64 {
        maxCapacity >= freeSpaceInBytes ? (maxCapacity - freeSpaceInBytes) : 0
    }

    var usedFraction: Double {
        guard maxCapacity > 0 else { return 0 }
        return Double(usedSpaceInBytes) / Double(maxCapacity)
    }

    var formattedFreeSpace: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: freeSpaceInBytes), countStyle: .file)
    }

    var formattedTotalSpace: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: maxCapacity), countStyle: .file)
    }
}

struct ConnectedDeviceInfo: Equatable {
    let manufacturer: String
    let model: String
    let serialNumber: String
    let deviceVersion: String
    let vendorId: UInt16
    let productId: UInt16

    var displayName: String {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMfg = manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedModel.isEmpty && trimmedMfg.isEmpty {
            return "Android Device"
        }
        if trimmedModel.lowercased().hasPrefix(trimmedMfg.lowercased()) {
            return trimmedModel
        }
        return [trimmedMfg, trimmedModel].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected(ConnectedDeviceInfo)
    case error(String, hint: String?)
}

enum TransferDirection {
    case upload
    case download

    var label: String {
        switch self {
        case .upload: return "Copying to Android"
        case .download: return "Copying to Mac"
        }
    }

    var systemImage: String {
        switch self {
        case .upload: return "arrow.up.doc"
        case .download: return "arrow.down.doc"
        }
    }
}

struct TransferState {
    let direction: TransferDirection
    var isPreprocessing: Bool
    var currentFileName: String
    var currentFilePath: String
    var filesSent: Int64
    var totalFiles: Int64
    var bytesSent: Int64
    var totalBytes: Int64
    var progress: Double
    var speedMBps: Double
    var elapsedMs: Int64

    var formattedSpeed: String {
        if speedMBps <= 0 { return "" }
        return String(format: "%.1f MB/s", speedMBps)
    }

    var formattedBytesProgress: String {
        if totalBytes <= 0 {
            return ByteCountFormatter.string(fromByteCount: bytesSent, countStyle: .file)
        }
        let sent = ByteCountFormatter.string(fromByteCount: bytesSent, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return "\(sent) of \(total)"
    }
}

struct ClipboardItems {
    let items: [FileItem]
    let source: PaneSide
}
