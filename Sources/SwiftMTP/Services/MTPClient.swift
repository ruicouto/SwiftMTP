import Foundation
import CIOKitUSB

enum MTPError: LocalizedError {
    case usbNotFound(String)
    case usbTransferFailed(code: Int32, context: String)
    case protocolError(code: UInt16, context: String)
    case malformedPacket(String)
    case notConnected
    case pathNotFound(String)
    case localIOError(String)

    var errorDescription: String? {
        switch self {
        case .usbNotFound(let msg):
            return msg
        case .usbTransferFailed(let code, let context):
            return "\(context) (USB error 0x\(String(code, radix: 16)))"
        case .protocolError(let code, let context):
            return "\(context) (MTP response 0x\(String(code, radix: 16)))"
        case .malformedPacket(let msg):
            return "Malformed MTP packet: \(msg)"
        case .notConnected:
            return "No MTP device is connected."
        case .pathNotFound(let path):
            return "Path not found on device: \(path)"
        case .localIOError(let msg):
            return msg
        }
    }

    var userHint: String? {
        switch self {
        case .usbNotFound:
            return "Connect your Android device via USB, unlock the screen, and select \"File Transfer (MTP)\" in the USB notification."
        case .protocolError(let code, _):
            switch code {
            case 0x2019: // Device Busy
                return "The device is busy. Unlock your phone and try again."
            case 0x200F: // Access Denied
                return "Storage access was denied. Unlock your Android device and tap \"Allow\"."
            case 0x200C: // Store Full
                return "The Android device storage is full."
            case 0x200D: // Store Read-Only
                return "The selected Android storage is read-only."
            default:
                return nil
            }
        default:
            return nil
        }
    }
}

enum TransferEvent {
    case preprocess(name: String, fullPath: String, size: Int64)
    case progress(TransferProgressSnapshot)
}

struct TransferProgressSnapshot {
    let fullPath: String
    let name: String
    let elapsedMs: Int64
    let speedMBps: Double
    let totalFiles: Int64
    let filesSent: Int64
    let bytesSent: Int64
    let totalBytes: Int64
}

// MARK: - MTP Constants

private enum MTPContainerType: UInt16 {
    case command = 1
    case data = 2
    case response = 3
    case event = 4
}

private enum MTPOperation: UInt16 {
    case getDeviceInfo = 0x1001
    case openSession = 0x1002
    case closeSession = 0x1003
    case getStorageIDs = 0x1004
    case getStorageInfo = 0x1005
    case getObjectHandles = 0x1007
    case getObjectInfo = 0x1008
    case getObject = 0x1009
    case deleteObject = 0x100B
    case sendObjectInfo = 0x100C
    case sendObject = 0x100D
    case getObjectPropValue = 0x9803
    case setObjectPropValue = 0x9804
}

private enum MTPResponseCode: UInt16 {
    case ok = 0x2001
    case sessionAlreadyOpen = 0x201E
}

private enum MTPObjectFormat: UInt16 {
    case undefined = 0x3000
    case association = 0x3001
}

private enum MTPObjectProperty: UInt16 {
    case objectSize = 0xDC04
    case objectFileName = 0xDC07
}

// MARK: - Binary Helpers

private struct MTPDataReader {
    private let data: Data
    private(set) var offset: Int = 0

    init(_ data: Data) {
        self.data = data
    }

    var remaining: Int { max(0, data.count - offset) }

    mutating func readUInt8() throws -> UInt8 {
        guard offset + 1 <= data.count else { throw MTPError.malformedPacket("EOF reading UInt8") }
        let val = data[offset]
        offset += 1
        return val
    }

    mutating func readUInt16() throws -> UInt16 {
        guard offset + 2 <= data.count else { throw MTPError.malformedPacket("EOF reading UInt16") }
        let val = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
        offset += 2
        return val
    }

    mutating func readUInt32() throws -> UInt32 {
        guard offset + 4 <= data.count else { throw MTPError.malformedPacket("EOF reading UInt32") }
        let val = UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
        offset += 4
        return val
    }

    mutating func readUInt64() throws -> UInt64 {
        guard offset + 8 <= data.count else { throw MTPError.malformedPacket("EOF reading UInt64") }
        let lo = UInt64(try readUInt32())
        let hi = UInt64(try readUInt32())
        return lo | (hi << 32)
    }

    mutating func skip(_ count: Int) throws {
        guard offset + count <= data.count else { throw MTPError.malformedPacket("EOF skipping \(count) bytes") }
        offset += count
    }

    mutating func readString() throws -> String {
        let numChars = Int(try readUInt8())
        if numChars == 0 { return "" }
        var units: [UInt16] = []
        units.reserveCapacity(numChars)
        for _ in 0..<numChars {
            units.append(try readUInt16())
        }
        if units.last == 0 {
            units.removeLast()
        }
        return String(utf16CodeUnits: units, count: units.count)
    }

    mutating func readUInt16Array() throws -> [UInt16] {
        let count = Int(try readUInt32())
        var result: [UInt16] = []
        result.reserveCapacity(min(count, 4096))
        for _ in 0..<count {
            result.append(try readUInt16())
        }
        return result
    }

