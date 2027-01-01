#!/usr/bin/env bash
set -euo pipefail

widget_id="thepiou.plasma.todo"
package_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/plasma-widget"

if ! command -v kpackagetool6 >/dev/null 2>&1; then
    printf '%s\n' "TaskForge requires KDE Plasma 6 and kpackagetool6." >&2
    exit 1
fi
if [[ ! -f "$package_dir/metadata.json" ]]; then
    printf '%s\n' "Widget package not found: $package_dir" >&2
    exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' "Python 3 is needed for JSON file operations and timer notifications." >&2
    exit 1
fi

if kpackagetool6 --type=Plasma/Applet --show="$widget_id" >/dev/null 2>&1; then
    printf '%s\n' "Upgrading TaskForge (existing widget data is not explicitly removed)..."
    kpackagetool6 --type=Plasma/Applet --upgrade "$package_dir"
else
    printf '%s\n' "Installing TaskForge..."
    kpackagetool6 --type=Plasma/Applet --install "$package_dir"
fi
printf '%s\n' "TaskForge installed. Search for TaskForge in Add Widgets." "If the widget does not refresh, sign out and back in."
