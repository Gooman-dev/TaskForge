# TaskForge

A local-first project and task manager for KDE Plasma 6. Start with a simple to-do list, organize it into projects, and track work with estimated times and countdowns directly on your desktop.

TaskForge extends [Todo by ThePiou](https://github.com/miradozk/todo-by-thepiou) by miradozk. It retains the original MIT license and package identifier.

## Features

- Projects with descriptions, collapsible subtasks, priorities (P0–P3) and progress indicators.
- Add individual tasks or several at once. Select a project to add tasks to it; reorder projects and subtasks using the available controls.
- Filter all, active or completed tasks.
- Optional time estimates, start/pause controls, timer reset and removal, and an alert when the estimate runs out.
- Export a JSON plan containing tasks, context, project descriptions and timer state.
- Import an updated plan from a local JSON file or pasted text; preview changes before applying them.
- A single previous-sync snapshot that can be restored from the widget.

## Requirements

- KDE Plasma 6 and its QML components, including Qt Quick Local Storage, Qt Quick Dialogs and Plasma5Support.
- `kpackagetool6` and Python 3 for installation and file import/export.
- A working desktop notification service for timer alerts. `notify-send` is helpful when available. KDE notification settings and the window manager may affect popup visibility.

## Install or update

Download or clone this repository, then open a terminal in the extracted or cloned folder:

```bash
bash install-plasma-widget.sh
```

No root privileges are required. The script installs a new package or upgrades an existing one without uninstalling it first. Sign out and back in if Plasma does not refresh the widget, or restart Plasma Shell after saving your work.

Right-click the desktop or panel, open **Add Widgets**, search for **TaskForge**, and add it.

**Existing Todo by ThePiou users:** export your tasks before upgrading. TaskForge uses the same package identifier (`thepiou.plasma.todo`) and local database name for compatibility, so the two variants are not separate widgets.

## Using TaskForge

- Choose **New / edit project** from the menu to create a project, set its priority and describe its purpose. Click a folder to select it before adding a subtask.
- Use the optional estimate field when adding tasks. Start a timer with its play control; the timer menu lets you edit, reset or remove it. Only one task timer runs at a time.
- Use **Edit context** to describe your broader goals. This context and project descriptions travel with the JSON plan.

### Start a new plan with AI

Choose **New Plan** in the main toolbar to copy the AI template. Paste the blank JSON and your raw task list or goals into an assistant of your choice. The template contains built-in instructions and no existing task data. Ask the assistant to create a complete JSON plan with projects, priorities, dependencies and estimates.

Save the result as JSON and open **Sync**, or paste it using **Paste JSON**. A new plan replaces all previous tasks, project metadata and context only after you preview and click Apply Sync. Export your existing plan first if you want to keep it. The blank template itself cannot be imported accidentally.

## JSON export and sync

Select **Export** to save a plan as a JSON file. The export includes a workflow explanation for a person or assistant that receives it. Keep a copy outside the repository.

To apply an updated plan, choose **Sync**, select the file, review the preview and apply it. This is a **replacement workflow**, not a merge-only import: completed tasks and omitted tasks can be removed. Use **Restore last backup** to recover the most recent pre-sync snapshot. Export also preserves completed task records for reference, but the normal Sync workflow removes completed tasks.

Very large plans may exceed the direct file-writing limit; the export panel then offers **Copy JSON** as a fallback. The import dialog accepts local JSON files up to 1 MiB. Timer notifications require the widget and Plasma session to be active.

## Privacy

Task data is stored locally using Qt Quick Local Storage. The widget does not integrate with an AI service or send plans to a server. Sharing an exported file is optional. It can contain your personal project names, descriptions and task details, so review it before sharing publicly.

Never commit personal plan files or local databases.

## Uninstall

Export your plan first, then run:

```bash
bash uninstall-plasma-widget.sh
```

The script removes the widget package; it does not explicitly delete your local database. Retain your export before reinstalling or migrating to a different machine.

## Credits and license

Original project: [Todo by ThePiou](https://github.com/miradozk/todo-by-thepiou) by miradozk (Copyright © 2025 miradozk).

TaskForge extends the original project under the [MIT License](LICENSE). See the license file for the original copyright notice and terms.
