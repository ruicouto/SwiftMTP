import SwiftUI

struct TransferBarView: View {
    let transfer: TransferState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.direction.systemImage)
                .font(.title3)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(transfer.isPreprocessing ? "Preparing: \(transfer.currentFileName)" : "\(transfer.direction.label): \(transfer.currentFileName)")
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    HStack(spacing: 10) {
                        if !transfer.formattedSpeed.isEmpty {
                            Text(transfer.formattedSpeed)
                                .monospacedDigit()
                        }
                        if transfer.totalFiles > 0 {
                            Text("\(transfer.filesSent) of \(transfer.totalFiles) items")
                                .monospacedDigit()
                        }
                        Text(transfer.formattedBytesProgress)
                            .monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if transfer.isPreprocessing || transfer.totalBytes <= 0 {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                } else {
                    ProgressView(value: transfer.progress)
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }
}