    mutating func readUInt32Array() throws -> [UInt32] {
        let count = Int(try readUInt32())
        var result: [UInt32] = []
        result.reserveCapacity(min(count, 16384))
        for _ in 0..<count {
            result.append(try readUInt32())
        }
        return result
    }
}

private struct MTPDataWriter {
    private(set) var data = Data()

    mutating func writeUInt8(_ value: UInt8) {
        data.append(value)
    }

    mutating func writeUInt16(_ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt32(_ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt64(_ value: UInt64) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeZeros(_ count: Int) {
        data.append(contentsOf: repeatElement(0, count: count))
    }

    mutating func writeString(_ str: String) {
        if str.isEmpty {
            writeUInt8(0)
            return
        }
        let utf16 = Array(str.utf16)
        let capped = Array(utf16.prefix(254))
        writeUInt8(UInt8(capped.count + 1))
        for unit in capped {
            writeUInt16(unit)
        }
        writeUInt16(0)
    }
}

// MARK: - MTPClient

final class MTPClient: @unchecked Sendable {
    static let shared = MTPClient()

    private let queue = DispatchQueue(label: "com.swiftmtp.usb.serial", qos: .userInitiated)
    private var usbHandle: OpaquePointer?
    private var usbSummary = SwiftMTPUSBDeviceSummary()
    private var transactionId: UInt32 = 0
    private var pathHandleCache: [String: UInt32] = [:] // key: "\(storageId):\(path)"

    private let mtpDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd'T'HHmmss"
        return df
    }()

    private init() {}

    // MARK: - Public Async API

    func initialize() async throws -> ConnectedDeviceInfo {
        try await runOnQueue {
            self.closeInternal()

            var summary = SwiftMTPUSBDeviceSummary()
            var errBuf = [CChar](repeating: 0, count: 512)
            guard let handle = swiftmtp_usb_open_first(&summary, &errBuf, errBuf.count) else {
                let msg = String(cString: errBuf)
                throw MTPError.usbNotFound(msg)
            }

            self.usbHandle = handle
            self.usbSummary = summary
            self.transactionId = 0
            self.pathHandleCache.removeAll()

            // OpenSession(1)
            let (_, respCode, _) = try self.transact(op: .openSession, params: [1])
            if respCode != MTPResponseCode.ok.rawValue && respCode != MTPResponseCode.sessionAlreadyOpen.rawValue {
                throw MTPError.protocolError(code: respCode, context: "Failed to open MTP session")
            }

            return try self.fetchDeviceInfoInternal()
        }
    }

    func fetchDeviceInfo() async throws -> ConnectedDeviceInfo {
        try await runOnQueue {
            try self.fetchDeviceInfoInternal()
        }
    }

    func fetchStorages() async throws -> [StorageDevice] {
        try await runOnQueue {
            let (dataPayload, respCode, _) = try self.transact(op: .getStorageIDs, params: [])
            guard respCode == MTPResponseCode.ok.rawValue, let dataPayload else {
                throw MTPError.protocolError(code: respCode, context: "Failed to fetch storage IDs")
            }

            var reader = MTPDataReader(dataPayload)
            let storageIDs = try reader.readUInt32Array()

            var result: [StorageDevice] = []
            for sid in storageIDs {
                let (sData, sResp, _) = try self.transact(op: .getStorageInfo, params: [sid])
                guard sResp == MTPResponseCode.ok.rawValue, let sData else { continue }
                if let storage = try? self.parseStorageInfo(sid: sid, data: sData) {
                    result.append(storage)
                }
            }
            return result
        }
    }

    func listDirectory(storageId: UInt32, path: String, skipHiddenFiles: Bool) async throws -> [FileItem] {
        try await runOnQueue {
            let normalizedPath = self.normalizePath(path)
            let parentHandle = try self.resolveHandle(storageId: storageId, path: normalizedPath)

            let (handlesData, respCode, _) = try self.transact(
                op: .getObjectHandles,
                params: [storageId, 0x00000000, parentHandle]
            )
            guard respCode == MTPResponseCode.ok.rawValue, let handlesData else {
                throw MTPError.protocolError(code: respCode, context: "Failed to list directory \(normalizedPath)")
            }

            var reader = MTPDataReader(handlesData)
            let handles = try reader.readUInt32Array()
            var items: [FileItem] = []
            items.reserveCapacity(handles.count)

            for handle in handles {
                guard let info = try? self.getObjectInfoInternal(handle: handle) else { continue }
                if skipHiddenFiles && info.filename.hasPrefix(".") { continue }

                let childPath = normalizedPath == "/" ? "/\(info.filename)" : "\(normalizedPath)/\(info.filename)"
                if info.isFolder {
                    self.pathHandleCache["\(storageId):\(childPath)"] = handle
                }

                var size = Int64(info.compressedSize32)
                if !info.isFolder && info.compressedSize32 == 0xFFFFFFFF {
                    if let size64 = try? self.getObjectSize64Internal(handle: handle) {
                        size = Int64(clamping: size64)
                    }
                }

                let ext = info.isFolder ? "" : (info.filename as NSString).pathExtension
                items.append(FileItem(
                    id: "\(storageId):\(handle):\(childPath)",
                    name: info.filename,
                    path: childPath,
                    parentPath: normalizedPath,
                    isFolder: info.isFolder,
                    size: size,
                    dateModified: info.modificationDate,
                    fileExtension: ext,
                    objectHandle: handle,
                    parentHandle: parentHandle,
                    source: .device
                ))
            }

            return items
        }
    }

    func makeDirectory(storageId: UInt32, fullPath: String) async throws {
        try await runOnQueue {
            let normalized = self.normalizePath(fullPath)
            let parentPath = self.parentPath(of: normalized)
            let folderName = (normalized as NSString).lastPathComponent
            let parentHandle = try self.resolveHandle(storageId: storageId, path: parentPath)

            let objInfoData = self.buildObjectInfoDataset(
                storageId: storageId,
                format: MTPObjectFormat.association.rawValue,
                size32: 0,
                parentHandle: parentHandle,
                associationType: 0x0001, // GenericFolder
                filename: folderName
            )

            let (_, respCode, respParams) = try self.transactWithOutgoingData(
                op: .sendObjectInfo,
                params: [storageId, parentHandle],
                outgoingData: objInfoData
            )
            guard respCode == MTPResponseCode.ok.rawValue else {
                throw MTPError.protocolError(code: respCode, context: "Failed to create folder \(folderName)")
            }

            if respParams.count >= 3 {
                self.pathHandleCache["\(storageId):\(normalized)"] = respParams[2]
            }
        }
    }

    func deleteFiles(storageId: UInt32, files: [String]) async throws {
        try await runOnQueue {
            for path in files {
                let normalized = self.normalizePath(path)
                let handle = try self.resolveHandle(storageId: storageId, path: normalized)
                let (_, respCode, _) = try self.transact(op: .deleteObject, params: [handle, 0])
                guard respCode == MTPResponseCode.ok.rawValue else {
                    throw MTPError.protocolError(code: respCode, context: "Failed to delete \((normalized as NSString).lastPathComponent)")
                }
                self.pathHandleCache.removeValue(forKey: "\(storageId):\(normalized)")
            }
        }
    }

    func renameFile(storageId: UInt32, fullPath: String, newFileName: String) async throws {
        try await runOnQueue {
            let normalized = self.normalizePath(fullPath)
            let handle = try self.resolveHandle(storageId: storageId, path: normalized)

            var writer = MTPDataWriter()
            writer.writeString(newFileName)

            let (_, respCode, _) = try self.transactWithOutgoingData(
                op: .setObjectPropValue,
                params: [handle, UInt32(MTPObjectProperty.objectFileName.rawValue)],
                outgoingData: writer.data
            )
            guard respCode == MTPResponseCode.ok.rawValue else {
                throw MTPError.protocolError(code: respCode, context: "Failed to rename to \(newFileName)")
            }

            self.pathHandleCache.removeValue(forKey: "\(storageId):\(normalized)")
        }
    }

    func uploadFiles(
        storageId: UInt32,
        sources: [String],
        destination: String,
        preprocessFiles: Bool,
        onEvent: @escaping @Sendable (TransferEvent) -> Void
    ) async throws {
        try await runOnQueue {
            let destPath = self.normalizePath(destination)
            let destHandle = try self.resolveHandle(storageId: storageId, path: destPath)

            // Collect transfer plan
            struct UploadItem {
                let localURL: URL
                let parentHandle: UInt32
                let isDir: Bool
                let size: Int64
            }

            var totalBytes: Int64 = 0
            var totalFiles: Int64 = 0
            let fm = FileManager.default

            if preprocessFiles {
                for src in sources {
                    let url = URL(fileURLWithPath: src)
                    onEvent(.preprocess(name: url.lastPathComponent, fullPath: src, size: 0))
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: src, isDirectory: &isDir) {
                        if isDir.boolValue {
                            if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey]) {
                                for case let fileURL as URL in enumerator {
                                    let vals = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                                    if vals?.isDirectory != true {
                                        totalFiles += 1
                                        totalBytes += Int64(vals?.fileSize ?? 0)
                                    }
                                }
                            }
                        } else {
                            let attrs = try? fm.attributesOfItem(atPath: src)
                            totalFiles += 1
                            totalBytes += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                        }
                    }
                }
            } else {
                totalFiles = Int64(sources.count)
                for src in sources {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: src, isDirectory: &isDir), !isDir.boolValue {
                        let attrs = try? fm.attributesOfItem(atPath: src)
                        totalBytes += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                    }
                }
            }

            let firstName = sources.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            onEvent(.progress(TransferProgressSnapshot(
                fullPath: sources.first ?? "",
                name: firstName,
                elapsedMs: 0,
                speedMBps: 0,
                totalFiles: totalFiles,
                filesSent: 0,
                bytesSent: 0,
                totalBytes: totalBytes
            )))

            let startTime = Date()
            var filesSent: Int64 = 0
            var bytesSent: Int64 = 0

            func uploadRecursive(localURL: URL, parentHandle: UInt32, deviceParentPath: String) throws {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: localURL.path, isDirectory: &isDir) else { return }

                let name = localURL.lastPathComponent
                let deviceChildPath = deviceParentPath == "/" ? "/\(name)" : "\(deviceParentPath)/\(name)"

                if isDir.boolValue {
                    // Create or reuse folder
                    let folderHandle: UInt32
                    if let existing = try? self.findChildHandle(storageId: storageId, parentHandle: parentHandle, name: name) {
                        folderHandle = existing
                    } else {
                        let objInfo = self.buildObjectInfoDataset(
                            storageId: storageId,
                            format: MTPObjectFormat.association.rawValue,
                            size32: 0,
                            parentHandle: parentHandle,
                            associationType: 0x0001,
                            filename: name
                        )
                        let (_, respCode, respParams) = try self.transactWithOutgoingData(
                            op: .sendObjectInfo,
                            params: [storageId, parentHandle],
                            outgoingData: objInfo
                        )
                        guard respCode == MTPResponseCode.ok.rawValue, respParams.count >= 3 else {
                            throw MTPError.protocolError(code: respCode, context: "Failed to create folder \(name)")
                        }
                        folderHandle = respParams[2]
                        self.pathHandleCache["\(storageId):\(deviceChildPath)"] = folderHandle
                    }

                    let children = try fm.contentsOfDirectory(at: localURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                    for child in children {
                        try uploadRecursive(localURL: child, parentHandle: folderHandle, deviceParentPath: deviceChildPath)
                    }
                } else {
                    let attrs = try fm.attributesOfItem(atPath: localURL.path)
                    let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                    let size32 = fileSize >= Int64(UInt32.max) ? UInt32.max : UInt32(fileSize)

                    let objInfo = self.buildObjectInfoDataset(
                        storageId: storageId,
                        format: MTPObjectFormat.undefined.rawValue,
                        size32: size32,
                        parentHandle: parentHandle,
                        associationType: 0,
                        filename: name
                    )

                    let (_, infoResp, _) = try self.transactWithOutgoingData(
                        op: .sendObjectInfo,
                        params: [storageId, parentHandle],
                        outgoingData: objInfo
                    )
                    guard infoResp == MTPResponseCode.ok.rawValue else {
                        throw MTPError.protocolError(code: infoResp, context: "Failed to prepare upload for \(name)")
                    }

                    try self.sendObjectFromFile(
                        fileURL: localURL,
                        fileSize: UInt64(max(0, fileSize)),
                        onChunk: { chunkBytes in
                            bytesSent += Int64(chunkBytes)
                            let elapsed = Date().timeIntervalSince(startTime)
                            let speed = elapsed > 0.05 ? (Double(bytesSent) / 1_048_576.0) / elapsed : 0
                            onEvent(.progress(TransferProgressSnapshot(
                                fullPath: localURL.path,
                                name: name,
                                elapsedMs: Int64(elapsed * 1000),
                                speedMBps: speed,
                                totalFiles: totalFiles,
                                filesSent: filesSent,
                                bytesSent: bytesSent,
                                totalBytes: totalBytes
                            )))
                        }
                    )

                    filesSent += 1
                    let elapsed = Date().timeIntervalSince(startTime)
                    let speed = elapsed > 0.05 ? (Double(bytesSent) / 1_048_576.0) / elapsed : 0
                    onEvent(.progress(TransferProgressSnapshot(
                        fullPath: localURL.path,
                        name: name,
                        elapsedMs: Int64(elapsed * 1000),
                        speedMBps: speed,
                        totalFiles: totalFiles,
                        filesSent: filesSent,
                        bytesSent: bytesSent,
                        totalBytes: totalBytes
                    )))
                }
            }

            for src in sources {
                try uploadRecursive(localURL: URL(fileURLWithPath: src), parentHandle: destHandle, deviceParentPath: destPath)
            }
        }
    }

    func downloadFiles(
        storageId: UInt32,
        sources: [String],
        destination: String,
        preprocessFiles: Bool,
        onEvent: @escaping @Sendable (TransferEvent) -> Void
    ) async throws {
        try await runOnQueue {
            let destRoot = URL(fileURLWithPath: destination, isDirectory: true)
            let fm = FileManager.default

            struct DownloadEntry {
                let handle: UInt32
                let name: String
                let devicePath: String
                let localURL: URL
                let isFolder: Bool
                let size: Int64
            }

            var plan: [DownloadEntry] = []
            var totalBytes: Int64 = 0
            var totalFiles: Int64 = 0

            func collect(devicePath: String, handle: UInt32, localTargetDir: URL) throws {
                let info = try self.getObjectInfoInternal(handle: handle)
                let localURL = localTargetDir.appendingPathComponent(info.filename)

                if info.isFolder {
                    plan.append(DownloadEntry(handle: handle, name: info.filename, devicePath: devicePath, localURL: localURL, isFolder: true, size: 0))
                    let (handlesData, respCode, _) = try self.transact(op: .getObjectHandles, params: [storageId, 0, handle])
                    guard respCode == MTPResponseCode.ok.rawValue, let handlesData else { return }
                    var reader = MTPDataReader(handlesData)
                    let childHandles = try reader.readUInt32Array()
                    for ch in childHandles {
                        if let childInfo = try? self.getObjectInfoInternal(handle: ch) {
                            let childPath = devicePath == "/" ? "/\(childInfo.filename)" : "\(devicePath)/\(childInfo.filename)"
                            try collect(devicePath: childPath, handle: ch, localTargetDir: localURL)
                        }
                    }
                } else {
                    var size = Int64(info.compressedSize32)
                    if info.compressedSize32 == 0xFFFFFFFF, let s64 = try? self.getObjectSize64Internal(handle: handle) {
                        size = Int64(clamping: s64)
                    }
                    if preprocessFiles {
                        onEvent(.preprocess(name: info.filename, fullPath: devicePath, size: size))
                    }
                    totalFiles += 1
                    totalBytes += size
                    plan.append(DownloadEntry(handle: handle, name: info.filename, devicePath: devicePath, localURL: localURL, isFolder: false, size: size))
                }
            }

            for src in sources {
                let normalized = self.normalizePath(src)
                let handle = try self.resolveHandle(storageId: storageId, path: normalized)
                try collect(devicePath: normalized, handle: handle, localTargetDir: destRoot)
            }

            let startTime = Date()
            var filesSent: Int64 = 0
            var bytesSent: Int64 = 0

            if let firstEntry = plan.first {
                onEvent(.progress(TransferProgressSnapshot(
                    fullPath: firstEntry.devicePath,
                    name: firstEntry.name,
                    elapsedMs: 0,
                    speedMBps: 0,
                    totalFiles: totalFiles,
                    filesSent: 0,
                    bytesSent: 0,
                    totalBytes: totalBytes
                )))
            }

            for entry in plan {
                if entry.isFolder {
                    try fm.createDirectory(at: entry.localURL, withIntermediateDirectories: true)
                    continue
                }

                try fm.createDirectory(at: entry.localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try self.receiveObjectToFile(handle: entry.handle, destinationURL: entry.localURL) { chunkBytes in
                    bytesSent += Int64(chunkBytes)
                    let elapsed = Date().timeIntervalSince(startTime)
                    let speed = elapsed > 0.05 ? (Double(bytesSent) / 1_048_576.0) / elapsed : 0
                    onEvent(.progress(TransferProgressSnapshot(
                        fullPath: entry.devicePath,
                        name: entry.name,
                        elapsedMs: Int64(elapsed * 1000),
                        speedMBps: speed,
                        totalFiles: totalFiles,
                        filesSent: filesSent,
                        bytesSent: bytesSent,
                        totalBytes: totalBytes
                    )))
                }

                filesSent += 1
                let elapsed = Date().timeIntervalSince(startTime)
                let speed = elapsed > 0.05 ? (Double(bytesSent) / 1_048_576.0) / elapsed : 0
                onEvent(.progress(TransferProgressSnapshot(
                    fullPath: entry.devicePath,
                    name: entry.name,
                    elapsedMs: Int64(elapsed * 1000),
                    speedMBps: speed,
                    totalFiles: totalFiles,
                    filesSent: filesSent,
                    bytesSent: bytesSent,
                    totalBytes: totalBytes
                )))
            }
        }
    }

    func dispose() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.usbHandle != nil {
                    _ = try? self.transact(op: .closeSession, params: [])
                }
                self.closeInternal()
                continuation.resume()
            }
        }
    }

    // MARK: - Internal MTP Operations

    private func closeInternal() {
        if let h = usbHandle {
            swiftmtp_usb_close(h)
            usbHandle = nil
        }
        pathHandleCache.removeAll()
    }

    private func fetchDeviceInfoInternal() throws -> ConnectedDeviceInfo {
        let (dataPayload, respCode, _) = try transact(op: .getDeviceInfo, params: [])
        guard respCode == MTPResponseCode.ok.rawValue, let dataPayload else {
            throw MTPError.protocolError(code: respCode, context: "Failed to get device info")
        }

        var reader = MTPDataReader(dataPayload)
        _ = try reader.readUInt16() // StandardVersion
        _ = try reader.readUInt32() // VendorExtensionID
        _ = try reader.readUInt16() // VendorExtensionVersion
        _ = try reader.readString() // VendorExtensionDesc
        _ = try reader.readUInt16() // FunctionalMode
        _ = try reader.readUInt16Array() // OperationsSupported
        _ = try reader.readUInt16Array() // EventsSupported
        _ = try reader.readUInt16Array() // DevicePropertiesSupported
        _ = try reader.readUInt16Array() // CaptureFormats
        _ = try reader.readUInt16Array() // ImageFormats
        let manufacturer = try reader.readString()
        let model = try reader.readString()
        let deviceVersion = try reader.readString()
        let serialNumber = try reader.readString()

        return ConnectedDeviceInfo(
            manufacturer: manufacturer,
            model: model,
            serialNumber: serialNumber,
            deviceVersion: deviceVersion,
            vendorId: usbSummary.vendor_id,
            productId: usbSummary.product_id
        )
    }

    private func parseStorageInfo(sid: UInt32, data: Data) throws -> StorageDevice {
        var reader = MTPDataReader(data)
        let storageType = try reader.readUInt16()
        _ = try reader.readUInt16() // FilesystemType
        _ = try reader.readUInt16() // AccessCapability
        let maxCapacity = try reader.readUInt64()
        let freeSpaceInBytes = try reader.readUInt64()
        _ = try reader.readUInt32() // FreeSpaceInObjects
        let storageDescription = try reader.readString()

        return StorageDevice(
            id: sid,
            name: storageDescription.isEmpty ? "Internal Storage" : storageDescription,
            maxCapacity: maxCapacity,
            freeSpaceInBytes: freeSpaceInBytes,
            storageType: storageType
        )
    }

    private struct RawObjectInfo {
        let storageId: UInt32
        let format: UInt16
        let compressedSize32: UInt32
        let parentObject: UInt32
        let filename: String
        let modificationDate: Date?

        var isFolder: Bool {
            format == MTPObjectFormat.association.rawValue
        }
    }

    private func getObjectInfoInternal(handle: UInt32) throws -> RawObjectInfo {
        let (dataPayload, respCode, _) = try transact(op: .getObjectInfo, params: [handle])
        guard respCode == MTPResponseCode.ok.rawValue, let dataPayload else {
            throw MTPError.protocolError(code: respCode, context: "Failed to get object info")
        }

        var reader = MTPDataReader(dataPayload)
        let storageId = try reader.readUInt32()
        let format = try reader.readUInt16()
        _ = try reader.readUInt16() // ProtectionStatus
        let compressedSize32 = try reader.readUInt32()
        _ = try reader.readUInt16() // ThumbFormat
        _ = try reader.readUInt32() // ThumbCompressedSize
        _ = try reader.readUInt32() // ThumbPixWidth
        _ = try reader.readUInt32() // ThumbPixHeight
        _ = try reader.readUInt32() // ImagePixWidth
        _ = try reader.readUInt32() // ImagePixHeight
        _ = try reader.readUInt32() // ImageBitDepth
        let parentObject = try reader.readUInt32()
        _ = try reader.readUInt16() // AssociationType
        _ = try reader.readUInt32() // AssociationDesc
        _ = try reader.readUInt32() // SequenceNumber
        let filename = try reader.readString()
        let captureDateStr = try reader.readString()
        let modDateStr = try reader.readString()

        let dateStr = modDateStr.isEmpty ? captureDateStr : modDateStr
        let parsedDate = parseMTPDate(dateStr)

        return RawObjectInfo(
            storageId: storageId,
            format: format,
            compressedSize32: compressedSize32,
            parentObject: parentObject,
            filename: filename,
            modificationDate: parsedDate
        )
    }

    private func getObjectSize64Internal(handle: UInt32) throws -> UInt64 {
        let (dataPayload, respCode, _) = try transact(
            op: .getObjectPropValue,
            params: [handle, UInt32(MTPObjectProperty.objectSize.rawValue)]
        )
        guard respCode == MTPResponseCode.ok.rawValue, let dataPayload else {
            throw MTPError.protocolError(code: respCode, context: "Failed to get 64-bit object size")
        }
        var reader = MTPDataReader(dataPayload)
        return try reader.readUInt64()
    }

    private func buildObjectInfoDataset(
        storageId: UInt32,
        format: UInt16,
        size32: UInt32,
        parentHandle: UInt32,
        associationType: UInt16,
        filename: String
    ) -> Data {
        var writer = MTPDataWriter()
        writer.writeUInt32(storageId)
        writer.writeUInt16(format)
        writer.writeUInt16(0) // ProtectionStatus
        writer.writeUInt32(size32)
        writer.writeUInt16(0) // ThumbFormat
        writer.writeUInt32(0) // ThumbCompressedSize
        writer.writeUInt32(0) // ThumbPixWidth
        writer.writeUInt32(0) // ThumbPixHeight
        writer.writeUInt32(0) // ImagePixWidth
        writer.writeUInt32(0) // ImagePixHeight
        writer.writeUInt32(0) // ImageBitDepth
        writer.writeUInt32(parentHandle)
        writer.writeUInt16(associationType)
        writer.writeUInt32(0) // AssociationDesc
        writer.writeUInt32(0) // SequenceNumber
        writer.writeString(filename)
        writer.writeString("") // CaptureDate
        writer.writeString("") // ModificationDate
        writer.writeString("") // Keywords
        return writer.data
    }

    private func resolveHandle(storageId: UInt32, path: String) throws -> UInt32 {
        let normalized = normalizePath(path)
        if normalized == "/" { return 0xFFFFFFFF }
        if let cached = pathHandleCache["\(storageId):\(normalized)"] {
            return cached
        }

        let parts = normalized.split(separator: "/").map(String.init)
        var currentHandle: UInt32 = 0xFFFFFFFF
        var runningPath = ""

        for part in parts {
            runningPath += "/\(part)"
            if let cached = pathHandleCache["\(storageId):\(runningPath)"] {
                currentHandle = cached
                continue
            }
            let found = try findChildHandle(storageId: storageId, parentHandle: currentHandle, name: part)
            pathHandleCache["\(storageId):\(runningPath)"] = found
            currentHandle = found
        }
        return currentHandle
    }

    private func findChildHandle(storageId: UInt32, parentHandle: UInt32, name: String) throws -> UInt32 {
        let (handlesData, respCode, _) = try transact(op: .getObjectHandles, params: [storageId, 0, parentHandle])
        guard respCode == MTPResponseCode.ok.rawValue, let handlesData else {
            throw MTPError.pathNotFound(name)
        }
        var reader = MTPDataReader(handlesData)
        let handles = try reader.readUInt32Array()
        for h in handles {
            if let info = try? getObjectInfoInternal(handle: h), info.filename == name {
                return h
            }
        }
        throw MTPError.pathNotFound(name)
    }

    private func normalizePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "/" }
        let components = trimmed.split(separator: "/").map(String.init)
        return "/" + components.joined(separator: "/")
    }

    private func parentPath(of path: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    private func parseMTPDate(_ raw: String) -> Date? {
        guard raw.count >= 15 else { return nil }
        let prefix15 = String(raw.prefix(15))
        return mtpDateFormatter.date(from: prefix15)
    }

    // MARK: - USB Bulk Transport

    private func nextTransactionId() -> UInt32 {
        transactionId &+= 1
        if transactionId == 0 { transactionId = 1 }
        return transactionId
    }

    private func makeHeader(length: UInt32, type: MTPContainerType, code: UInt16, txId: UInt32) -> Data {
        var writer = MTPDataWriter()
        writer.writeUInt32(length)
        writer.writeUInt16(type.rawValue)
        writer.writeUInt16(code)
        writer.writeUInt32(txId)
        return writer.data
    }

    private func writeBulk(_ data: Data, timeoutMs: UInt32 = 15_000) throws {
        guard let handle = usbHandle else { throw MTPError.notConnected }
        let rc = data.withUnsafeBytes { rawBuf -> Int32 in
            guard let ptr = rawBuf.baseAddress else { return 0 }
            return swiftmtp_usb_write_bulk(handle, ptr, UInt32(data.count), timeoutMs)
        }
        if rc != 0 {
            throw MTPError.usbTransferFailed(code: rc, context: "USB write failed")
        }
    }

    private func readBulkPacket(maxLength: Int = 65_536, timeoutMs: UInt32 = 15_000) throws -> Data {
        guard let handle = usbHandle else { throw MTPError.notConnected }
        var buf = Data(count: maxLength)
        var bytesRead: UInt32 = 0
        let rc = buf.withUnsafeMutableBytes { rawBuf -> Int32 in
            guard let ptr = rawBuf.baseAddress else { return -1 }
            return swiftmtp_usb_read_bulk(handle, ptr, UInt32(maxLength), &bytesRead, timeoutMs)
        }
        if rc != 0 {
            throw MTPError.usbTransferFailed(code: rc, context: "USB read failed")
        }
        buf.count = Int(bytesRead)
        return buf
    }

    private func transact(op: MTPOperation, params: [UInt32]) throws -> (Data?, UInt16, [UInt32]) {
        let txId = nextTransactionId()
        var cmd = makeHeader(
            length: UInt32(12 + params.count * 4),
            type: .command,
            code: op.rawValue,
            txId: txId
        )
        for p in params {
            var le = p.littleEndian
            withUnsafeBytes(of: &le) { cmd.append(contentsOf: $0) }
        }
        try writeBulk(cmd)
        return try readDataAndResponse()
    }

    private func transactWithOutgoingData(
        op: MTPOperation,
        params: [UInt32],
        outgoingData: Data
    ) throws -> (Data?, UInt16, [UInt32]) {
        let txId = nextTransactionId()
        var cmd = makeHeader(
            length: UInt32(12 + params.count * 4),
            type: .command,
            code: op.rawValue,
            txId: txId
        )
        for p in params {
            var le = p.littleEndian
            withUnsafeBytes(of: &le) { cmd.append(contentsOf: $0) }
        }
        try writeBulk(cmd)

        var dataPacket = makeHeader(
            length: UInt32(12 + outgoingData.count),
            type: .data,
            code: op.rawValue,
            txId: txId
        )
        dataPacket.append(outgoingData)
        try writeBulk(dataPacket)

        return try readDataAndResponse()
    }

    private func sendObjectFromFile(
        fileURL: URL,
        fileSize: UInt64,
        onChunk: (Int) -> Void
    ) throws {
        let txId = nextTransactionId()
        let cmd = makeHeader(length: 12, type: .command, code: MTPOperation.sendObject.rawValue, txId: txId)
        try writeBulk(cmd)

        guard let fh = try? FileHandle(forReadingFrom: fileURL) else {
            throw MTPError.localIOError("Cannot open local file \(fileURL.lastPathComponent)")
        }
        defer { try? fh.close() }

        let totalContainerLen: UInt32 = (fileSize + 12 >= UInt64(UInt32.max)) ? UInt32.max : UInt32(fileSize + 12)
        let dataHeader = makeHeader(length: totalContainerLen, type: .data, code: MTPOperation.sendObject.rawValue, txId: txId)

        let chunkSize = 128 * 1024
        var firstChunk = true
        while true {
            // Keep every non-final USB bulk write an exact multiple of wMaxPacketSize (512/1024)
            // so the device does not treat the first write (12-byte header + payload) as a short-packet EOT.
            let readLimit = firstChunk ? (chunkSize - 12) : chunkSize
            let chunk = try fh.read(upToCount: readLimit) ?? Data()
            if firstChunk {
                firstChunk = false
                var combined = Data(capacity: 12 + chunk.count)
                combined.append(dataHeader)
                combined.append(chunk)
                try writeBulk(combined, timeoutMs: 60_000)
                if !chunk.isEmpty { onChunk(chunk.count) }
            } else if !chunk.isEmpty {
                try writeBulk(chunk, timeoutMs: 60_000)
                onChunk(chunk.count)
            }

            if chunk.count < readLimit {
                break
            }
        }

        let (_, respCode, _) = try readDataAndResponse()
        guard respCode == MTPResponseCode.ok.rawValue else {
            throw MTPError.protocolError(code: respCode, context: "Failed to send \(fileURL.lastPathComponent)")
        }
    }

    private func receiveObjectToFile(
        handle: UInt32,
        destinationURL: URL,
        onChunk: (Int) -> Void
    ) throws {
        let txId = nextTransactionId()
        var cmd = makeHeader(length: 16, type: .command, code: MTPOperation.getObject.rawValue, txId: txId)
        var le = handle.littleEndian
        withUnsafeBytes(of: &le) { cmd.append(contentsOf: $0) }
        try writeBulk(cmd)

        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        guard let fh = try? FileHandle(forWritingTo: destinationURL) else {
            throw MTPError.localIOError("Cannot create local file \(destinationURL.lastPathComponent)")
        }
        defer { try? fh.close() }

        let maxPacket = max(Int(usbSummary.bulk_in_max_packet), 512)
        var firstPacket = try readBulkPacket(maxLength: 512 * 1024, timeoutMs: 60_000)
        guard firstPacket.count >= 12 else {
            throw MTPError.malformedPacket("Short header in GetObject")
        }

        let containerLen = readUInt32LE(firstPacket, offset: 0)
        let containerType = readUInt16LE(firstPacket, offset: 4)

        if containerType == MTPContainerType.response.rawValue {
            let code = readUInt16LE(firstPacket, offset: 6)
            throw MTPError.protocolError(code: code, context: "GetObject failed")
        }

        guard containerType == MTPContainerType.data.rawValue else {
            throw MTPError.malformedPacket("Unexpected container type \(containerType)")
        }

        let initialBody = firstPacket.subdata(in: 12..<firstPacket.count)
        if !initialBody.isEmpty {
            try fh.write(contentsOf: initialBody)
            onChunk(initialBody.count)
        }

        var totalReceived = UInt64(firstPacket.count)
        let hasExactLength = containerLen != UInt32.max

        while true {
            if hasExactLength && totalReceived >= UInt64(containerLen) {
                break
            }
            if !hasExactLength && (firstPacket.count % maxPacket != 0) {
                break
            }
            let nextPacket = try readBulkPacket(maxLength: 512 * 1024, timeoutMs: 60_000)
            if nextPacket.isEmpty { break }
            try fh.write(contentsOf: nextPacket)
            onChunk(nextPacket.count)
            totalReceived += UInt64(nextPacket.count)
            firstPacket = nextPacket
            if !hasExactLength && (nextPacket.count % maxPacket != 0) {
                break
            }
        }

        let respPacket = try readBulkPacket(maxLength: 1024, timeoutMs: 15_000)
        guard respPacket.count >= 12 else {
            throw MTPError.malformedPacket("Short response after GetObject")
        }
        let respCode = readUInt16LE(respPacket, offset: 6)
        guard respCode == MTPResponseCode.ok.rawValue else {
            throw MTPError.protocolError(code: respCode, context: "GetObject response error")
        }
    }

    private func readDataAndResponse() throws -> (Data?, UInt16, [UInt32]) {
        var dataPayload: Data?
        let maxPacket = max(Int(usbSummary.bulk_in_max_packet), 512)

        while true {
            var packet = try readBulkPacket(maxLength: 256 * 1024)
            guard packet.count >= 12 else {
                throw MTPError.malformedPacket("Container shorter than 12 bytes")
            }

            let containerLen = readUInt32LE(packet, offset: 0)
            let containerType = readUInt16LE(packet, offset: 4)
            let code = readUInt16LE(packet, offset: 6)

            if containerType == MTPContainerType.data.rawValue {
                var accumulated = Data()
                if packet.count > 12 {
                    accumulated.append(packet.subdata(in: 12..<packet.count))
                }
                let hasExactLen = containerLen != UInt32.max
                while (hasExactLen && (12 + accumulated.count) < Int(containerLen))
                    || (!hasExactLen && packet.count % maxPacket == 0) {
                    let more = try readBulkPacket(maxLength: 256 * 1024)
                    if more.isEmpty { break }
                    accumulated.append(more)
                    packet = more
                }
                dataPayload = accumulated
                continue
            }

            if containerType == MTPContainerType.response.rawValue {
                var params: [UInt32] = []
                var off = 12
                while off + 4 <= packet.count {
                    params.append(readUInt32LE(packet, offset: off))
                    off += 4
                }
                return (dataPayload, code, params)
            }

            throw MTPError.malformedPacket("Unexpected MTP container type \(containerType)")
        }
    }

    private func readUInt16LE(_ data: Data, offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private func runOnQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
