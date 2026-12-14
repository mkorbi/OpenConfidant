import SwiftUI

struct SummarySettingsView: View {
    @Environment(Preferences.self) private var preferences

    @State private var apiKey = ""
    @State private var apiKeySaved = false
    @State private var ollamaModels: [String] = []
    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section {
                Picker("Model", selection: $prefs.summaryProvider) {
                    ForEach(SummaryProviderKind.allCases) { Text($0.displayName).tag($0) }
                }
                providerSettings
                HStack {
                    Button(isTesting ? "Testing…" : "Test") { test() }
                        .disabled(isTesting)
                    if let testResult {
                        Text(testResult).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            } header: {
                Text("Summary model")
            } footer: {
                Text(privacyNote).font(.caption).foregroundStyle(.secondary)
            }

            Section("Defaults") {
                Picker("Template", selection: $prefs.summaryTemplateID) {
                    ForEach(SummaryTemplate.builtIn) { Text($0.name).tag($0.id) }
                }
                Picker("Summary language", selection: $prefs.summaryLanguage) {
                    Text("Same as the meeting").tag(SpokenLanguage.autoCode)
                    Divider()
                    ForEach(SpokenLanguage.common) { Text($0.name).tag($0.code) }
                }
                Toggle("Summarise automatically after each meeting", isOn: $prefs.autoSummarize)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: loadKey)
        .onChange(of: preferences.summaryProvider) {
            loadKey()
            testResult = nil
        }
    }

    // MARK: Per-provider settings

    @ViewBuilder
    private var providerSettings: some View {
        @Bindable var prefs = preferences
        switch preferences.summaryProvider {
        case .appleIntelligence:
            if let reason = AppleIntelligenceProvider.unavailableReason {
                Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                Label("Ready — runs entirely on this Mac.", systemImage: "checkmark.circle").foregroundStyle(.green)
            }
            Text("Apple's on-device model has a small context, so long meetings are summarised in parts and combined. For long or complex meetings, a bigger model gives better results.")
                .font(.caption).foregroundStyle(.secondary)

        case .ollama:
            TextField("Address", text: $prefs.ollamaBaseURL)
            HStack {
                TextField("Model", text: $prefs.ollamaModel, prompt: Text("e.g. qwen3:14b"))
                Menu("Installed") {
                    if ollamaModels.isEmpty { Text("No models found") }
                    ForEach(ollamaModels, id: \.self) { name in
                        Button(name) { preferences.ollamaModel = name }
                    }
                }
                .fixedSize()
                .task { await loadOllamaModels() }
            }
            Text("Install Ollama from ollama.com, then e.g. `ollama pull qwen3:14b`.")
                .font(.caption).foregroundStyle(.secondary)

        case .openAICompatible:
            TextField("Base URL", text: $prefs.openAIBaseURL, prompt: Text("http://localhost:1234/v1"))
            TextField("Model", text: $prefs.openAIModel)
            apiKeyField(prompt: "Optional for local servers")
            Text("Works with LM Studio, OpenAI, Groq, OpenRouter, Azure and company gateways that speak the OpenAI chat API.")
                .font(.caption).foregroundStyle(.secondary)

        case .claude:
            TextField("Model", text: $prefs.claudeModel, prompt: Text(ClaudeProvider.defaultModel))
            apiKeyField(prompt: "sk-ant-…")
            Text("Get an API key at platform.claude.com. Claude's large context fits even multi-hour meetings in one request.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func apiKeyField(prompt: String) -> some View {
        HStack {
            SecureField("API key", text: $apiKey, prompt: Text(prompt))
                .onChange(of: apiKey) { apiKeySaved = false }
            Button(apiKeySaved ? "Saved" : "Save") {
                Keychain.set(apiKey, for: preferences.summaryProvider.keychainAccount)
                apiKeySaved = true
            }
            .disabled(apiKeySaved)
        }
    }

    private var privacyNote: String {
        switch preferences.summaryProvider.sendsTranscriptOffDevice {
        case false?: return "Summaries are written on this Mac. Nothing leaves your computer."
        case true?:  return "The transcript text is sent to Anthropic to write the summary. Audio never leaves your Mac."
        case nil:    return "The transcript text is sent to this endpoint. If it's not on your Mac or network, it leaves your computer. Audio never does."
        }
    }

    // MARK: Actions

    private func loadKey() {
        apiKey = Keychain.string(for: preferences.summaryProvider.keychainAccount) ?? ""
        apiKeySaved = !apiKey.isEmpty
    }

    private func loadOllamaModels() async {
        guard let url = URL(string: preferences.ollamaBaseURL) else { return }
        ollamaModels = (try? await OllamaProvider.installedModels(baseURL: url)) ?? []
    }

    private func test() {
        if !apiKeySaved, !apiKey.isEmpty {
            Keychain.set(apiKey, for: preferences.summaryProvider.keychainAccount)
            apiKeySaved = true
        }
        isTesting = true
        testResult = nil
        Task {
            defer { isTesting = false }
            do {
                let provider = try preferences.makeSummaryProvider()
                let reply = try await provider.complete(system: "Answer in one short sentence.",
                                                        prompt: "Say hello and name the language model you are.")
                testResult = "✓ " + reply
            } catch {
                testResult = "✗ " + error.localizedDescription
            }
        }
    }
}
