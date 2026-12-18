#!/usr/bin/env bash
set -euo pipefail

router="$(dirname "${BASH_SOURCE[0]}")/../herdr/.config/herdr/navigate-pane.sh"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
export PATH="$scratch_dir:$PATH"
export HERDR_TEST_CALL="$scratch_dir/call"

cat >"$scratch_dir/herdr" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "$*" == 'pane process-info' ]]; then
    printf '%s\n' "$HERDR_TEST_PROCESS"
else
    printf '%s\n' "$*" >"$HERDR_TEST_CALL"
    exit "${HERDR_TEST_STATUS:-0}"
fi
EOF
chmod +x "$scratch_dir/herdr"

check_route() {
    bash "$router" "$1"
    [[ $(cat "$HERDR_TEST_CALL") == "$2" ]]
}

export HERDR_TEST_PROCESS='{"result":{"process_info":{"pane_id":"w1:p2","foreground_processes":[{"name":"tmux"}]}}}'
check_route left 'pane send-keys w1:p2 ctrl+h'
check_route down 'pane send-keys w1:p2 ctrl+j'
check_route up 'pane send-keys w1:p2 ctrl+k'
check_route right 'pane send-keys w1:p2 ctrl+l'

export HERDR_TEST_STATUS=1
if bash "$router" right; then
    exit 1
fi
[[ $(cat "$HERDR_TEST_CALL") == 'pane send-keys w1:p2 ctrl+l' ]]
unset HERDR_TEST_STATUS

export HERDR_TEST_PROCESS='{"result":{"process_info":{"pane_id":"w1:p2","foreground_processes":[{"name":"nvim"}]}}}'
check_route right 'plugin action invoke right --plugin herdr-nvim-nav'
