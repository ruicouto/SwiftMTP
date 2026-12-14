import SwiftUI

struct SettingsView: View {
    @AppStorage("showHiddenFiles") private var showHiddenFiles: Bool = false
    @AppStorage("preprocessBeforeTransfer") private var preprocessBeforeTransfer: Bool = true
    @AppStorage("confirmBeforeDelete") private var confirmBeforeDelete: Bool = true

    var body: some View {
        TabView {
            Form {
                Toggle("Show hidden files", isOn: $showHiddenFiles)
                Toggle("Confirm before deleting or moving items to Trash", isOn: $confirmBeforeDelete)
            }
            .formStyle(.grouped)
            .tabItem {
                Label("General", systemImage: "gearshape")
            }

            Form {
                Toggle("Preprocess files before transfer", isOn: $preprocessBeforeTransfer)
                Text("Calculates total file count and byte size before copying so progress bars are accurate. Disable for faster start on very large folders.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem {
                Label("Transfers", systemImage: "arrow.left.arrow.right")
            }
        }
        .frame(width: 440, height: 220)
    }
}
