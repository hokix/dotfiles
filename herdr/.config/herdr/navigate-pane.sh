#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
    left) key=ctrl+h ;;
    down) key=ctrl+j ;;
    up) key=ctrl+k ;;
    right) key=ctrl+l ;;
    *) exit 2 ;;
esac

if pane=$(herdr pane process-info | jq -er '
    .result.process_info
    | select(any(.foreground_processes[]?; .name == "tmux"))
    | .pane_id // empty
'); then
    exec herdr pane send-keys "$pane" "$key" >/dev/null
fi

exec herdr plugin action invoke "$1" --plugin herdr-nvim-nav >/dev/null
