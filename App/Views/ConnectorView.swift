import SwiftUI

struct ConnectorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var store
    @Environment(AppleWorkoutService.self) private var apple
    @Environment(ConnectorSync.self) private var connector
    @State private var server = ConnectorSync.defaultURL
    @State private var setupKey = ""
    @State private var choosingSetup = false
    @State private var confirmDisconnect = false
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Label("Your assistant. Your workouts.", systemImage: "sparkles").font(.headline)
                        Text("Ask ChatGPT or Claude to build a workout and choose a date. Your iPhone brings it into Apple Workout.").foregroundStyle(.secondary)
                    }
                    if !connector.connected {
                        Section("Connect this iPhone") {
                            Button("Open connection setup file") { choosingSetup = true }
                            TextField("Server address", text: $server).textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("Server setup key", text: $setupKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button("Connect iPhone") { Task { await connector.connect(server: server, setupKey: setupKey, store: store); setupKey = "" } }.disabled(connector.busy || setupKey.isEmpty)
                            Text("Use the setup key supplied by the person hosting your connector.").font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        Section("Connect ChatGPT or Claude") {
                            Text("Add this URL as a custom connector in your assistant’s settings. Setup and availability depend on your assistant and account.").font(.subheadline)
                            Text(connector.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/mcp").font(.footnote.monospaced()).textSelection(.enabled)
                            Button("Copy connector URL") { UIPasteboard.general.string = connector.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/mcp" }
                            Button("Generate connection code") { Task { await connector.generateCode() } }.disabled(connector.busy)
                            if let code = connector.connectionCode, let expires = connector.codeExpires, expires > Date() {
                                Text("On the authorization page, allow workout access using this code.").font(.footnote)
                                Button("Copy connection code") { UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: code]], options: [.expirationDate: expires]) }
                                Text("Expires \(expires.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Section("Delivery") {
                            Button { Task { await apple.sync(store, requestPermission: true); await connector.sync(store, apple: apple) } } label: { Label("Sync and allow Apple scheduling", systemImage: "arrow.triangle.2.circlepath") }.disabled(connector.busy || apple.busy)
                            if let date = connector.lastSync { Text("Last synced \(date.formatted(date: .omitted, time: .shortened))").font(.caption) }
                            Text("Sync runs while this app is open and periodically when iOS allows. Reopen the app to ensure new workouts arrive. Apple scheduling doesn’t confirm visibility on the watch.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if let receipts = store.state.connector?.receipts, !receipts.isEmpty {
                            Section("Recent changes") {
                                ForEach(Array(receipts.suffix(10).reversed()), id: \.commandID) { receipt in
                                    Text(receipt.message).font(.subheadline).foregroundStyle(receipt.status == "rejected" ? .red : .secondary)
                                }
                            }
                        }
                        Section { Button("Disconnect all assistants", role: .destructive) { confirmDisconnect = true } }
                    }
                    Section { if connector.busy { ProgressView() }; Text(connector.message).font(.footnote).foregroundStyle(.secondary) }
                }.listRowBackground(AppTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .navigationTitle("Connect AI")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("dismissConnectorSettings") } }
            .onAppear { loadDraft() }
            .onChange(of: connector.setupDraft?.enrollmentKey) { _, _ in loadDraft() }
            .fileImporter(isPresented: $choosingSetup, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get(); let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 10000 else { throw AppError.message("Setup file is too large.") }
                    connector.setupDraft = try JSONDecoder().decode(ConnectorSetup.self, from: Data(contentsOf: url)); loadDraft()
                } catch { connector.message = error.localizedDescription }
            }
            .confirmationDialog("Revoke assistant access and clear server workouts? Saved workouts on this iPhone stay.", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { Task { await connector.disconnect(store: store) } }
            }
        }
    }
    private func loadDraft() {
        guard let setup = connector.setupDraft else { return }
        server = setup.serverURL; setupKey = setup.enrollmentKey; connector.setupDraft = nil
    }
}

