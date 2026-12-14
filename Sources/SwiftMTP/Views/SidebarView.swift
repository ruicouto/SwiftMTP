import SwiftUI

enum SidebarLocation: Hashable {
    case localHome
    case localDesktop
    case localDocuments
    case localDownloads
    case localRoot
    case deviceStorage(UInt32)
}

struct SidebarView: View {
    @ObservedObject var appState: AppState

    private var currentSelection: SidebarLocation? {
        if appState.activePane == .device, let sid = appState.selectedStorageId {
            return .deviceStorage(sid)
        }
        let fm = FileManager.default
        if appState.localURL == fm.homeDirectoryForCurrentUser { return .localHome }
        if appState.localURL == fm.urls(for: .desktopDirectory, in: .userDomainMask).first { return .localDesktop }
        if appState.localURL == fm.urls(for: .documentDirectory, in: .userDomainMask).first { return .localDocuments }
        if appState.localURL == fm.urls(for: .downloadsDirectory, in: .userDomainMask).first { return .localDownloads }
        if appState.localURL.path == "/" { return .localRoot }
        return nil
    }

    var body: some View {
        List(selection: Binding(
            get: { currentSelection },
            set: { handleSelection($0) }
        )) {
            Section("Mac") {
                Label("Home", systemImage: "house")
                    .tag(SidebarLocation.localHome)
                Label("Desktop", systemImage: "menubar.dock.rectangle")
                    .tag(SidebarLocation.localDesktop)
                Label("Documents", systemImage: "doc")
                    .tag(SidebarLocation.localDocuments)
                Label("Downloads", systemImage: "arrow.down.circle")
                    .tag(SidebarLocation.localDownloads)
                Label("Macintosh HD", systemImage: "internaldrive")
                    .tag(SidebarLocation.localRoot)
            }

            Section("Android") {
                switch appState.connectionState {
                case .connected(let info):
                    if appState.storages.isEmpty {
                        Label(info.displayName, systemImage: "iphone")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.storages) { storage in
                            VStack(alignment: .leading, spacing: 3) {
                                Label(storage.name, systemImage: "iphone")
                                if storage.maxCapacity > 0 {
                                    Text("\(storage.formattedFreeSpace) free of \(storage.formattedTotalSpace)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 22)
                                }
                            }
                            .padding(.vertical, 2)
                            .tag(SidebarLocation.deviceStorage(storage.id))
                        }
                    }

                case .connecting:
                    HStack(spacing: 8) {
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
                        Label("Connect Device", systemImage: "cable.connector")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 175, ideal: 205, max: 250)
    }

    private func handleSelection(_ location: SidebarLocation?) {
        guard let location else { return }
        let fm = FileManager.default
        switch location {
        case .localHome:
            appState.activePane = .local
            appState.navigateLocal(to: fm.homeDirectoryForCurrentUser)
        case .localDesktop:
            if let url = fm.urls(for: .desktopDirectory, in: .userDomainMask).first {
                appState.activePane = .local
                appState.navigateLocal(to: url)
            }
        case .localDocuments:
            if let url = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                appState.activePane = .local
                appState.navigateLocal(to: url)
            }
        case .localDownloads:
            if let url = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                appState.activePane = .local
                appState.navigateLocal(to: url)
            }
        case .localRoot:
            appState.activePane = .local
            appState.navigateLocal(to: URL(fileURLWithPath: "/"))
        case .deviceStorage(let sid):
            appState.activePane = .device
            Task { await appState.selectStorage(sid) }
        }
    }
}
