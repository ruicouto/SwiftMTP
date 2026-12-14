import SwiftUI
import AppKit

@main
struct SwiftMTPApp: App {
    @StateObject private var appState = AppState()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup {
            MainWindowView(appState: appState)
                .frame(minWidth: 900, minHeight: 540)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1220, height: 740)
        .commands {
            fileCommands
            editCommands
            viewCommands
            goCommands
        }

        Settings {
            SettingsView()
        }
    }

    // MARK: - Native Menu Bar Commands

    @CommandsBuilder
    private var fileCommands: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Folder") {
                appState.newFolderPromptPane = appState.activePane
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(appState.activePane == .device && !isDeviceConnected)

            Button("Rename…") {
                let selected = appState.selectedItems(for: appState.activePane)
                if selected.count == 1 {
                    appState.renameTarget = selected.first
                }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(appState.selectedItems(for: appState.activePane).count != 1)

            Divider()

            Button(appState.activePane == .local ? "Move to Trash" : "Delete") {
                let items = appState.selectedItems(for: appState.activePane)
                appState.requestDelete(items: items, in: appState.activePane)
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(appState.selectedItems(for: appState.activePane).isEmpty)

            Divider()

            Button("Connect Device") {
                Task { await appState.connectDevice(silentIfMissing: false) }
            }
            .keyboardShortcut("k", modifiers: .command)
        }
    }

    @CommandsBuilder
    private var editCommands: some Commands {
        CommandGroup(replacing: .pasteboard) {
            Button("Copy") {
                appState.copySelected(from: appState.activePane)
            }
            .keyboardShortcut("c", modifiers: .command)
            .disabled(appState.selectedItems(for: appState.activePane).isEmpty)

            Button("Copy to Other Pane") {
                appState.transferSelectedToOtherPane(from: appState.activePane)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!isDeviceConnected || appState.selectedItems(for: appState.activePane).isEmpty)

            Button("Paste") {
                appState.paste(into: appState.activePane)
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(appState.clipboard == nil || appState.clipboard?.source == appState.activePane)

            Divider()

            Button("Select All") {
                appState.selectAll(in: appState.activePane)
            }
            .keyboardShortcut("a", modifiers: .command)
        }
    }

    @CommandsBuilder
    private var viewCommands: some Commands {
        CommandGroup(after: .sidebar) {
            Button("as List") {
                if appState.activePane == .local {
                    appState.localViewMode = .list
                } else {
                    appState.deviceViewMode = .list
                }
            }
            .keyboardShortcut("1", modifiers: .command)

            Button("as Grid") {
                if appState.activePane == .local {
                    appState.localViewMode = .grid
                } else {
                    appState.deviceViewMode = .grid
                }
            }
            .keyboardShortcut("2", modifiers: .command)

            Divider()

            Button(appState.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                appState.showHiddenFiles.toggle()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])

            Button(appState.showInspector ? "Hide Inspector" : "Show Inspector") {
                appState.showInspector.toggle()
            }
            .keyboardShortcut("i", modifiers: .command)

            Divider()

            Button("Refresh") {
                if appState.activePane == .local {
                    appState.refreshLocal()
                } else {
                    Task { await appState.refreshDevice() }
                }
            }
            .keyboardShortcut("r", modifiers: .command)
        }
    }

    @CommandsBuilder
    private var goCommands: some Commands {
        CommandMenu("Go") {
            Button("Back") {
                if appState.activePane == .local {
                    appState.localGoBack()
                } else {
                    Task { await appState.deviceGoBack() }
                }
            }
            .keyboardShortcut("[", modifiers: .command)

            Button("Forward") {
                if appState.activePane == .local {
                    appState.localGoForward()
                } else {
                    Task { await appState.deviceGoForward() }
                }
            }
            .keyboardShortcut("]", modifiers: .command)

            Button("Enclosing Folder") {
                if appState.activePane == .local {
                    appState.localGoUp()
                } else {
                    Task { await appState.deviceGoUp() }
                }
            }
            .keyboardShortcut(.upArrow, modifiers: .command)

            Divider()

            Button("Home") {
                appState.activePane = .local
                appState.navigateLocal(to: FileManager.default.homeDirectoryForCurrentUser)
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])

            Button("Downloads") {
                if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                    appState.activePane = .local
                    appState.navigateLocal(to: url)
                }
            }
            .keyboardShortcut("l", modifiers: [.command, .option])

            Button("Desktop") {
                if let url = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first {
                    appState.activePane = .local
                    appState.navigateLocal(to: url)
                }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }
    }

    private var isDeviceConnected: Bool {
        if case .connected = appState.connectionState { return true }
        return false
    }
}
