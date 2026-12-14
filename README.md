# SwiftMTP

A native macOS Android File Transfer (MTP) application built from scratch in Swift, SwiftUI, AppKit, and IOKit.

## Features

- **100% Native macOS Architecture**: Built with Swift, SwiftUI, AppKit (`NSWorkspace`, `FileManager`), and `IOKit`—no Electron, no external runtime, and no third-party MTP/USB libraries.
- **Direct USB / MTP Engine**: Pure Swift Media Transfer Protocol (MTP) implementation over `IOKit` bulk pipes (`CIOKitUSB` + `MTPClient`), supporting streaming uploads/downloads and 64-bit (`> 4 GB`) file sizes.
- **Dual-Pane File Browser**: Side-by-side Mac and Android panes in a resizable `HSplitView` with List (`Table`) and Grid (`LazyVGrid`) views, sortable columns, clickable breadcrumb paths, inline filtering, and storage capacity indicators.
- **Native macOS Patterns**:
  - Unified toolbar and standard macOS menu bar (`File`, `Edit`, `View`, `Go`, `Settings`).
  - Drag-and-drop between Mac and Android panes, plus dropping files directly from Finder.
  - Safe local deletion via Trash (`NSWorkspace.shared.recycle`) and `Reveal in Finder`.
  - Automatic USB device attach/detach detection via `IOKit` notifications.
  - Finder-style Inspector (`⌘I`) and native Settings (`⌘,`).

## Requirements

- macOS 13.0 (Ventura) or later
- Apple Command Line Tools or Xcode (Swift 5.10+)

## Building & Running

Build and package `SwiftMTP.app` (release configuration):

```sh
./build_app.sh release
```

Launch the app:

```sh
open build/SwiftMTP.app
```

## Keyboard Shortcuts

| Action | Shortcut |
| --- | --- |
| New Folder | `⌘N` |
| Rename | `⌘D` |
| Move to Trash / Delete | `⌘⌫` |
| Copy | `⌘C` |
| Copy to Other Pane | `⇧⌘C` |
| Paste | `⌘V` |
| Select All | `⌘A` |
| List View / Grid View | `⌘1` / `⌘2` |
| Show / Hide Hidden Files | `⇧⌘.` |
| Show / Hide Inspector | `⌘I` |
| Refresh | `⌘R` |
| Connect Device | `⌘K` |
| Back / Forward / Enclosing Folder | `⌘[` / `⌘]` / `⌘↑` |
| Home / Desktop / Downloads | `⇧⌘H` / `⇧⌘D` / `⌥⌘L` |

## Project Structure

```text
SwiftMTP/
├── Package.swift
├── build_app.sh
├── scripts/
│   └── generate_icon.swift
└── Sources/
    ├── CIOKitUSB/
    │   ├── include/CIOKitUSB.h
    │   └── CIOKitUSB.c
    └── SwiftMTP/
        ├── SwiftMTPApp.swift
        ├── Models/
        │   └── FileItem.swift
        ├── Services/
        │   ├── MTPClient.swift
        │   ├── LocalFileService.swift
        │   └── USBDeviceMonitor.swift
        ├── ViewModels/
        │   └── AppState.swift
        └── Views/
            ├── MainWindowView.swift
            ├── FilePaneView.swift
            ├── DeviceEmptyStateView.swift
            ├── TransferBarView.swift
            ├── InspectorView.swift
            ├── Dialogs.swift
            └── SettingsView.swift
```