/// Optional external assistant setup.
struct AIConnectionView: View {
    @Environment(ConnectorSync.self) private var connector
    @Environment(LibraryStore.self) private var store
    @Environment(AppleWorkoutService.self) private var apple
    @Environment(\.dismiss) private var dismiss
    @State private var showingConnection = false
    private func connectionAction() { showingConnection = true }
    @State private var manualSetup = false
    @State private var pendingAssistant: WorkoutAssistant?
    @State private var assistantSetup: WorkoutAssistant?
    @State private var notice: String?
    private var endpoint: String { connector.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/mcp" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").font(.title3).foregroundStyle(AppTheme.accent)
                                .frame(width: 42, height: 42).background(AppTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                            Text("Create with your assistant").font(.title2.weight(.semibold))
                        }
                        Text("Experimental: connect an external AI assistant to your workout library and schedule. Requires a private setup key from the server operator; not included with Pro.").font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
                    }
                    VStack(spacing: 12) {
                        assistantButton(.claude)
                        assistantButton(.chatGPT)
                    }
                    if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("assistantNotice") }
                    if connector.connected {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("This iPhone is connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.subheadline.weight(.semibold))
                            if let code = connector.connectionCode, let expires = connector.codeExpires, expires > Date() {
                                Button("Copy approval code") { UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: code]], options: [.expirationDate: expires]) }
                                Text("Use this code when your assistant asks for workout access.").font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Sync workouts") { Task { await apple.sync(store, requestPermission: true); await connector.sync(store, apple: apple) } }.disabled(connector.busy || apple.busy)
                            Text(connector.message).font(.footnote).foregroundStyle(.secondary)
                            Button("Connection settings", action: connectionAction).font(.subheadline)
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Try asking").font(.subheadline.weight(.semibold))
                            Text("“Create a 1,500-yard swim for tomorrow and schedule it.”").font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Have a private setup key? Connect this iPhone first. MCP access is optional and is not included with Pro.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Divider()
                    DisclosureGroup("Set up MCP yourself (optional)", isExpanded: $manualSetup) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Use this address with any assistant that supports remote MCP connectors.").font(.subheadline).foregroundStyle(.secondary)
                            Text(endpoint).font(.footnote.monospaced()).textSelection(.enabled).accessibilityIdentifier("manualMCPURL")
                            Button("Copy MCP URL") { UIPasteboard.general.string = endpoint }
                            Text("Claude: add a custom web connector, choose sign-in and automatic OAuth registration. ChatGPT: add a custom MCP server in Plugins and choose OAuth with dynamic registration.").font(.footnote).foregroundStyle(.secondary)
                            Button(connector.connected ? "Approval and connection settings" : "Connect this iPhone", action: connectionAction)
                            Text("Approve access using a fresh code from this app. Reopen the app to ensure new workouts sync.").font(.footnote).foregroundStyle(.secondary)
                        }.padding(.top, 14)
                    }.font(.subheadline.weight(.semibold))
                }.padding(24).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            }.background(AppTheme.background)
            .navigationTitle("MCP connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("dismissMCPConnection") } }
            .sheet(isPresented: $showingConnection) { ConnectorView() }
            .onChange(of: connector.connected) { _, connected in
                if connected, let assistant = pendingAssistant {
                    pendingAssistant = nil
                    notice = "This iPhone is ready. Close connection settings, then tap Connect \(assistant.title) to finish."
                }
            }
            .sheet(item: $assistantSetup) { assistant in AssistantSetupSheet(assistant: assistant) }
        }
    }
    private func assistantButton(_ assistant: WorkoutAssistant) -> some View {
        Button {
            if connector.connected { Task { await start(assistant) } }
            else { pendingAssistant = assistant; connectionAction() }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: assistant == .claude ? "sparkle" : "bubble.left.and.bubble.right").font(.title2).frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connect \(assistant.title)").font(.headline)
                    Text("Guided setup in your browser").font(.caption).opacity(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold))
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(assistant == .claude ? AppTheme.onAccent : Color.primary)
                .background(assistant == .claude ? AppTheme.accent : AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain).disabled(connector.busy).accessibilityIdentifier(assistant == .claude ? "connectClaude" : "connectChatGPT")
    }
    private func start(_ assistant: WorkoutAssistant) async {
        // Present visible instructions immediately; provider sites open in the regular browser.
        assistantSetup = assistant
    }

}

