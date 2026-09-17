# Tasktip

Tasktip is a lightweight macOS menu bar app for personal task tracking and Pomodoro focus sessions.

It stays in the menu bar, opens instantly, and keeps the current task list close without turning into a full project management tool.

## Features

- Menu bar popover UI
- Task creation, editing, completion, and deletion
- Project-based task assignment and filtering
- Due date assignment with overdue highlighting
- Active task toggling
- Built-in 25/5 Pomodoro timer
- Local JSON persistence

## Requirements

- macOS 14 or later
- Xcode command line tools
- Swift 6.2 toolchain

## Run in development

```bash
swift build
swift run
```

The app launches as a menu bar utility. Click the menu bar item to open the task popover.

## Run tests

```bash
swift test
```

Regression tests cover local data loading, deletion undo, item ordering, and Pomodoro timing. Storage tests use temporary directories.

## Build the app bundle

```bash
./Scripts/build_app.sh
open dist/Tasktip.app
```

The build script creates a signed local app bundle at `dist/Tasktip.app`.

## Restart the app bundle

```bash
./Scripts/relaunch_app.sh
```

This script waits for the previous Tasktip process to exit before reopening the app bundle.

## Data storage

Tasktip stores its state in:

```text
~/Library/Application Support/Tasktip/state.json
```

If an older `Taskbar` data directory exists, Tasktip reads from it on first load so existing local data is preserved.

If existing data cannot be read, Tasktip reports the error and exits while preserving the file. A new state is created only when neither the current nor the older state file exists.

## Project structure

```text
Sources/Taskbar/   Swift source files
Resources/         App bundle resources
Scripts/           Build and relaunch helpers
```
