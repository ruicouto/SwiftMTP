import SwiftUI
import UniformTypeIdentifiers

struct FilePaneView: View {
    @ObservedObject var appState: AppState
    let side: PaneSide

    @State private var isDropTargeted = false
    @State private var hoveredItemId: FileItem.ID?

    private var isActive: Bool {
        appState.activePane == side
    }

    private var items: [FileItem] {
        side == .local ? appState.displayedLocalItems : appState.displayedDeviceItems
    }

    private var selection: Binding<Set<FileItem.ID>> {
        side == .local ? $appState.localSelection : $appState.deviceSelection
    }

    private var viewMode: Binding<ViewMode> {
        side == .local ? $appState.localViewMode : $appState.deviceViewMode
    }

    private var searchQuery: Binding<String> {
        side == .local ? $appState.localSearchQuery : $appState.deviceSearchQuery
    }

    private var sortOrder: Binding<[KeyPathComparator<FileItem>]> {
        side == .local ? $appState.localSortOrder : $appState.deviceSortOrder
    }

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            Divider()
            contentArea
            Divider()
            statusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .text], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                if appState.activePane != side {
                    appState.activePane = side
                }
            }
        )
    }

    // MARK: - Header (Unified Pane Bar + Breadcrumbs)

    private var paneHeader: some View {
        HStack(spacing: 10) {
            // Back / Forward / Up navigation
            HStack(spacing: 2) {
                Button {
                    appState.activePane = side
                    if side == .local {
                        appState.localGoBack()
                    } else {
                        Task { await appState.deviceGoBack() }
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 22, height: 22)
                }
                .disabled(side == .local ? appState.localBackStack.isEmpty : appState.deviceBackStack.isEmpty)
                .help("Back")

                Button {
                    appState.activePane = side
                    if side == .local {
                        appState.localGoForward()
                    } else {
                        Task { await appState.deviceGoForward() }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 22, height: 22)
                }
                .disabled(side == .local ? appState.localForwardStack.isEmpty : appState.deviceForwardStack.isEmpty)
                .help("Forward")

                Button {
                    appState.activePane = side
                    if side == .local {
                        appState.localGoUp()
                    } else {
                        Task { await appState.deviceGoUp() }
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .frame(width: 22, height: 22)
                }
                .disabled(side == .local ? appState.localURL.path == "/" : appState.devicePath == "/")
                .help("Enclosing Folder")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)

            // Pane badge + clickable breadcrumb trail
            HStack(spacing: 6) {
                Circle()
                    .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        if side == .local {
                            let components = localPathComponents
                            ForEach(Array(components.enumerated()), id: \.offset) { idx, entry in
                                if idx > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.quaternary)
                                }
                                Button(entry.name) {
                                    appState.activePane = .local
                                    appState.navigateLocal(to: entry.url)
                                }
                                .buttonStyle(.plain)
                                .font(.callout.weight(idx == components.count - 1 ? .semibold : .regular))
                                .foregroundStyle(idx == components.count - 1 ? .primary : .secondary)
                            }
                        } else {
                            let components = devicePathComponents
                            ForEach(Array(components.enumerated()), id: \.offset) { idx, entry in
                                if idx > 0 {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.quaternary)
                                }
                                Button(entry.name) {
                                    appState.activePane = .device
                                    Task { await appState.navigateDevice(to: entry.path) }
                                }
                                .buttonStyle(.plain)
                                .font(.callout.weight(idx == components.count - 1 ? .semibold : .regular))
                                .foregroundStyle(idx == components.count - 1 ? .primary : .secondary)
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            Picker("View", selection: viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.systemImage)
                        .tag(mode)
                        .help(mode.label)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 64)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var localPathComponents: [(name: String, url: URL)] {
        var result: [(String, URL)] = []
        let parts = appState.localURL.pathComponents
        var running = URL(fileURLWithPath: "/")
        for (i, part) in parts.enumerated() {
            if i == 0 && part == "/" {
                result.append(("Macintosh HD", running))
            } else {
                running = running.appendingPathComponent(part)
                result.append((part, running))
            }
        }
        return result
    }

    private var devicePathComponents: [(name: String, path: String)] {
        let storageName = appState.storages.first(where: { $0.id == appState.selectedStorageId })?.name ?? "Android"
        var result: [(String, String)] = [(storageName, "/")]
        let parts = appState.devicePath.split(separator: "/").map(String.init)
        var running = ""
        for part in parts {
            running += "/\(part)"
            result.append((part, running))
        }
        return result
    }

    // MARK: - Content Area

    @ViewBuilder
    private var contentArea: some View {
        if side == .local, let err = appState.localError {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(.orange)
                Text(err)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if side == .device, appState.isDeviceLoading && items.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading folder…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(searchQuery.wrappedValue.isEmpty ? "This folder is empty" : "No matching items")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contextMenu {
                emptyAreaContextMenu
            }
        } else {
            switch viewMode.wrappedValue {
            case .list:
                listView
            case .grid:
                gridView
            }
        }
    }

    private var listView: some View {
        Table(items, selection: selection, sortOrder: sortOrder) {
            TableColumn("Name", value: \.name) { item in
                HStack(spacing: 8) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 17, height: 17)
                    Text(item.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 1)
                .onDrag {
                    dragProvider(for: item)
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("Date Modified") { item in
                if let date = item.dateModified {
                    Text(date, style: .date)
                        .foregroundStyle(.secondary)
                } else {
                    Text("--")
                        .foregroundStyle(.tertiary)
                }
            }
            .width(min: 90, ideal: 115)

            TableColumn("Size", value: \.size) { item in
                Text(item.formattedSize)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .width(min: 65, ideal: 80)

            TableColumn("Kind") { item in
                Text(item.kindDescription)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 80, ideal: 110)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: FileItem.ID.self) { selectedIds in
            itemContextMenu(for: selectedIds)
        } primaryAction: { selectedIds in
            appState.activePane = side
            if let firstId = selectedIds.first,
               let item = items.first(where: { $0.id == firstId }) {
                appState.openItem(item)
            }
        }
    }

    private var gridView: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108, maximum: 128), spacing: 12)], spacing: 14) {
                ForEach(items) { item in
                    let isSelected = selection.wrappedValue.contains(item.id)
                    let isHovered = hoveredItemId == item.id

                    VStack(spacing: 6) {
                        Image(nsImage: item.icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 48, height: 48)
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
                            )

                        VStack(spacing: 2) {
                            Text(item.name)
                                .font(.caption.weight(isSelected ? .medium : .regular))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .truncationMode(.middle)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isSelected ? Color.accentColor : Color.clear)
                                )
                                .foregroundStyle(isSelected ? Color.white : Color.primary)

                            if !item.isFolder {
                                Text(item.formattedSize)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .frame(width: 112, height: 112, alignment: .top)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        hoveredItemId = hovering ? item.id : (hoveredItemId == item.id ? nil : hoveredItemId)
                    }
                    .onTapGesture(count: 2) {
                        appState.activePane = side
                        appState.openItem(item)
                    }
                    .onTapGesture {
                        appState.activePane = side
                        if NSEvent.modifierFlags.contains(.command) {
                            if selection.wrappedValue.contains(item.id) {
                                selection.wrappedValue.remove(item.id)
                            } else {
                                selection.wrappedValue.insert(item.id)
                            }
                        } else {
                            selection.wrappedValue = [item.id]
                        }
                    }
                    .onDrag {
                        dragProvider(for: item)
                    }
                    .contextMenu {
                        let targetIds = isSelected ? selection.wrappedValue : [item.id]
                        itemContextMenu(for: targetIds)
                    }
                }
            }
            .padding(16)
        }
        .contextMenu {
            emptyAreaContextMenu
        }
    }

    // MARK: - Context Menus

    @ViewBuilder
    private func itemContextMenu(for selectedIds: Set<FileItem.ID>) -> some View {
        let selected = items.filter { selectedIds.contains($0.id) }
        if selected.isEmpty {
            emptyAreaContextMenu
        } else {
            if selected.count == 1, let first = selected.first {
                Button("Open") {
                    appState.openItem(first)
                }
            }

            Button(side == .local ? "Copy to Android" : "Copy to Mac") {
                if side == .local {
                    Task { await appState.uploadLocalPaths(selected.map(\.path)) }
                } else {
                    Task { await appState.downloadDevicePaths(selected.map(\.path)) }
                }
            }
            .disabled(side == .local && !isDeviceConnected)

            Divider()

            Button("Copy") {
                appState.clipboard = ClipboardItems(items: selected, source: side)
            }

            if selected.count == 1, let first = selected.first {
                Button("Rename…") {
                    appState.renameTarget = first
                }
            }

            if side == .local {
                Button("Reveal in Finder") {
                    LocalFileService.shared.revealInFinder(paths: selected.map(\.path))
                }
            }

            Divider()

            Button(side == .local ? "Move to Trash" : "Delete", role: .destructive) {
                appState.requestDelete(items: selected, in: side)
            }
        }
    }

    @ViewBuilder
    private var emptyAreaContextMenu: some View {
        Button("New Folder…") {
            appState.newFolderPromptPane = side
        }
        if let clip = appState.clipboard, clip.source != side, !clip.items.isEmpty {
            Button("Paste \(clip.items.count) Item(s)") {
                appState.paste(into: side)
            }
        }
        Divider()
        Button("Refresh") {
            if side == .local {
                appState.refreshLocal()
            } else {
                Task { await appState.refreshDevice() }
            }
        }
    }

    private var isDeviceConnected: Bool {
        if case .connected = appState.connectionState { return true }
        return false
    }

    // MARK: - Drag & Drop

    private func dragProvider(for item: FileItem) -> NSItemProvider {
        let draggedItems: [FileItem]
        if selection.wrappedValue.contains(item.id) {
            draggedItems = items.filter { selection.wrappedValue.contains($0.id) }
        } else {
            draggedItems = [item]
        }

        if side == .local {
            if draggedItems.count == 1 {
                return NSItemProvider(object: URL(fileURLWithPath: item.path) as NSURL)
            }
            let encoded = draggedItems.map { "local:\($0.path)" }.joined(separator: "\n")
            return NSItemProvider(object: encoded as NSString)
        } else {
            let encoded = draggedItems.map { "device:\($0.path)" }.joined(separator: "\n")
            return NSItemProvider(object: encoded as NSString)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }

        if side == .device {
            guard isDeviceConnected else { return false }
            var collectedURLs: [String] = []
            let group = DispatchGroup()

            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                        defer { group.leave() }
                        if let urlData = data as? Data,
                           let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                            collectedURLs.append(url.path)
                        } else if let url = data as? URL {
                            collectedURLs.append(url.path)
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadObject(ofClass: NSString.self) { str, _ in
                        defer { group.leave() }
                        if let text = str as? String {
                            let lines = text.split(separator: "\n").map(String.init)
                            for line in lines where line.hasPrefix("local:") {
                                collectedURLs.append(String(line.dropFirst("local:".count)))
                            }
                        }
                    }
                }
            }

            group.notify(queue: .main) {
                if !collectedURLs.isEmpty {
                    Task { await appState.uploadLocalPaths(collectedURLs) }
                }
            }
            return true
        } else {
            var devicePaths: [String] = []
            let group = DispatchGroup()

            for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                group.enter()
                provider.loadObject(ofClass: NSString.self) { str, _ in
                    defer { group.leave() }
                    if let text = str as? String {
                        let lines = text.split(separator: "\n").map(String.init)
                        for line in lines where line.hasPrefix("device:") {
                            devicePaths.append(String(line.dropFirst("device:".count)))
                        }
                    }
                }
            }

            group.notify(queue: .main) {
                if !devicePaths.isEmpty {
                    Task { await appState.downloadDevicePaths(devicePaths) }
                }
            }
            return true
        }
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            let selected = items.filter { selection.wrappedValue.contains($0.id) }
            if selected.isEmpty {
                Text("\(items.count) \(items.count == 1 ? "item" : "items")")
            } else {
                let totalBytes = selected.filter { !$0.isFolder }.reduce(Int64(0)) { $0 + $1.size }
                let sizeText = totalBytes > 0 ? ", \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))" : ""
                Text("\(selected.count) of \(items.count) selected\(sizeText)")
            }

            Spacer()

            if side == .local {
                if let free = appState.localFreeSpace {
                    Text("\(free) available")
                }
            } else if let storage = appState.storages.first(where: { $0.id == appState.selectedStorageId }),
                      storage.maxCapacity > 0 {
                HStack(spacing: 6) {
                    ProgressView(value: storage.usedFraction)
                        .progressViewStyle(.linear)
                        .frame(width: 56)
                        .controlSize(.mini)
                    Text("\(storage.formattedFreeSpace) free of \(storage.formattedTotalSpace)")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
