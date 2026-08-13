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

    @State private var entries: [SkillMarketplaceEntry] = []
    @State private var info = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Marketplace ratings")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(fg)
            Text("Local install counts and star ratings (stored in ~/.grizzyclaw/skill_marketplace_stats.json).")
                .font(.system(size: 12))
                .foregroundStyle(secondary)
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
        .onAppear { reload() }
    }

    private func reload() {
        do {
            entries = try SkillMarketplaceLoader.load(skillMarketplacePathFromConfig: "")
            info = ""
        } catch {
            info = error.localizedDescription
        }
    }

    private func install(_ entry: SkillMarketplaceEntry) {
        do {
            _ = try SkillMarketplaceStatsStore.recordInstall(skillId: entry.id)
            reload()
            info = "Recorded install for \(entry.name)."
        } catch {
            info = error.localizedDescription
        }
    }

    private func rate(_ entry: SkillMarketplaceEntry, stars: Int) {
        do {
            _ = try SkillMarketplaceStatsStore.rate(skillId: entry.id, stars: stars)
            reload()
        } catch {
            info = error.localizedDescription
        }
    }
}
