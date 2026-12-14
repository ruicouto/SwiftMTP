import SwiftUI

struct DeviceEmptyStateView: View {
    let state: ConnectionState
    let onConnect: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: iconName)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(iconColor)
                .symbolRenderingMode(.hierarchical)

            VStack(spacing: 6) {
                Text(titleText)
                    .font(.title3.weight(.semibold))

                Text(subtitleText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            if case .connecting = state {
                ProgressView()
                    .controlSize(.regular)
                    .padding(.top, 4)
            } else {
                Button(action: onConnect) {
                    Label("Connect Device", systemImage: "cable.connector")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("Connect your Android phone via USB", systemImage: "1.circle")
                Label("Unlock the phone screen", systemImage: "2.circle")
                Label("Set USB mode to File Transfer (MTP)", systemImage: "3.circle")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var iconName: String {
        switch state {
        case .disconnected: return "iphone.slash"
        case .connecting: return "cable.connector"
        case .error: return "exclamationmark.triangle"
        case .connected: return "iphone"
        }
    }

    private var iconColor: Color {
        switch state {
        case .error: return .orange
        default: return .secondary
        }
    }

    private var titleText: String {
        switch state {
        case .disconnected: return "No Android Device Connected"
        case .connecting: return "Connecting to Device…"
        case .error: return "Couldn't Connect to Device"
        case .connected: return "Connected"
        }
    }

    private var subtitleText: String {
        switch state {
        case .disconnected:
            return "Plug in your Android device with a USB cable to browse and transfer files."
        case .connecting:
            return "Initializing MTP session…"
        case .error(let message, let hint):
            return hint ?? message
        case .connected:
            return ""
        }
    }
}
