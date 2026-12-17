#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT

package_root="$scratch_dir/dotfiles"
target_root="$scratch_dir/target"

mkdir -p \
  "$package_root/demo/.agents/skills" \
  "$package_root/demo/.copilot" \
  "$package_root/demo/.config/opencode" \
  "$package_root/plain/.config/plain" \
  "$target_root"

cat > "$package_root/.stow-file-links" <<'EOF'
# Comment and blank line should be ignored

  demo/
EOF

cat > "$package_root/demo/.stow-local-ignore" <<'EOF'
\.stow-post-links
EOF

cat > "$package_root/demo/.stow-post-links" <<'EOF'
.copilot/skills:.agents/skills
.config/opencode/skills:.agents/skills
EOF

touch "$package_root/demo/.agents/skills/example.md"
touch "$package_root/plain/.config/plain/init.lua"

# Unconfigured package with a .stow-post-links file should skip it with a warning
cat > "$package_root/plain/.stow-local-ignore" <<'EOF'
\.stow-post-links
EOF

cat > "$package_root/plain/.stow-post-links" <<'EOF'
.config/plain-alias:.config/plain
EOF

success_output="$(
  DOTFILES_DIR="$package_root" TARGET_DIR="$target_root" \
    bash "$repo_root/stow-with-dirs.sh" demo/ 2>&1
)"

expected_success_tag=$'\033[0;32m[INFO]\033[0m'
old_success_tag=$'\033[0;32m[SUCC]\033[0m'
legacy_success_tag=$'\033[0;32m[SUCCESS]\033[0m'

[[ "$success_output" == *"$expected_success_tag"* ]] || {
  echo "expected success logs to use green [INFO]" >&2
  echo "$success_output" | cat -v >&2
  exit 1
}

[[ "$success_output" != *"$old_success_tag"* && "$success_output" != *"$legacy_success_tag"* ]] || {
  echo "expected success logs to stop using green [SUCC]/[SUCCESS]" >&2
  echo "$success_output" | cat -v >&2
  exit 1
}

[[ "$success_output" == *"mode: file-links — listed in .stow-file-links"* ]] || {
  echo "expected file-links mode log for configured package" >&2
  echo "$success_output" >&2
  exit 1
}

echo "success log label and file-links mode log match expectations"

DOTFILES_DIR="$package_root" TARGET_DIR="$target_root" \
  bash "$repo_root/stow-with-dirs.sh" demo >/dev/null

copilot_link="$target_root/.copilot/skills"
opencode_link="$target_root/.config/opencode/skills"
expected_target="$target_root/.agents/skills"

[[ -d "$target_root/.agents/skills" && ! -L "$target_root/.agents/skills" ]] || {
  echo "expected configured package directory to be a real directory" >&2
  exit 1
}

[[ -L "$target_root/.agents/skills/example.md" ]] || {
  echo "expected configured package file to be a file-level symlink" >&2
  exit 1
}

[[ -L "$copilot_link" ]] || {
  echo "expected $copilot_link to be a symlink" >&2
  exit 1
}

[[ -L "$opencode_link" ]] || {
  echo "expected $opencode_link to be a symlink" >&2
  exit 1
}

[[ "$(cd "$(dirname "$copilot_link")" && cd "$(readlink "$copilot_link")" && pwd)" == "$expected_target" ]] || {
  echo "expected $copilot_link to resolve to $expected_target" >&2
  exit 1
}

[[ "$(cd "$(dirname "$opencode_link")" && cd "$(readlink "$opencode_link")" && pwd)" == "$expected_target" ]] || {
  echo "expected $opencode_link to resolve to $expected_target" >&2
  exit 1
}

echo "post-link support works"

# Unconfigured package should use standard stow directly (directory folding, no post-links)
plain_output="$(
  DOTFILES_DIR="$package_root" TARGET_DIR="$target_root" \
    bash "$repo_root/stow-with-dirs.sh" plain 2>&1
)"

[[ "$plain_output" == *"mode: standard stow — not listed in .stow-file-links"* ]] || {
  echo "expected standard stow mode log for unconfigured package" >&2
  echo "$plain_output" >&2
  exit 1
}

