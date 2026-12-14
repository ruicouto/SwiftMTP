import SwiftUI

struct TransferBarView: View {
    let transfer: TransferState

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.direction.systemImage)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)

            VStack(alignment: .leading, spacing: 5) {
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
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
}
