import AppKit
import GrizzyClawAgent
import GrizzyClawCore
import SwiftUI
import UserNotifications

/// Parity with Python `SchedulerDialog` (`grizzyclaw/gui/scheduler_dialog.py`): `scheduled_tasks.json`, cron presets, MCP post-action, timeout in config.yaml.
public struct SchedulerMainView: View {
    @ObservedObject var scheduledTasksStore: ScheduledTasksStore
    @ObservedObject var workspaceStore: WorkspaceStore
    @ObservedObject var configStore: ConfigStore
    var theme: String
    var openPreferencesWindow: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    @State private var statusText = "Loading..."
    @State private var lastRunBanner: String?
    @State private var runTimeoutSeconds: Int = 300
    @State private var selectedTaskId: String?
    @State private var lastSelectedTaskId: String?

    @State private var nameField = ""
    @State private var cronField = ""
    @State private var messageField = ""
    @State private var workspaceField = ""
    @State private var cronPresetIndex = 0
    @State private var mcpServerField = ""
    @State private var mcpToolField = ""
    @State private var mcpArgsText = ""

    @State private var mcpServers: [String] = []
    @State private var mcpToolsForServer: [String] = []
    @State private var mcpDiscoveryMap: [String: [MCPToolDescriptor]] = [:]

    @State private var infoAlertTitle = ""
    @State private var infoAlertMessage = ""
    @State private var showInfoAlert = false
    @State private var confirmDeleteTaskId: String?
    @State private var runNowBusy = false

    private static let cronPresets: [(label: String, cron: String)] = [
        ("Custom", ""),
        ("Every minute (*/1 * * * *)", "*/1 * * * *"),
        ("Every 5 minutes (*/5 * * * *)", "*/5 * * * *"),
        ("Every 30 minutes (*/30 * * * *)", "*/30 * * * *"),
        ("Every hour (0 * * * *)", "0 * * * *"),
        ("Every 2 hours (0 */2 * * *)", "0 */2 * * *"),
        ("Daily at 9 AM (0 9 * * *)", "0 9 * * *"),
        ("Daily at noon (0 12 * * *)", "0 12 * * *"),
        ("Daily at 6 PM (0 18 * * *)", "0 18 * * *"),
        ("Weekly Monday 9 AM (0 9 * * 1)", "0 9 * * 1"),
        ("Monthly 1st at midnight (0 0 1 * *)", "0 0 1 * *"),
    ]

    private var isDark: Bool {
        AppearanceTheme.isEffectivelyDark(theme: theme, colorScheme: colorScheme)
    }

    private var palette: (fg: Color, summaryBg: Color, border: Color, accent: Color) {
        if isDark {
            return (
                Color.white,
                Color(red: 0.18, green: 0.18, blue: 0.18),
                Color(red: 0.23, green: 0.23, blue: 0.24),
                Color(red: 0.04, green: 0.52, blue: 1.0)
            )
        }
        return (
            Color(red: 0.11, green: 0.11, blue: 0.12),
            Color(red: 0.96, green: 0.97, blue: 0.98),
            Color(red: 0.90, green: 0.90, blue: 0.92),
            Color(red: 0, green: 0.48, blue: 1)
        )
    }

    public init(
        scheduledTasksStore: ScheduledTasksStore,
        workspaceStore: WorkspaceStore,
        configStore: ConfigStore,
        theme: String,
        openPreferencesWindow: @escaping () -> Void = {}
    ) {
        self.scheduledTasksStore = scheduledTasksStore
        self.workspaceStore = workspaceStore
        self.configStore = configStore
        self.theme = theme
        self.openPreferencesWindow = openPreferencesWindow
    }

