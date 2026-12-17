import Foundation
import SwiftUI
import Combine

@MainActor
final class AppState: ObservableObject {
    // MARK: - Persistent Settings
    @AppStorage("showHiddenFiles") var showHiddenFiles: Bool = false {
        didSet {
            refreshLocal()
            Task { await refreshDevice() }
        }
    }
    @AppStorage("preprocessBeforeTransfer") var preprocessBeforeTransfer: Bool = true
    @AppStorage("confirmBeforeDelete") var confirmBeforeDelete: Bool = true
    @AppStorage("showInspector") var showInspector: Bool = false
    @AppStorage("showLocalPane") var showLocalPane: Bool = true

    // MARK: - Active Focus
    @Published var activePane: PaneSide = .local
    @Published var sidebarVisibility: NavigationSplitViewVisibility = .all

    // MARK: - Local Pane State
    @Published var localURL: URL
    @Published var localItems: [FileItem] = []
    @Published var localSelection: Set<FileItem.ID> = []
    @Published var localSearchQuery: String = ""
    @Published var localViewMode: ViewMode = .list
    @Published var localSortOrder: [KeyPathComparator<FileItem>] = [
        KeyPathComparator(\.name, comparator: .localizedStandard)
    ]
    @Published var localBackStack: [URL] = []
    @Published var localForwardStack: [URL] = []
    @Published var localFreeSpace: String?
    @Published var localError: String?

    // MARK: - Device Pane State
    @Published var connectionState: ConnectionState = .disconnected
    @Published var storages: [StorageDevice] = []
    @Published var selectedStorageId: UInt32?
    @Published var devicePath: String = "/"
    @Published var deviceItems: [FileItem] = []
    @Published var deviceSelection: Set<FileItem.ID> = []
    @Published var deviceSearchQuery: String = ""
    @Published var deviceViewMode: ViewMode = .list
    @Published var deviceSortOrder: [KeyPathComparator<FileItem>] = [
        KeyPathComparator(\.name, comparator: .localizedStandard)
    ]
    @Published var deviceBackStack: [String] = []
    @Published var deviceForwardStack: [String] = []
    @Published var isDeviceLoading: Bool = false

    // MARK: - Transfer & Clipboard
    @Published var transferState: TransferState?
    @Published var clipboard: ClipboardItems?

    // MARK: - Modals / Alerts
    @Published var newFolderPromptPane: PaneSide?
    @Published var renameTarget: FileItem?
    @Published var pendingDelete: (pane: PaneSide, items: [FileItem])?
    @Published var alertMessage: String?

    private let mtp = MTPClient.shared
    private let localFS = LocalFileService.shared
    private let usbMonitor = USBDeviceMonitor()
    private var usbDebounceTask: Task<Void, Never>?

    init() {
        let initialURL = FileManager.default.homeDirectoryForCurrentUser
        self.localURL = initialURL
        refreshLocal()
        setupUSBMonitor()

        Task {
            await connectDevice(silentIfMissing: true)
        }
    }

    // MARK: - USB Monitoring