enum WorkoutAssistant: String, Identifiable {
    case claude, chatGPT
    var id: String { rawValue }
    var title: String { self == .claude ? "Claude" : "ChatGPT" }
    func setupURL(serverURL: String) -> URL {
        if self == .chatGPT { return URL(string: "https://chatgpt.com/plugins")! }
        var components = URLComponents(string: "https://claude.ai/customize/connectors")!
        components.queryItems = [URLQueryItem(name: "modal", value: "add-custom-connector"), URLQueryItem(name: "connectorName", value: "Watch Workout Pro"), URLQueryItem(name: "connectorUrl", value: serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/mcp")]
        return components.url!
    }
}
private struct AssistantSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(ConnectorSync.self) private var connector
    let assistant: WorkoutAssistant
    @State private var copiedURL = false
    @State private var copiedCode = false
    @State private var openFailed = false
    private var endpoint: String { connector.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/mcp" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Finish setup in a browser").font(.title2.weight(.semibold))
                    Text("Sign in to your \(assistant.title) account, then add Watch Workout Pro. You can do this on your iPhone or Mac.").font(.subheadline).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1. Copy the connector address").font(.headline)
                        Text(endpoint).font(.footnote.monospaced()).textSelection(.enabled)
                        Button(copiedURL ? "Connector address copied" : "Copy connector address") {
                            UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: endpoint]], options: [.expirationDate: Date().addingTimeInterval(10 * 60)])
                            copiedURL = true
                        }.buttonStyle(WorkoutActionButtonStyle()).accessibilityIdentifier("copyAssistantEndpoint")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("2. Add it to \(assistant.title)").font(.headline)
                        if assistant == .claude {
                            Text("In Customize → Connectors, choose Add → Add custom connector. Paste the address and name it Watch Workout Pro. Use sign-in and automatic OAuth registration.").font(.subheadline).foregroundStyle(.secondary)
                            Text("If Add custom connector is disabled, your account may have reached its custom-connector limit. Claude Free allows one. Keep your existing connector and use another account or ChatGPT for this connection.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text("In Plugins, choose Add → Add custom MCP server. Name it Watch Workout Pro and paste the address. Select OAuth; in Advanced OAuth settings, use Dynamic Client Registration (DCR). Then create and install the plugin.").font(.subheadline).foregroundStyle(.secondary)
                            Text("If your phone doesn’t show Add custom MCP server, finish this one-time setup in ChatGPT on your Mac.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("Open \(assistant.title) in browser") {
                            openFailed = false
                            openURL(assistant.setupURL(serverURL: connector.serverURL)) { accepted in openFailed = !accepted }
                        }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).accessibilityIdentifier("openAssistantBrowser")
                        ShareLink(item: assistant.setupURL(serverURL: connector.serverURL)) { Label("Send setup link to my Mac", systemImage: "square.and.arrow.up") }.font(.subheadline)
                        if openFailed { Text("Couldn’t open your browser. Send the setup link to your Mac, or open your assistant’s connector settings directly.").font(.footnote).foregroundStyle(.red) }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("3. Approve workout access").font(.headline)
                        Text("When the Watch Workout Pro authorization page asks for a code, generate one here and paste it there. Codes expire after five minutes.").font(.subheadline).foregroundStyle(.secondary)
                        Button("Generate approval code") { Task { await connector.generateCode(); copiedCode = false } }.disabled(connector.busy)
                        if let code = connector.connectionCode, let expires = connector.codeExpires, expires > Date() {
                            Button(copiedCode ? "Approval code copied" : "Copy approval code") {
                                // Universal Clipboard lets the owner finish authorization on their Mac.
                                UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: code]], options: [.expirationDate: expires])
                                copiedCode = true
                            }.buttonStyle(WorkoutActionButtonStyle()).accessibilityIdentifier("copyAssistantApproval")
                            DisclosureGroup("Show code") { Text(code).font(.footnote.monospaced()).textSelection(.enabled) }
                        }
                        if connector.busy { ProgressView() }
                        Text(connector.message).font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(24).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            }.background(AppTheme.background)
            .navigationTitle("Connect \(assistant.title)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("dismissAssistantSetup") } }
        }
    }
}
