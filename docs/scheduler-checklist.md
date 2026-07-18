# Scheduler change checklist

Run this after any change to scheduled tasks, the Scheduler UI, MCP scheduler tools, or `GrizzyClawScheduledTaskService`.

## Architecture rule

**All task definition mutations go through `ScheduledTasksRepository`** (create, update, delete, replaceAll). It writes disk and posts `GrizzyClawScheduledTasksDidChange` on the main queue. Do not call `ScheduledTasksPersistence.save` from UI or MCP code.

## Automated tests

```bash
./Scripts/test.sh --filter ScheduledTasks
```

Covers:

- Repository append without clobber
- MCP `list_scheduled_tasks` sees repository updates
- Run Now leaves tasks on disk
- MCP create → `ScheduledTasksStore` updates without manual reload
- UI edit → MCP `list_scheduled_tasks` sees the update

## Manual smoke test (~2 minutes)

1. **Create in chat** — Enable `grizzyclaw.create_scheduled_task`, ask the agent to create a task. Confirm tool returns `ok` and a `task_id`.
2. **Open Scheduler** — Sidebar → Scheduler. Task appears **without** pressing Refresh.
3. **Edit in UI** — Change the task message, save. In chat, run `list_scheduled_tasks` (or ask the agent). Updated message appears.
4. **Run Now** — Select the task, Run Now. App must not crash. Task **remains listed** after run completes.
5. **Disk** — `~/.grizzyclaw/scheduled_tasks.json` contains all tasks (not empty unless you deleted them).

## Regressions to watch for

| Symptom | Likely cause |
|---------|----------------|
| Scheduler empty but file has tasks | Store not reloading on notification; check `receive(on: DispatchQueue.main)` and main-queue notification post |
| Tasks disappear after UI save | Mutation bypassing repository or stale store overwriting disk |
| Crash on Run Now | Notification handler touching `@MainActor` state off main thread |
| MCP success but empty Scheduler | Same as first row — notification/reload path |
