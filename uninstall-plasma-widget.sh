#!/usr/bin/env bash
set -euo pipefail

widget_id="thepiou.plasma.todo"
if ! command -v kpackagetool6 >/dev/null 2>&1; then
    printf '%s\n' "kpackagetool6 is required." >&2
    exit 1
fi
printf '%s\n' "Removing the TaskForge widget package. Keep an exported JSON plan for recovery."
kpackagetool6 --type=Plasma/Applet --remove="$widget_id"
printf '%s\n' "Widget package removed. No explicit local database deletion was performed."
