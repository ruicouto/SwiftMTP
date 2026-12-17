import SwiftUI

struct TransferBarView: View {
    let transfer: TransferState

    private var showDeterminateBar: Bool {
        !transfer.isPreprocessing && (transfer.totalBytes > 0 || transfer.totalFiles > 0)
    }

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
                        if showDeterminateBar {
                            Text("\(Int((transfer.progress * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                if showDeterminateBar {
                    ProgressView(value: transfer.progress, total: 1.0)
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                } else {
                    IndeterminateLinearBar()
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

private struct IndeterminateLinearBar: View {
    @State private var phase: CGFloat = -0.35

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let segmentWidth = max(48, width * 0.30)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: segmentWidth)
                    .offset(x: phase * (width + segmentWidth) - segmentWidth)
            }
            .clipShape(Capsule())
            .onAppear {
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                    phase = 1.0
                }
            }
        }
        .frame(height: 5)
    }
}
