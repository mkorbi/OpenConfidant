import SwiftUI

struct EngineSettingsView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(ModelManager.self) private var models

    var body: some View {
        Form {
            Section {
                ForEach(ModelCatalog.models(for: preferences.engine)) { model in
                    ModelRow(
                        model: model,
                        isActive: preferences.whisperModel == model.id,
                        state: models.state(for: model),
                        onSelect: { preferences.whisperModel = model.id },
                        onDownload: { models.download(model) },
                        onRemove: { models.remove(model) })
                }
            } header: {
                Text("Whisper models")
            } footer: {
                Text("On-device transcription with OpenAI Whisper (via WhisperKit). Pick the active model, then download it — on first use it downloads automatically if you haven't already. Larger models are more accurate but slower.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ModelRow: View {
    let model: ModelInfo
    let isActive: Bool
    let state: ModelManager.DownloadState
    var onSelect: () -> Void
    var onDownload: () -> Void
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isActive ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .imageScale(.large)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(model.displayName).fontWeight(isActive ? .semibold : .regular)
                    Text(model.approxSize).font(.caption).foregroundStyle(.secondary)
                }
                Text(model.detail).font(.caption).foregroundStyle(.secondary)

                switch state {
                case .downloading(let fraction):
                    if fraction < 0 {
                        ProgressView().controlSize(.small)
                    } else {
                        ProgressView(value: fraction).frame(maxWidth: 200)
                    }
                case .failed(let message):
                    Text(message).font(.caption2).foregroundStyle(.red).lineLimit(2)
                default:
                    EmptyView()
                }
            }

            Spacer()
            trailing
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }

    @ViewBuilder
    private var trailing: some View {
        switch state {
        case .installed:
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove downloaded model")
            }
        case .downloading:
            EmptyView()
        case .notInstalled, .failed:
            Button("Download", action: onDownload)
                .controlSize(.small)
        }
    }
}
