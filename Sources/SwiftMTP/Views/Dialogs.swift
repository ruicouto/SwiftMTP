import SwiftUI

struct NewFolderSheet: View {
    let pane: PaneSide
    let onCreate: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var folderName: String = "Untitled Folder"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(pane == .local ? "New Folder on Mac" : "New Folder on Android")
                .font(.headline)

            TextField("Folder Name", text: $folderName)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submit()
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Create") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func submit() {
        let trimmed = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onCreate(trimmed)
        dismiss()
    }
}

struct RenameItemSheet: View {
    let item: FileItem
    let onRename: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newName: String

    init(item: FileItem, onRename: @escaping (String) -> Void) {
        self.item = item
        self.onRename = onRename
        _newName = State(initialValue: item.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rename \"\(item.name)\"")
                .font(.headline)
                .lineLimit(1)

            TextField("New Name", text: $newName)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submit()
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Rename") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func submit() {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onRename(trimmed)
        dismiss()
    }
}
