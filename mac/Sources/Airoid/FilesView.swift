import AiroidCore
import SwiftUI

struct FilesView: View {
    let model: Model

    var body: some View {
        Page("Files") {
            VStack(spacing: 12) {
                Image(systemName: "arrow.up.doc").font(.system(size: 30, weight: .light)).foregroundStyle(.signal)
                    .accessibilityHidden(true)
                Text(model.state.connected ? "Drop files here to send them to \(model.state.phoneName)"
                                           : "Connect your phone to send files")
                    .multilineTextAlignment(.center)
                Button("Choose files") { model.chooseFiles() }.buttonStyle(PillStyle(go: true))
                    .disabled(!model.state.connected)
                Text("From your phone: tap “Send files to your Mac” in Airoid, or share to Airoid from any app.")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.line, style: StrokeStyle(lineWidth: 1, dash: [6])))
            .padding(.horizontal, 24)

            Rows(empty: model.state.transfers.isEmpty ? "Files you send and receive are listed here." : nil) {
                ForEach(model.state.transfers) { row($0) }
                if model.state.transfers.contains(where: { $0.state == .finished || $0.state == .failed }) {
                    Button("Clear finished") { model.clearTransfers() }.buttonStyle(.plain)
                        .font(.system(size: 12)).foregroundStyle(Color.muted).padding(.top, 8)
                }
            }
        }
    }

    private func row(_ transfer: Server.Transfer) -> some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.incoming ? "arrow.down" : "arrow.up").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(transfer.state == .failed ? Color.danger : Color.teal)
                .frame(width: 36, height: 36).background(Color.raised, in: Circle())
                .accessibilityLabel(transfer.incoming ? "Received" : "Sent")
            VStack(alignment: .leading, spacing: 4) {
                Text(transfer.name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if transfer.state == .moving {
                    let part = min(Double(transfer.done) / Double(max(transfer.size, 1)), 1)
                    Capsule().fill(Color.raised).frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { bar in Capsule().fill(.signal).frame(width: bar.size.width * part) }
                        }
                        .accessibilityElement().accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
                }
                Text(status(transfer)).font(.system(size: 12))
                    .foregroundStyle(transfer.state == .failed ? Color.danger : Color.muted)
            }
            Spacer()
            if transfer.incoming, transfer.state == .finished, let url = transfer.url {
                CircleButton(symbol: "folder.fill", label: "Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
        }
        .padding(8)
    }

    private func status(_ transfer: Server.Transfer) -> String {
        let size = ByteCountFormatter.string(fromByteCount: transfer.size, countStyle: .file)
        return switch transfer.state {
        case .waiting: "Waiting, \(size)"
        case .moving where !transfer.incoming && transfer.done >= transfer.size: "Waiting for the phone to save it"
        case .moving: "\(ByteCountFormatter.string(fromByteCount: transfer.done, countStyle: .file)) of \(size)"
        case .finished: transfer.incoming ? "In Downloads, \(size)" : "On your phone, \(size)"
        case .failed: "Did not arrive"
        }
    }
}
