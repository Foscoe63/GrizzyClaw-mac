import GrizzyClawCore
import SwiftUI

struct SkillEditorMainView: View {
    var fg: Color
    var secondary: Color
    var card: Color
    var border: Color

    @State private var skills: [SkillDocument] = []
    @State private var selectedId: String?
    @State private var draft = SkillDocument(id: "new-skill")
    @State private var info = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("In-app skill editor")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(fg)
            Text("SKILL.md files under ~/.grizzyclaw/skills/. Bump version when you publish an update.")
                .font(.system(size: 12))
                .foregroundStyle(secondary)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("New") { newSkill() }
                        Button("Reload") { reload() }
                    }
                    List(skills, selection: $selectedId) { skill in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(skill.displayName).foregroundStyle(fg)
                            Text("v\(skill.version)").font(.caption2).foregroundStyle(secondary)
                        }
                        .tag(skill.id)
                    }
                    .frame(minHeight: 140)
                }
                .frame(minWidth: 180, maxWidth: 220)

                VStack(alignment: .leading, spacing: 8) {
                    TextField("Skill id", text: $draft.id)
                    TextField("Name", text: $draft.name)
                    TextField("Description", text: $draft.description)
                    HStack {
                        TextField("Version", text: $draft.version)
                        Button("Bump") { draft.version = SkillEditorStore.bumpVersion(draft.version) }
                    }
                    TextEditor(text: $draft.markdown)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 160)
                    HStack {
                        Button("Save") { save() }
                        Button("Delete", role: .destructive) { deleteSelected() }
                        Spacer()
                    }
                    if !info.isEmpty {
                        Text(info).font(.caption).foregroundStyle(secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border, lineWidth: 1))
        .onAppear { reload() }
        .onChange(of: selectedId) { _, new in
            guard let new else { return }
            if let doc = skills.first(where: { $0.id == new }) {
                draft = doc
            }
        }
    }

    private func reload() {
        do {
            skills = try SkillEditorStore.list()
            info = "\(skills.count) local skill(s)."
            if selectedId == nil, let first = skills.first {
                selectedId = first.id
                draft = first
            }
        } catch {
            info = error.localizedDescription
        }
    }

    private func newSkill() {
        draft = SkillDocument(id: "new-skill", name: "New skill", markdown: SkillEditorStore.defaultTemplate(id: "new-skill"))
        selectedId = nil
    }

    private func save() {
        do {
            try SkillEditorStore.save(draft)
            reload()
            selectedId = draft.id
            info = "Saved \(draft.id)."
        } catch {
            info = error.localizedDescription
        }
    }

    private func deleteSelected() {
        let id = selectedId ?? draft.id
        do {
            try SkillEditorStore.delete(id: id)
            selectedId = nil
            reload()
            info = "Deleted \(id)."
        } catch {
            info = error.localizedDescription
        }
    }
}

struct SkillMarketplaceRatingsView: View {
    var fg: Color
    var secondary: Color
    var card: Color
    var border: Color
    var marketplacePath: String = ""
    var marketplaceURL: Binding<String> = .constant("")

    @State private var entries: [SkillMarketplaceEntry] = []
    @State private var info = ""
    @State private var remoteBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Marketplace")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(fg)
            Text("Remote catalog (JSON or marketplace API). Sign in with a token to publish ratings and installs. Bundles download into the app skills folder.")
                .font(.system(size: 12))
                .foregroundStyle(secondary)
            TextField("https://…/skill_marketplace.json", text: marketplaceURL)
            SecureField("Marketplace token (optional)", text: Binding(
                get: { GrizzyClawKeychain.string(for: .skillMarketplaceToken) ?? "" },
                set: { GrizzyClawKeychain.setString($0, for: .skillMarketplaceToken) }
            ))
            HStack {
                Button(remoteBusy ? "Refreshing…" : "Refresh catalog") {
                    Task { await reload(includingRemote: true) }
                }
                .disabled(remoteBusy)
            }
            ForEach(entries) { entry in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).foregroundStyle(fg)
                        Text(entry.description).font(.caption).foregroundStyle(secondary).lineLimit(2)
                    }
                    Spacer()
                    Text(String(format: "★ %.1f (%d)", entry.averageRating, entry.ratingCount))
                        .font(.caption)
                        .foregroundStyle(secondary)
                    Text("\(entry.installCount) installs")
                        .font(.caption)
                        .foregroundStyle(secondary)
                    Button("Install") { install(entry) }
                    Menu("Rate") {
                        ForEach(1...5, id: \.self) { stars in
                            Button("\(stars) star\(stars == 1 ? "" : "s")") { rate(entry, stars: stars) }
                        }
                    }
                }
            }
            if !info.isEmpty {
                Text(info).font(.caption).foregroundStyle(secondary)
            }
        }
        .padding(16)
        .background(card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border, lineWidth: 1))
        .onAppear { Task { await reload(includingRemote: true) } }
    }

    private func reload(includingRemote: Bool) async {
        remoteBusy = includingRemote && !marketplaceURL.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        defer { remoteBusy = false }
        do {
            var local = try SkillMarketplaceLoader.load(skillMarketplacePathFromConfig: marketplacePath)
            if includingRemote {
                let remoteURL = marketplaceURL.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !remoteURL.isEmpty {
                    let token = GrizzyClawKeychain.string(for: .skillMarketplaceToken)
                    let remote = try await SkillMarketplaceLoader.fetchRemote(urlString: remoteURL, token: token)
                    local = SkillMarketplaceLoader.merge(local: local, remote: remote)
                }
            }
            await MainActor.run {
                entries = local
                info = ""
            }
        } catch {
            await MainActor.run { info = error.localizedDescription }
        }
    }

    private func install(_ entry: SkillMarketplaceEntry) {
        Task {
            let token = GrizzyClawKeychain.string(for: .skillMarketplaceToken)
            let base = marketplaceURL.wrappedValue
            do {
                if !entry.downloadURL.isEmpty {
                    _ = try await SkillMarketplaceClient.installBundle(entry: entry)
                    info = "Installed \(entry.name) into the skills folder."
                } else {
                    _ = try SkillMarketplaceStatsStore.recordInstall(skillId: entry.id)
                    info = "Recorded install for \(entry.name)."
                }
                if !base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? await SkillMarketplaceClient.submitInstall(baseURL: base, skillId: entry.id, token: token)
                }
                await reload(includingRemote: false)
            } catch {
                info = error.localizedDescription
            }
        }
    }

    private func rate(_ entry: SkillMarketplaceEntry, stars: Int) {
        Task {
            do {
                _ = try SkillMarketplaceStatsStore.rate(skillId: entry.id, stars: stars)
                let base = marketplaceURL.wrappedValue
                let token = GrizzyClawKeychain.string(for: .skillMarketplaceToken)
                if !base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? await SkillMarketplaceClient.submitRating(baseURL: base, skillId: entry.id, stars: stars, token: token)
                }
                await reload(includingRemote: false)
            } catch {
                info = error.localizedDescription
            }
        }
    }
}