    public var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                formContent(p)
                    .padding(20)
            }
            Divider()
            buttonRow()
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .onAppear {
            // Defer store I/O until after the first constraint pass. Reloading during
            // layout + List/TextEditor inside ScrollView crashed AppKit
            // (`_postWindowNeedsUpdateConstraints` → `_crashOnException`).
            DispatchQueue.main.async {
                workspaceStore.reload()
                scheduledTasksStore.reload()
                scheduledTasksStore.syncRuntimeScheduleState()
                runTimeoutSeconds = max(0, min(3600, configStore.snapshot.scheduledTaskRunTimeoutSeconds))
                refreshStatus()
                loadMcpChoices()
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .grizzyClawScheduledTasksDidChange)) { _ in
            scheduledTasksStore.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .grizzyClawScheduledTaskDidRun)) { note in
            let taskName = (note.userInfo?["task_name"] as? String) ?? "Scheduled task"
            let statusRaw = (note.userInfo?["status"] as? String) ?? "unknown"
            let statusLabel = statusRaw == "ok" ? "OK" : statusRaw.uppercased()
            let timeLabel = formatRunTime(isoNow())
            lastRunBanner = "Last cron: \(taskName) — \(statusLabel) at \(timeLabel)"
            if NSApplication.shared.isHidden || !NSApplication.shared.isActive {
                let content = UNMutableNotificationContent()
                content.title = "Scheduled task finished"
                content.body = "\(taskName): \(statusLabel)"
                let request = UNNotificationRequest(
                    identifier: "grizzy.scheduled.\(note.userInfo?["task_id"] as? String ?? UUID().uuidString).\(timeLabel)",
                    content: content,
                    trigger: nil
                )
                UNUserNotificationCenter.current().add(request)
            }
        }
        .onChange(of: scheduledTasksStore.tasks) { _, _ in
            refreshStatus()
        }
        .onChange(of: scheduledTasksStore.disabledTaskIds) { _, _ in
            refreshStatus()
        }
        .onChange(of: selectedTaskId) { _, new in
            applySelection(taskId: new)
        }
        .alert(infoAlertTitle, isPresented: $showInfoAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(infoAlertMessage)
        }
        .confirmationDialog(
            "Delete this scheduled task?",
            isPresented: Binding(
                get: { confirmDeleteTaskId != nil },
                set: { if !$0 { confirmDeleteTaskId = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = confirmDeleteTaskId {
                    deleteTask(id: id)
                }
                confirmDeleteTaskId = nil
            }
            Button("Cancel", role: .cancel) {
                confirmDeleteTaskId = nil
            }
        }
    }

    @ViewBuilder
    private func formContent(_ p: (fg: Color, summaryBg: Color, border: Color, accent: Color)) -> some View {
        VStack(alignment: .leading, spacing: 16) {
                Text("Scheduled Tasks")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(p.fg)

                Text(statusText)
                    .font(.system(size: 14))
                    .foregroundStyle(p.fg)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.summaryBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                if scheduledTasksStore.loadError != nil || scheduledTasksStore.saveError != nil {
                    GrizzyClawStoreErrorBanner(
                        loadError: scheduledTasksStore.loadError,
                        saveError: scheduledTasksStore.saveError
                    )
                }

                if let lastRunBanner {
                    Text(lastRunBanner)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(p.fg)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.summaryBg.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Text(
                    "Scheduled tasks run only while GrizzyClaw is open (no launchd/SMAppService yet). "
                        + "See README → Scheduled tasks."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                GroupBox("Scheduler settings") {
                    HStack {
                        Text("Run timeout:")
                        Stepper(value: $runTimeoutSeconds, in: 0...3600, step: 1) {
                            Text("\(runTimeoutSeconds) s")
                        }
                        .help("Hard timeout for a single scheduled task run. 0 disables the timeout (not recommended).")
                        Spacer()
                        Button("💾 Save scheduler settings") {
                            saveSchedulerSettings()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                GroupBox {
                    Group {
                        if scheduledTasksStore.tasks.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("No scheduled tasks yet.")
                                    .font(.headline)
                                Text(
                                    "Enable grizzyclaw.create_scheduled_task, grizzyclaw.delete_scheduled_task, and grizzyclaw.list_scheduled_tasks "
                                        + "in Workspace → Tools and the Chat Tools menu, then ask the agent to create tasks."
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                Button("Open Tools preferences…") {
                                    openPreferencesWindow()
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(scheduledTasksStore.tasks) { task in
                                    let selected = selectedTaskId == task.taskId
                                    Text(taskListLine(task: task))
                                        .font(.system(size: 13))
                                        .foregroundStyle(p.fg)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(selected ? p.accent.opacity(0.22) : Color.clear)
                                        )
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            selectedTaskId = task.taskId
                                        }
                                }
                            }
                            .padding(4)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(p.border, lineWidth: 1)
                    )
                } label: {
                    Text("Tasks")
                }

                GroupBox {
                    LabeledContent("Task Name:") {
                        TextField("e.g., Daily Email Check", text: $nameField)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Workspace:") {
                        Picker("", selection: $workspaceField) {
                            Text("Active workspace (default)").tag("")
                            if let workspaces = workspaceStore.index?.workspaces {
                                ForEach(workspaces) { ws in
                                    Text("\(ws.icon ?? "🤖") \(ws.name)").tag(ws.id)
                                }
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    LabeledContent("Schedule:") {
                        HStack {
                            Picker("", selection: $cronPresetIndex) {
                                ForEach(Self.cronPresets.indices, id: \.self) { i in
                                    Text(Self.cronPresets[i].label).tag(i)
                                }
                            }
                            .labelsHidden()
                            .frame(minWidth: 220)
                            .onChange(of: cronPresetIndex) { _, new in
                                if new > 0, new < Self.cronPresets.count {
                                    cronField = Self.cronPresets[new].cron
                                }
                            }
                            TextField("* * * * * (min hour day month weekday)", text: $cronField)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: cronField) { _, new in
                                    let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if let idx = Self.cronPresets.firstIndex(where: { $0.cron == trimmed }), idx > 0 {
                                        if cronPresetIndex != idx { cronPresetIndex = idx }
                                    } else {
                                        if cronPresetIndex != 0 { cronPresetIndex = 0 }
                                    }
                                }
                        }
                    }
                    LabeledContent("Message:") {
                        TextField("What should happen when this task runs?", text: $messageField, axis: .vertical)
                            .lineLimit(4...10)
                            .textFieldStyle(.roundedBorder)
                    }
                } label: {
                    HStack {
                        Text(selectedTaskId != nil ? "Edit Task (\(nameField.isEmpty ? "Selected" : nameField))" : "Create New Task")
                        Spacer()
                        if selectedTaskId != nil || !nameField.isEmpty || !messageField.isEmpty || !cronField.isEmpty {
                            Button("Clear / New Task") {
                                clearForm()
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(p.accent)
                        }
                    }
                }

                GroupBox("Post result to MCP tool (optional)") {
                    LabeledContent("MCP server:") {
                        HStack {
                            TextField("e.g. mcp-obsidian-advanced", text: $mcpServerField)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: mcpServerField) { _, _ in
                                    syncMcpToolsForServer()
                                }
                            if !mcpServers.isEmpty {
                                Menu("Pick…") {
                                    ForEach(mcpServers, id: \.self) { s in
                                        Button(s) {
                                            mcpServerField = s
                                            syncMcpToolsForServer()
                                        }
                                    }
                                }
                            }
                        }
                    }
                    LabeledContent("Tool name:") {
                        HStack {
                            TextField("e.g. obsidian_put_file", text: $mcpToolField)
                                .textFieldStyle(.roundedBorder)
                            if !mcpToolsForServer.isEmpty {
                                Menu("Pick…") {
                                    ForEach(mcpToolsForServer, id: \.self) { t in
                                        Button(t) { mcpToolField = t }
                                    }
                                }
                            }
                        }
                    }
                    LabeledContent("Arguments (JSON):") {
                        TextField("{ }", text: $mcpArgsText, axis: .vertical)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(3...8)
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Button("🧩 Insert args template") {
                            insertArgsTemplate()
                        }
                        .help("Insert a starter JSON template with {{result}}, {{task_name}}, {{message}}, {{date}} placeholders.")
                        Spacer()
                    }
                }
        }
    }

    @ViewBuilder
    private func buttonRow() -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("➕ Create Task") {
                    createTask()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .help("Create a new scheduled task from the form.")

                Button("💾 Save") {
                    saveSelectedTask()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(nsColor: .controlAccentColor))
                .help("Save the form. Creates a new task if none is selected.")

                Button("▶ Start") {
                    startSelected()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)

                Button("⏸ Stop") {
                    stopSelected()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Button("🔄 Refresh") {
                    scheduledTasksStore.reload()
                    scheduledTasksStore.syncRuntimeScheduleState()
                    refreshStatus()
                    reselect(taskId: lastSelectedTaskId)
                    presentInfo(title: "Refreshed", message: "Scheduled tasks and runtime status reloaded.")
                }

                Button(runNowBusy ? "▶ Running…" : "▶ Run now") {
                    runSelectedTaskNow()
                }
                .disabled(runNowBusy)
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .help("Run the selected task immediately. Saves the form first if nothing is selected.")

                Button("✏️ Edit") {
                    if let id = lastSelectedTaskId ?? selectedTaskId {
                        selectedTaskId = id
                    } else {
                        presentInfo(title: "No Selection", message: "Select a task first, then click Edit.")
                    }
                }

                Button("🗑️ Delete Selected") {
                    if let id = lastSelectedTaskId ?? selectedTaskId {
                        confirmDeleteTaskId = id
                    } else {
                        presentInfo(title: "No Selection", message: "Select a task first, then click Delete.")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refreshStatus() {
        let total = scheduledTasksStore.tasks.count
        let enabled = scheduledTasksStore.tasks.filter { scheduledTasksStore.isEnabled(taskId: $0.taskId) }.count
        statusText =
            "Total Tasks: \(total) | Enabled: \(enabled) | Execution: native Swift scheduler (app must be running)"
    }

    private func workspaceLabel(for task: ScheduledTaskRecord) -> String {
        guard let wid = task.workspaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !wid.isEmpty,
              let ws = workspaceStore.index?.workspaces.first(where: { $0.id == wid })
        else { return "active" }
        return ws.name
    }

    private func isoNow() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }

    private func formatRunTime(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        guard let date = f.date(from: iso) else { return iso }
        let display = DateFormatter()
        display.dateStyle = .none
        display.timeStyle = .short
        return display.string(from: date)
    }

    private func lastRunSummary(for taskId: String) -> String {
        guard let run = scheduledTasksStore.lastRuns[taskId] else { return "—" }
        let status = run.status == "ok" ? "OK" : run.status
        return "\(formatRunTime(run.finishedAt)) \(status)"
    }

    private func taskListLine(task: ScheduledTaskRecord) -> String {
        let on = scheduledTasksStore.isEnabled(taskId: task.taskId)
        let statusIcon = on ? "✅" : "❌"
        let nextStr: String
        let countdown: String
        if on, let next = CronNextRun.nextDate(cron: task.cron, from: Date()) {
            let local = DateFormatter()
            local.locale = .current
            local.timeZone = .current
            local.dateStyle = .short
            local.timeStyle = .short
            let tzLabel = TimeZone.current.abbreviation(for: next) ?? TimeZone.current.identifier
            nextStr = "\(local.string(from: next)) \(tzLabel)"
            let now = Date()
            let delta = next.timeIntervalSince(now)
            if delta > 0 {
                if delta < 60 {
                    countdown = " (next in <1 min)"
                } else if delta < 3600 {
                    countdown = " (next in \(Int(delta / 60)) min)"
                } else if delta < 86400 {
                    countdown = " (next in \(Int(delta / 3600)) h)"
                } else {
                    countdown = " (next in \(Int(delta / 86400)) d)"
                }
            } else {
                countdown = ""
            }
        } else {
            nextStr = "N/A"
            countdown = ""
        }
        let ws = workspaceLabel(for: task)
        let runs = lastRunSummary(for: task.taskId)
        return "\(statusIcon) \(task.name) | WS: \(ws) | Cron: \(task.cron) | Next: \(nextStr)\(countdown) | Runs: \(runs)"
    }

    private func applySelection(taskId: String?) {
        guard let taskId,
              let task = scheduledTasksStore.tasks.first(where: { $0.taskId == taskId })
        else {
            lastSelectedTaskId = nil
            return
        }
        lastSelectedTaskId = taskId
        nameField = task.name
        cronField = task.cron
        messageField = task.message
        workspaceField = task.workspaceId ?? ""
        if let pa = task.mcpPostAction {
            mcpServerField = pa.mcp
            mcpToolField = pa.tool
            mcpArgsText = encodeMcpArgs(pa.arguments)
        } else {
            mcpServerField = ""
            mcpToolField = ""
            mcpArgsText = ""
        }
        syncMcpToolsForServer()
        let cron = task.cron.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = Self.cronPresets.firstIndex(where: { $0.cron == cron }), idx > 0 {
            cronPresetIndex = idx
        } else {
            cronPresetIndex = 0
        }
    }

    private func encodeMcpArgs(_ args: [String: JSONValue]?) -> String {
        guard let args, !args.isEmpty else { return "" }
        do {
            let data = try JSONEncoder().encode(JSONValue.object(args))
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private func loadMcpChoices() {
        Task {
            let path = configStore.snapshot.mcpServersFile
            let result = try? await MCPToolsDiscovery.discover(mcpServersFile: path)
            let servers = (result?.servers.keys.sorted() ?? [])
            let map = result?.servers ?? [:]
            await MainActor.run {
                mcpDiscoveryMap = map
                mcpServers = servers
                syncMcpToolsForServer()
            }
        }
    }

    private func syncMcpToolsForServer() {
        let server = mcpServerField.trimmingCharacters(in: .whitespacesAndNewlines)
        if !server.isEmpty, let pairs = mcpDiscoveryMap[server] {
            mcpToolsForServer = pairs.map(\.name).sorted()
        } else {
            mcpToolsForServer = []
        }
    }

    private func insertArgsTemplate() {
        mcpArgsText = """
        {
          "filepath": "Scheduled/{{task_name}}.md",
          "content": "{{result}}"
        }
        """
    }

    private func clearForm() {
        selectedTaskId = nil
        lastSelectedTaskId = nil
        nameField = ""
        cronField = ""
        messageField = ""
        workspaceField = ""
        mcpServerField = ""
        mcpToolField = ""
        mcpArgsText = ""
        cronPresetIndex = 0
    }

    private func mcpPostActionFromForm() throws -> MCPPostActionRecord? {
        let m = mcpServerField.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = mcpToolField.trimmingCharacters(in: .whitespacesAndNewlines)
        if m.isEmpty && t.isEmpty { return nil }
        if !m.isEmpty && t.isEmpty {
            throw NSError(
                domain: "GrizzyClaw",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Please enter or pick an MCP tool name, or clear the MCP server field."]
            )
        }
        if m.isEmpty && !t.isEmpty {
            throw NSError(
                domain: "GrizzyClaw",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Please enter or pick an MCP server name, or clear the tool name field."]
            )
        }
        let raw = mcpArgsText.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return MCPPostActionRecord(mcp: m, tool: t, arguments: nil)
        }
        guard let data = raw.data(using: .utf8) else {
            throw NSError(domain: "GrizzyClaw", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 in MCP arguments"])
        }
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        guard case .object(let dict) = decoded else {
            throw NSError(domain: "GrizzyClaw", code: 2, userInfo: [NSLocalizedDescriptionKey: "Arguments must be a valid JSON object (e.g. {\"key\": \"value\"})"])
        }
        return MCPPostActionRecord(mcp: m, tool: t, arguments: dict)
    }

    private func saveSchedulerSettings() {
        if let err = configStore.saveScheduledTaskRunTimeout(seconds: runTimeoutSeconds) {
            infoAlertTitle = "Error"
            infoAlertMessage = err
            showInfoAlert = true
        } else {
            infoAlertTitle = "Saved"
            infoAlertMessage = "Scheduler settings saved."
            showInfoAlert = true
        }
    }

    private func validatedFormFields() -> (name: String, cron: String, message: String, workspaceId: String?)? {
        let name = nameField.trimmingCharacters(in: .whitespacesAndNewlines)
        let cron = cronField.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = messageField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            presentInfo(title: "Missing Name", message: "Please enter a task name.")
            return nil
        }
        guard !cron.isEmpty else {
            presentInfo(title: "Missing Schedule", message: "Please enter a cron expression or pick a schedule.")
            return nil
        }
        guard !message.isEmpty else {
            presentInfo(title: "Missing Message", message: "Please enter a task message.")
            return nil
        }
        let ws = workspaceField.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name, cron, message, ws.isEmpty ? nil : ws)
    }

    @discardableResult
    private func createTask(presentSuccess: Bool = true) -> ScheduledTaskRecord? {
        guard let fields = validatedFormFields() else { return nil }
        do {
            let mcp = try mcpPostActionFromForm()
            let created = try scheduledTasksStore.createTask(
                name: fields.name,
                cron: fields.cron,
                message: fields.message,
                mcpPostAction: mcp,
                workspaceId: fields.workspaceId
            )
            selectedTaskId = created.taskId
            lastSelectedTaskId = created.taskId
            if presentSuccess {
                presentInfo(title: "Task Created", message: "✅ Task created and saved to scheduled_tasks.json.")
            }
            return created
        } catch {
            presentInfo(title: "Error", message: error.localizedDescription)
            return nil
        }
    }

    private func saveSelectedTask() {
        if let id = selectedTaskId ?? lastSelectedTaskId {
            updateTask(id: id)
        } else {
            createTask()
        }
    }

    private func updateTask(id: String) {
        guard let fields = validatedFormFields() else { return }
        do {
            let mcp = try mcpPostActionFromForm()
            _ = try scheduledTasksStore.updateTask(
                taskId: id,
                name: fields.name,
                cron: fields.cron,
                message: fields.message,
                mcpPostAction: mcp,
                workspaceId: fields.workspaceId
            )
            selectedTaskId = id
            lastSelectedTaskId = id
            presentInfo(title: "Saved", message: "✅ Task updated.")
        } catch {
            presentInfo(title: "Error", message: error.localizedDescription)
        }
    }

    private func startSelected() {
        guard let id = lastSelectedTaskId ?? selectedTaskId else {
            presentInfo(title: "No Selection", message: "Select a task first, then click Start.")
            return
        }
        let taskName = scheduledTasksStore.tasks.first(where: { $0.taskId == id })?.name ?? "Task"
        scheduledTasksStore.setScheduleEnabled(taskId: id, enabled: true)
        refreshStatus()
        reselect(taskId: id)
        presentInfo(title: "Schedule Started", message: "▶ '\(taskName)' is now enabled and scheduled.")
    }

    private func stopSelected() {
        guard let id = lastSelectedTaskId ?? selectedTaskId else {
            presentInfo(title: "No Selection", message: "Select a task first, then click Stop.")
            return
        }
        let taskName = scheduledTasksStore.tasks.first(where: { $0.taskId == id })?.name ?? "Task"
        scheduledTasksStore.setScheduleEnabled(taskId: id, enabled: false)
        refreshStatus()
        reselect(taskId: id)
        presentInfo(title: "Schedule Paused", message: "⏸ '\(taskName)' is now paused (disabled from cron schedule).")
    }

    private func reselect(taskId: String?) {
        guard let taskId else { return }
        selectedTaskId = taskId
    }

    private func deleteTask(id: String) {
        do {
            try scheduledTasksStore.deleteTask(taskId: id)
            if selectedTaskId == id || lastSelectedTaskId == id {
                clearForm()
            }
            refreshStatus()
            presentInfo(title: "Deleted", message: "✅ Task removed from scheduled_tasks.json.")
        } catch {
            presentInfo(title: "Error", message: error.localizedDescription)
        }
    }

    private func runSelectedTaskNow() {
        let existingId = lastSelectedTaskId ?? selectedTaskId
        if let id = existingId {
            executeRunNow(taskId: id)
            return
        }
        guard let created = createTask(presentSuccess: false) else { return }
        executeRunNow(taskId: created.taskId)
    }

    private func executeRunNow(taskId: String) {
        let task = scheduledTasksStore.tasks.first { $0.taskId == taskId }
        runNowBusy = true
        Task {
            do {
                let result = try await GrizzyClawScheduledTaskService.shared.runTaskNow(taskId: taskId)
                await MainActor.run {
                    runNowBusy = false
                    presentInfo(
                        title: "Run complete",
                        message: Self.runCompleteSummary(result: result, task: task)
                    )
                }
            } catch {
                await MainActor.run {
                    runNowBusy = false
                    let formatted = LLMErrorHints.formattedMessage(for: error)
                    presentInfo(title: "Run failed", message: formatted)
                }
            }
        }
    }

    private static func runCompleteSummary(result: String, task: ScheduledTaskRecord?) -> String {
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Task finished with no assistant text."
        }
        if let task,
           let rawPath = ScheduledTaskOutputDelivery.extractOutputPath(from: task.message)
        {
            let path = (rawPath as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path) {
                return "Finished successfully. Report saved to \(path)."
            }
        }
        let firstLine = trimmed
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? trimmed
        if firstLine.count <= 320 {
            return firstLine
        }
        return String(firstLine.prefix(317)) + "..."
    }

    private func presentInfo(title: String, message: String) {
        infoAlertTitle = title
        infoAlertMessage = message
        showInfoAlert = true
    }
}
