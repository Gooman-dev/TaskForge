#!/usr/bin/env bash
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
bash "$repo/install-plasma-widget.sh"
if command -v plasmashell >/dev/null 2>&1; then
    nohup plasmashell --replace >/dev/null 2>&1 </dev/null &
    disown || true
    printf '%s\n' "Plasma Shell restart requested."
fi