[[ "$plain_output" == *"Skipping plain/.stow-post-links"* ]] || {
  echo "expected warning when skipping post-links for unconfigured package" >&2
  echo "$plain_output" >&2
  exit 1
}

[[ -L "$target_root/.config/plain" ]] || {
  echo "expected unconfigured package to use standard stow directory folding" >&2
  exit 1
}

[[ ! -e "$target_root/.config/plain-alias" && ! -L "$target_root/.config/plain-alias" ]] || {
  echo "expected post-links not to run for unconfigured package" >&2
  exit 1
}

echo "standard stow passthrough for unconfigured packages works"

# Usage listing should annotate package modes
set +e
usage_output="$(
  DOTFILES_DIR="$package_root" TARGET_DIR="$target_root" \
    bash "$repo_root/stow-with-dirs.sh" 2>&1
)"
usage_status=$?
set -e

[[ $usage_status -ne 0 ]] || {
  echo "expected no-arg invocation to exit non-zero" >&2
  exit 1
}

[[ "$usage_output" == *"- demo [file-links, post-links]"* ]] || {
  echo "expected usage listing to show demo mode" >&2
  echo "$usage_output" >&2
  exit 1
}

[[ "$usage_output" == *"- plain [stow (post-links ignored)]"* ]] || {
  echo "expected usage listing to show plain mode" >&2
  echo "$usage_output" >&2
  exit 1
}

echo "usage mode listing works"

missing_target_root="$scratch_dir/missing-target"
missing_package_root="$scratch_dir/missing-dotfiles"

mkdir -p \
  "$missing_package_root/demo/.copilot" \
  "$missing_target_root"

cat > "$missing_package_root/.stow-file-links" <<'EOF'
demo
EOF

cat > "$missing_package_root/demo/.stow-post-links" <<'EOF'
.copilot/skills:.agents/skills
EOF

DOTFILES_DIR="$missing_package_root" TARGET_DIR="$missing_target_root" \
  bash "$repo_root/stow-with-dirs.sh" demo >/dev/null

missing_link="$missing_target_root/.copilot/skills"
expected_missing_target="$missing_target_root/.agents/skills"

[[ -L "$missing_link" ]] || {
  echo "expected $missing_link to be a symlink even when target is absent" >&2
  exit 1
}

[[ "$(readlink "$missing_link")" == "$expected_missing_target" ]] || {
  echo "expected $missing_link to point to $expected_missing_target" >&2
  exit 1
}

echo "missing-target post-link support works"

unfold_target_root="$scratch_dir/unfold-target"
unfold_package_root="$scratch_dir/unfold-dotfiles"

mkdir -p \
  "$unfold_package_root/demo/.config/mcphub" \
  "$unfold_target_root/.config"

cat > "$unfold_package_root/.stow-file-links" <<'EOF'
demo
EOF

touch "$unfold_package_root/demo/.config/mcphub/servers.json"
stow -d "$unfold_package_root" -t "$unfold_target_root" demo

DRY_RUN=true DOTFILES_DIR="$unfold_package_root" TARGET_DIR="$unfold_target_root" \
  bash "$repo_root/stow-with-dirs.sh" demo >/dev/null

[[ -L "$unfold_target_root/.config/mcphub" ]] || {
  echo "expected DRY_RUN to leave directory symlink untouched" >&2
  exit 1
}

DOTFILES_DIR="$unfold_package_root" TARGET_DIR="$unfold_target_root" \
  bash "$repo_root/stow-with-dirs.sh" demo >/dev/null

[[ -d "$unfold_target_root/.config/mcphub" && ! -L "$unfold_target_root/.config/mcphub" ]] || {
  echo "expected .config/mcphub to be unfolded into a real directory" >&2
  exit 1
}

[[ -L "$unfold_target_root/.config/mcphub/servers.json" ]] || {
  echo "expected .config/mcphub/servers.json to be a file-level symlink" >&2
  exit 1
}

echo "directory symlink unfolding works"
