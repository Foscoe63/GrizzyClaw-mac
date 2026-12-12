import AppKit
import GrizzyClawCore
import SwiftUI

/// Preferences → Google: Client ID/Secret (Keychain) and sign-in for Gmail + Calendar agent tools.
public struct GooglePreferencesView: View {
    @State private var clientId = GoogleWorkspaceClient.clientId ?? ""
    @State private var clientSecret = GoogleWorkspaceClient.clientSecret ?? ""
    @State private var credential = GoogleWorkspaceClient.storedCredential()
    @State private var busy = false
    @State private var message: String?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Gmail and Google Calendar").font(.title2.bold())
                Text("Agents get gmail_* and calendar_* tools once you sign in. Sending mail and changing events always asks for approval. Credentials are stored in the Keychain.")
                    .foregroundStyle(.secondary)

                GroupBox("Setup") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(GoogleOAuth.setupGuide.enumerated()), id: \.offset) { i, step in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(i + 1). \(step.title)").font(.headline)
                                Text(step.body).font(.callout).foregroundStyle(.secondary)
                                if let t = step.linkTitle, let u = step.linkURL { Link(t, destination: u) }
                            }
                        }
                        HStack {
                            Text("Redirect URI:").font(.callout)
                            Text(GoogleOAuth.loopbackRedirectURI).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(GoogleOAuth.loopbackRedirectURI, forType: .string)
                            }
                        }
                    }.padding(6)
                }

                GroupBox("Credentials") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Client ID", text: $clientId)
                        SecureField("Client secret", text: $clientSecret)
                        HStack {
                            Button("Save credentials") { saveCreds() }
                            if credential == nil {
                                Button("Sign in with Google") { signIn() }
                                    .disabled(busy || clientId.isEmpty || clientSecret.isEmpty)
                            } else {
                                Text("Connected" + (credential?.email.map { " as \($0)" } ?? "")).foregroundStyle(.green)
                                Button("Sign out") { signOut() }.disabled(busy)
                            }
                            if busy { ProgressView().controlSize(.small) }
                        }
                        if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                    }.padding(6)
                }
            }
            .padding()
        }
    }

    @discardableResult
    private func saveCreds() -> Bool {
        let idOK = GrizzyClawKeychain.setString(clientId, for: .googleOAuthClientId)
        let secretOK = GrizzyClawKeychain.setString(clientSecret, for: .googleOAuthClientSecret)
        guard idOK, secretOK else {
            message = "Could not save the Client ID/Secret to the Keychain."
            return false
        }
        message = "Saved to Keychain."
        return true
    }

    private func signIn() {
        guard saveCreds() else { return }
        busy = true
        message = "Complete sign-in in your browser…"
        Task {
            do {
                let oauth = GoogleOAuthClient(openURL: { url in
                    Task { @MainActor in NSWorkspace.shared.open(url) }
                })
                credential = try await GoogleWorkspaceClient.signIn(oauth: oauth)
                message = "Connected."
            } catch {
                message = error.localizedDescription
            }
            busy = false
        }
    }

    private func signOut() {
        busy = true
        Task {
            await GoogleWorkspaceClient.signOut()
            credential = nil
            message = "Signed out."
            busy = false
        }
    }
}
