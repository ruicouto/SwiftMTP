import SwiftUI

struct MainWindowView: View {
    @ObservedObject var appState: AppState

    private var activeSearchBinding: Binding<String> {
        appState.activePane == .local ? $appState.localSearchQuery : $appState.deviceSearchQuery
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $appState.sidebarVisibility) {
            SidebarView(appState: appState)
        } detail: {
            ZStack(alignment: .bottom) {
                HSplitView {
                    if appState.showLocalPane {
                        FilePaneView(appState: appState, side: .local)
                            .frame(minWidth: 300, idealWidth: 450)
                    }

                    Group {
                        if case .connected = appState.connectionState {
                            FilePaneView(appState: appState, side: .device)
                        } else {
                            DeviceEmptyStateView(state: appState.connectionState) {
                                Task { await appState.connectDevice(silentIfMissing: false) }
                            }
                        }
                    }
                    .frame(minWidth: 320, idealWidth: 470)

                    if appState.showInspector {
                        InspectorView(appState: appState)
                    }
                }

                if let transfer = appState.transferState {
                    TransferBarView(transfer: transfer)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: appState.transferState != nil)
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(windowTitle)
        .searchable(text: activeSearchBinding, placement: .toolbar, prompt: appState.activePane == .local ? "Filter Mac" : "Filter Android")
        .toolbar {
            toolbarContent
        }
        .sheet(isPresented: Binding(
            get: { appState.newFolderPromptPane != nil },
            set: { if !$0 { appState.newFolderPromptPane = nil } }
        )) {
            if let pane = appState.newFolderPromptPane {
                NewFolderSheet(pane: pane) { name in
                    Task { await appState.createFolder(named: name, in: pane) }
                }
            }
        }
        .sheet(item: $appState.renameTarget) { item in
            RenameItemSheet(item: item) { newName in
                Task { await appState.rename(item, to: newName) }
            }
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: Binding(
                get: { appState.pendingDelete != nil },
                set: { if !$0 { appState.pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = appState.pendingDelete {
                Button(pending.pane == .local ? "Move to Trash" : "Delete Permanently", role: .destructive) {
                    let items = pending.items
                    let pane = pending.pane
                    appState.pendingDelete = nil
                    Task { await appState.performDelete(items: items, in: pane) }
                }
                Button("Cancel", role: .cancel) {
                    appState.pendingDelete = nil
                }
            }
        } message: {
            if let pending = appState.pendingDelete, pending.pane == .device {
                Text("Items deleted from an Android device cannot be recovered from the Trash.")
            }
        }
        .alert(
            "SwiftMTP",
            isPresented: Binding(
                get: { appState.alertMessage != nil },
                set: { if !$0 { appState.alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                appState.alertMessage = nil
            }
        } message: {
            if let msg = appState.alertMessage {
                Text(msg)
            }
        }
    }

    private var windowTitle: String {
        switch appState.connectionState {
        case .connected(let info):
            return "SwiftMTP — \(info.displayName)"
        default:
            return "SwiftMTP"
        }
    }

    private var deleteDialogTitle: String {
        guard let pending = appState.pendingDelete else { return "" }
        let count = pending.items.count
        if pending.pane == .local {
            return count == 1
                ? "Move \"\(pending.items[0].name)\" to Trash?"
                : "Move \(count) items to Trash?"
        } else {
            return count == 1
                ? "Delete \"\(pending.items[0].name)\" from Android?"
                : "Delete \(count) items from Android?"
        }
    }

    private var isDeviceConnected: Bool {
        if case .connected = appState.connectionState { return true }
        return false
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                appState.newFolderPromptPane = appState.activePane
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }
            .disabled(appState.activePane == .device && !isDeviceConnected)
            .help("New Folder (⌘N)")

            Button {
                appState.transferSelectedToOtherPane(from: appState.activePane)
            } label: {
                Label(
                    appState.activePane == .local ? "Copy to Android" : "Copy to Mac",
                    systemImage: appState.activePane == .local ? "arrow.right.doc.on.clipboard" : "arrow.left.doc.on.clipboard"
                )
            }
            .disabled(!isDeviceConnected || appState.selectedItems(for: appState.activePane).isEmpty || appState.transferState != nil)
            .help("Copy selected items to the other pane (⇧⌘C)")

            Button {
                if appState.activePane == .local {
                    appState.refreshLocal()
                } else {
                    Task { await appState.refreshDevice() }
                }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .help("Refresh current folder (⌘R)")
        }

        ToolbarItemGroup(placement: .automatic) {
            connectionButton

            Button {
                appState.showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "info.circle")
            }
            .help("Show or hide Inspector (⌘I)")
        }
    }

    @ViewBuilder
    private var connectionButton: some View {
        switch appState.connectionState {
        case .connected(let info):
            Menu {
                Text(info.displayName)
                if !info.serialNumber.isEmpty {
                    Text("Serial: \(info.serialNumber)")
                }
                Divider()
                Button("Refresh Device") {
                    Task { await appState.refreshDevice() }
                }
                Button("Disconnect") {
                    Task { await appState.disconnectDevice() }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                    Text(info.displayName)
                        .lineLimit(1)
                }
            }
            .help("Connected Android device")

        case .connecting:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Connecting…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

        case .disconnected, .error:
            Button {
                Task { await appState.connectDevice(silentIfMissing: false) }
            } label: {
                Label("Connect", systemImage: "cable.connector")
            }
            .help("Connect to Android device")
        }
    }
}
