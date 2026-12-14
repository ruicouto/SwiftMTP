import SwiftUI

struct InspectorView: View {
    @ObservedObject var appState: AppState

    private var selectedItem: FileItem? {
        let items = appState.selectedItems(for: appState.activePane)
        return items.count == 1 ? items.first : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let item = selectedItem {
                    itemSection(item)
                } else {
                    let count = appState.selectedItems(for: appState.activePane).count
                    if count > 1 {
                        Text("\(count) items selected")
                            .font(.headline)
                    } else {
                        Text("No Selection")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()
                deviceSection
            }
            .padding(14)
        }
        .frame(minWidth: 230, idealWidth: 250, maxWidth: 290)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func itemSection(_ item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: item.icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(item.kindDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("Size")
                        .foregroundStyle(.secondary)
                    Text(item.formattedSize)
                }
                if let date = item.dateModified {
                    GridRow {
                        Text("Modified")
                            .foregroundStyle(.secondary)
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                GridRow {
                    Text("Location")
                        .foregroundStyle(.secondary)
                    Text(item.parentPath)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                GridRow {
                    Text("Source")
                        .foregroundStyle(.secondary)
                    Text(item.source == .local ? "Mac" : "Android (MTP)")
                }
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connected Device")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            switch appState.connectionState {
            case .connected(let info):
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow {
                        Text("Device")
                            .foregroundStyle(.secondary)
                        Text(info.displayName)
                    }
                    if !info.serialNumber.isEmpty {
                        GridRow {
                            Text("Serial")
                                .foregroundStyle(.secondary)
                            Text(info.serialNumber)
                                .textSelection(.enabled)
                        }
                    }
                    if !info.deviceVersion.isEmpty {
                        GridRow {
                            Text("Version")
                                .foregroundStyle(.secondary)
                            Text(info.deviceVersion)
                        }
                    }
                }
                .font(.caption)

                if !appState.storages.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Storages")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)

                        ForEach(appState.storages) { storage in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(storage.name)
                                    .font(.caption.weight(.medium))
                                ProgressView(value: storage.usedFraction)
                                    .progressViewStyle(.linear)
                                    .controlSize(.small)
                                Text("\(storage.formattedFreeSpace) free of \(storage.formattedTotalSpace)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

            case .connecting:
                Text("Connecting…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .disconnected, .error:
                Text("No device connected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