    private func setupUSBMonitor() {
        usbMonitor.onDeviceAttached = { [weak self] in
            guard let self else { return }
            self.usbDebounceTask?.cancel()
            self.usbDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if Task.isCancelled { return }
                if case .connected = self.connectionState { return }
                await self.connectDevice(silentIfMissing: false)
            }
        }
        usbMonitor.onDeviceDetached = { [weak self] in
            guard let self else { return }
            Task {
                if case .connected = self.connectionState {
                    do {
                        _ = try await self.mtp.fetchDeviceInfo()
                    } catch {
                        await self.disconnectDevice()
                    }
                }
            }
        }
        usbMonitor.start()
    }

    // MARK: - Connection

    func connectDevice(silentIfMissing: Bool = false) async {
        guard connectionState != .connecting else { return }
        connectionState = .connecting

        do {
            let info = try await mtp.initialize()
            let fetchedStorages = try await mtp.fetchStorages()
            self.storages = fetchedStorages
            self.selectedStorageId = fetchedStorages.first?.id
            self.devicePath = "/"
            self.deviceBackStack.removeAll()
            self.deviceForwardStack.removeAll()
            self.connectionState = .connected(info)

            if selectedStorageId != nil {
                await refreshDevice()
            }
        } catch let err as MTPError {
            if silentIfMissing {
                self.connectionState = .disconnected
            } else {
                self.connectionState = .error(err.localizedDescription, hint: err.userHint)
            }
        } catch {
            if silentIfMissing {
                self.connectionState = .disconnected
            } else {
                self.connectionState = .error(error.localizedDescription, hint: nil)
            }
        }
    }

    func disconnectDevice() async {
        await mtp.dispose()
        storages = []
        selectedStorageId = nil
        deviceItems = []
        deviceSelection = []
        devicePath = "/"
        deviceBackStack.removeAll()
        deviceForwardStack.removeAll()
        connectionState = .disconnected
    }

    func selectStorage(_ storageId: UInt32) async {
        guard selectedStorageId != storageId else { return }
        selectedStorageId = storageId
        devicePath = "/"
        deviceBackStack.removeAll()
        deviceForwardStack.removeAll()
        await refreshDevice()
    }

    // MARK: - Filtered & Sorted Items

    var displayedLocalItems: [FileItem] {
        filterAndSort(localItems, query: localSearchQuery, sortOrder: localSortOrder)
    }

    var displayedDeviceItems: [FileItem] {
        filterAndSort(deviceItems, query: deviceSearchQuery, sortOrder: deviceSortOrder)
    }

    private func filterAndSort(
        _ items: [FileItem],
        query: String,
        sortOrder: [KeyPathComparator<FileItem>]
    ) -> [FileItem] {
        let filtered: [FileItem]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            filtered = items
        } else {
            filtered = items.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        }

        let folders = filtered.filter(\.isFolder).sorted(using: sortOrder)
        let files = filtered.filter { !$0.isFolder }.sorted(using: sortOrder)
        return folders + files
    }

    // MARK: - Local Navigation & Refresh

    func refreshLocal() {
        do {
            localError = nil
            localItems = try localFS.listDirectory(at: localURL, showHidden: showHiddenFiles)
            localFreeSpace = localFS.freeSpaceString(for: localURL)
            let validIds = Set(localItems.map(\.id))
            localSelection = localSelection.intersection(validIds)
        } catch {
            localError = error.localizedDescription
            localItems = []
        }
    }

    func navigateLocal(to url: URL, recordHistory: Bool = true) {
        guard url != localURL else { return }
        if recordHistory {
            localBackStack.append(localURL)
            localForwardStack.removeAll()
        }
        localURL = url
        localSelection.removeAll()
        localSearchQuery = ""
        refreshLocal()
    }

    func localGoBack() {
        guard let prev = localBackStack.popLast() else { return }
        localForwardStack.append(localURL)
        navigateLocal(to: prev, recordHistory: false)
    }

    func localGoForward() {
        guard let next = localForwardStack.popLast() else { return }
        localBackStack.append(localURL)
        navigateLocal(to: next, recordHistory: false)
    }

    func localGoUp() {
        let parent = localURL.deletingLastPathComponent()
        if parent.path != localURL.path {
            navigateLocal(to: parent)
        }
    }

    // MARK: - Device Navigation & Refresh

    func refreshDevice() async {
        guard case .connected = connectionState, let storageId = selectedStorageId else { return }
        isDeviceLoading = true
        defer { isDeviceLoading = false }

        do {
            let items = try await mtp.listDirectory(
                storageId: storageId,
                path: devicePath,
                skipHiddenFiles: !showHiddenFiles
            )
            self.deviceItems = items
            let validIds = Set(items.map(\.id))
            self.deviceSelection = self.deviceSelection.intersection(validIds)
            if let updatedStorages = try? await mtp.fetchStorages() {
                self.storages = updatedStorages
            }
        } catch let err as MTPError {
            self.connectionState = .error(err.localizedDescription, hint: err.userHint)
        } catch {
            self.alertMessage = error.localizedDescription
        }
    }

    func navigateDevice(to path: String, recordHistory: Bool = true) async {
        let normalized = path.isEmpty ? "/" : path
        guard normalized != devicePath else { return }
        if recordHistory {
            deviceBackStack.append(devicePath)
            deviceForwardStack.removeAll()
        }
        devicePath = normalized
        deviceSelection.removeAll()
        deviceSearchQuery = ""
        await refreshDevice()
    }

    func deviceGoBack() async {
        guard let prev = deviceBackStack.popLast() else { return }
        deviceForwardStack.append(devicePath)
        await navigateDevice(to: prev, recordHistory: false)
    }

    func deviceGoForward() async {
        guard let next = deviceForwardStack.popLast() else { return }
        deviceBackStack.append(devicePath)
        await navigateDevice(to: next, recordHistory: false)
    }

    func deviceGoUp() async {
        guard devicePath != "/" else { return }
        let parent = (devicePath as NSString).deletingLastPathComponent
        await navigateDevice(to: parent.isEmpty ? "/" : parent)
    }

    // MARK: - Item Activation

    func openItem(_ item: FileItem) {
        if item.source == .local {
            if item.isFolder {
                navigateLocal(to: URL(fileURLWithPath: item.path))
            } else {
                localFS.openItem(at: item.path)
            }
        } else {
            if item.isFolder {
                Task { await navigateDevice(to: item.path) }
            }
        }
    }

    // MARK: - Selection Helpers

    func selectedItems(for pane: PaneSide) -> [FileItem] {
        switch pane {
        case .local:
            return localItems.filter { localSelection.contains($0.id) }
        case .device:
            return deviceItems.filter { deviceSelection.contains($0.id) }
        }
    }

    func selectAll(in pane: PaneSide) {
        switch pane {
        case .local:
            localSelection = Set(displayedLocalItems.map(\.id))
        case .device:
            deviceSelection = Set(displayedDeviceItems.map(\.id))
        }
    }

    // MARK: - File Operations

    func createFolder(named rawName: String, in pane: PaneSide) async {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        switch pane {
        case .local:
            do {
                _ = try localFS.createDirectory(named: name, in: localURL)
                refreshLocal()
            } catch {
                alertMessage = "Could not create folder: \(error.localizedDescription)"
            }
        case .device:
            guard let storageId = selectedStorageId else { return }
            let targetPath = devicePath == "/" ? "/\(name)" : "\(devicePath)/\(name)"
            do {
                try await mtp.makeDirectory(storageId: storageId, fullPath: targetPath)
                await refreshDevice()
            } catch {
                alertMessage = "Could not create folder on device: \(error.localizedDescription)"
            }
        }
    }

    func rename(_ item: FileItem, to rawNewName: String) async {
        let newName = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != item.name else { return }

        switch item.source {
        case .local:
            do {
                _ = try localFS.renameItem(at: item.path, to: newName)
                refreshLocal()
            } catch {
                alertMessage = "Could not rename item: \(error.localizedDescription)"
            }
        case .device:
            guard let storageId = selectedStorageId else { return }
            do {
                try await mtp.renameFile(storageId: storageId, fullPath: item.path, newFileName: newName)
                await refreshDevice()
            } catch {
                alertMessage = "Could not rename item on device: \(error.localizedDescription)"
            }
        }
    }

    func requestDelete(items: [FileItem], in pane: PaneSide) {
        guard !items.isEmpty else { return }
        if confirmBeforeDelete {
            pendingDelete = (pane, items)
        } else {
            Task { await performDelete(items: items, in: pane) }
        }
    }

    func performDelete(items: [FileItem], in pane: PaneSide) async {
        let paths = items.map(\.path)
        switch pane {
        case .local:
            do {
                try await localFS.moveToTrash(paths: paths)
                refreshLocal()
            } catch {
                alertMessage = "Could not move items to Trash: \(error.localizedDescription)"
            }
        case .device:
            guard let storageId = selectedStorageId else { return }
            do {
                try await mtp.deleteFiles(storageId: storageId, files: paths)
                await refreshDevice()
            } catch {
                alertMessage = "Could not delete items on device: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Copy / Paste & Transfers

    func copySelected(from pane: PaneSide) {
        let items = selectedItems(for: pane)
        guard !items.isEmpty else { return }
        clipboard = ClipboardItems(items: items, source: pane)
    }

    func paste(into targetPane: PaneSide) {
        guard let clipboard, clipboard.source != targetPane, !clipboard.items.isEmpty else { return }
        switch (clipboard.source, targetPane) {
        case (.local, .device):
            Task { await uploadLocalPaths(clipboard.items.map(\.path)) }
        case (.device, .local):
            Task { await downloadDevicePaths(clipboard.items.map(\.path)) }
        default:
            break
        }
    }

    func transferSelectedToOtherPane(from pane: PaneSide) {
        let items = selectedItems(for: pane)
        guard !items.isEmpty else { return }
        switch pane {
        case .local:
            Task { await uploadLocalPaths(items.map(\.path)) }
        case .device:
            Task { await downloadDevicePaths(items.map(\.path)) }
        }
    }

    func uploadLocalPaths(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        guard case .connected = connectionState, let storageId = selectedStorageId else {
            alertMessage = "Connect an Android device before transferring files."
            return
        }
        guard transferState == nil else {
            alertMessage = "A transfer is already in progress."
            return
        }

        transferState = TransferState(
            direction: .upload,
            isPreprocessing: preprocessBeforeTransfer,
            currentFileName: "Preparing transfer…",
            currentFilePath: "",
            filesSent: 0,
            totalFiles: Int64(paths.count),
            bytesSent: 0,
            totalBytes: 0,
            progress: 0,
            speedMBps: 0,
            elapsedMs: 0
        )

        do {
            try await mtp.uploadFiles(
                storageId: storageId,
                sources: paths,
                destination: devicePath,
                preprocessFiles: preprocessBeforeTransfer
            ) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleTransferEvent(event)
                }
            }
            transferState = nil
            await refreshDevice()
        } catch {
            transferState = nil
            alertMessage = "Upload failed: \(error.localizedDescription)"
        }
    }

    func downloadDevicePaths(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        guard case .connected = connectionState, let storageId = selectedStorageId else {
            alertMessage = "No Android device connected."
            return
        }
        guard transferState == nil else {
            alertMessage = "A transfer is already in progress."
            return
        }

        transferState = TransferState(
            direction: .download,
            isPreprocessing: preprocessBeforeTransfer,
            currentFileName: "Preparing transfer…",
            currentFilePath: "",
            filesSent: 0,
            totalFiles: Int64(paths.count),
            bytesSent: 0,
            totalBytes: 0,
            progress: 0,
            speedMBps: 0,
            elapsedMs: 0
        )

        do {
            try await mtp.downloadFiles(
                storageId: storageId,
                sources: paths,
                destination: localURL.path,
                preprocessFiles: preprocessBeforeTransfer
            ) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleTransferEvent(event)
                }
            }
            transferState = nil
            refreshLocal()
        } catch {
            transferState = nil
            alertMessage = "Download failed: \(error.localizedDescription)"
        }
    }

    private func handleTransferEvent(_ event: TransferEvent) {
        guard var state = transferState else { return }
        switch event {
        case .preprocess(let name, let fullPath, _):
            state.isPreprocessing = true
            state.currentFileName = name
            state.currentFilePath = fullPath
        case .progress(let snap):
            state.isPreprocessing = false
            state.currentFileName = snap.name
            state.currentFilePath = snap.fullPath
            state.filesSent = snap.filesSent
            state.totalFiles = snap.totalFiles
            state.bytesSent = snap.bytesSent
            state.totalBytes = snap.totalBytes
            if snap.totalBytes > 0 {
                state.progress = min(max(Double(snap.bytesSent) / Double(snap.totalBytes), 0), 1)
            } else if snap.totalFiles > 0 {
                state.progress = min(max(Double(snap.filesSent) / Double(snap.totalFiles), 0), 1)
            } else {
                state.progress = 0
            }
            state.speedMBps = snap.speedMBps
            state.elapsedMs = snap.elapsedMs
        }
        transferState = state
    }
}
