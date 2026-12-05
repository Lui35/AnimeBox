import SwiftUI

struct PlaybackSourceSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var manifest = ""
    @State private var configured = SourceCredentials.load() != nil
    @State private var saving = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ZStack {
                CloudBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        SectionHeading(title: "AIOStreams + TorBox", subtitle: "Your own playback sources")
                        Text("In your AIOStreams account, enable TorBox and copy the configured install link. Paste it below to connect this app.")
                            .foregroundStyle(CloudTheme.muted)
                        SecureField("Configured manifest URL", text: $manifest)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            .padding(16).cloudPanel().accessibilityLabel("AIOStreams manifest URL")
                        Text(configured ? "A source link is saved in this app’s Keychain." : "The full install link is private and is saved only in this app’s Keychain.")
                            .font(.caption).foregroundStyle(CloudTheme.muted)
                        if let error { Text(error).foregroundStyle(.orange) }
                        Button {
                            saving = true; error = nil
                            Task {
                                defer { saving = false }
                                do {
                                    try await AIOStreamsClient().validateManifest(manifest)
                                    try SourceCredentials.save(manifest)
                                    configured = true; manifest = ""; dismiss()
                                } catch { self.error = "Could not verify the manifest. Check the complete install link and your connection." }
                            }
                        } label: { if saving { ProgressView() } else { Text("Verify and save") } }
                        .buttonStyle(PrimaryCapsuleStyle()).disabled(manifest.isEmpty || saving)
                        if configured {
                            Button("Remove source connection", role: .destructive) { SourceCredentials.delete(); configured = false }
                                .frame(minHeight: 44)
                        }
                        Text("Choose MP4 or HLS sources compatible with iOS. Audio and subtitle availability depends on the selected release. Enable TorBox in AIOStreams before resolving an episode.")
                            .font(.footnote).foregroundStyle(CloudTheme.muted)
                    }.padding(20)
                }
            }.navigationTitle("Playback sources")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}
