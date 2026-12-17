#!/usr/bin/env bash
#
# stow-with-dirs.sh - Unified stow wrapper driven by .stow-file-links.
#
# Usage:
#   ./stow-with-dirs.sh <package> [<package> ...]
#   ./stow-with-dirs.sh ai git nvim
#
# What it does:
#   - Packages listed in .stow-file-links:
#     1. Scans the package for nested directories
#     2. Creates parent directories in $TARGET_DIR (and unfolds package dir symlinks)
#     3. Runs stow to create file-level symlinks
#     4. Applies optional package-specific .stow-post-links rules
#   - Packages not listed in .stow-file-links:
#     Runs standard stow directly without directory pre-creation or post-links.

set -euo pipefail

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
TARGET_DIR="${TARGET_DIR:-$HOME}"
DRY_RUN="${DRY_RUN:-false}"
FILE_LINKS_CONFIG="${FILE_LINKS_CONFIG:-$DOTFILES_DIR/.stow-file-links}"

declare -A FILE_LINK_PACKAGES=()
FILE_LINKS_CONFIG_FOUND=false

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}
log_success() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*"
}

load_file_link_packages() {
    if [[ ! -f "$FILE_LINKS_CONFIG" ]]; then
        return
    fi

    FILE_LINKS_CONFIG_FOUND=true

    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"

        if [[ -z "$line" || "$line" == \#* ]]; then
            continue
        fi

        line="${line%/}"
        if [[ -n "$line" ]]; then
            FILE_LINK_PACKAGES["$line"]=1
        fi
    done <"$FILE_LINKS_CONFIG"
}

is_file_link_package() {
    local package="$1"
    [[ -n "${FILE_LINK_PACKAGES[$package]:-}" ]]
}

format_package_mode() {
    local package="$1"
    local has_post_links=false

    if [[ -f "$DOTFILES_DIR/$package/.stow-post-links" ]]; then
        has_post_links=true
    fi

    if is_file_link_package "$package"; then
        if [[ "$has_post_links" == "true" ]]; then
            echo "file-links, post-links"
        else
            echo "file-links"
        fi
    else
        if [[ "$has_post_links" == "true" ]]; then
            echo "stow (post-links ignored)"
        else
            echo "stow"
        fi
    fi
}

resolve_dir_path() {
    local path="$1"
    if [[ -d "$path" ]]; then
        (cd -P "$path" 2>/dev/null && pwd -P) || true
    fi
}

run_stow_for_package() {
    local package="$1"

    log_info "  Running stow for: $package"
    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "  [DRY] Would run: stow -v --target=$TARGET_DIR $package"
        stow -n -v --target="$TARGET_DIR" "$package" 2>&1 | sed 's/^/    /'
    else
        if stow -v --target="$TARGET_DIR" "$package" 2>&1 | sed 's/^/    /'; then
            log_success "  ✓ Stowed: $package"
        else
            log_error "  ✗ Failed to stow: $package"
            exit 1
        fi
    fi
}

prepare_package_dirs() {
    local package="$1"
    local -a dirs=()

    # Find all directories in the package (excluding .git, .github, etc.)
    mapfile -t dirs < <(
        find "$package" -type d -mindepth 1 \
            ! -path "*/.git/*" \
            ! -path "*/.github/*" \
            ! -name ".git" \
            ! -name ".github" |
            sed "s|^$package/||" |
            sort
    )

    if [[ ${#dirs[@]} -eq 0 ]]; then
        log_info "  No nested directories found"
        return
    fi

    log_info "  Found ${#dirs[@]} nested directories"

    # Create each directory in target
    local dir target_path expected_pkg_dir resolved_target
    for dir in "${dirs[@]}"; do
        target_path="$TARGET_DIR/$dir"

        if [[ -L "$target_path" ]]; then
            expected_pkg_dir="$(resolve_dir_path "$DOTFILES_DIR/$package/$dir")"
            resolved_target="$(resolve_dir_path "$target_path")"
            if [[ -n "$resolved_target" && "$resolved_target" == "$expected_pkg_dir" ]]; then
                if [[ "$DRY_RUN" == "true" ]]; then
                    log_info "  [DRY] Would unfold directory symlink: $dir"
                else
                    rm "$target_path"
                    mkdir -p "$target_path"
                    log_success "  ✓ Unfolded directory symlink: $dir"
                fi
            else
                log_warn "  $dir is a symlink (will be unfolded by stow)"
            fi
        elif [[ -d "$target_path" ]]; then
            log_info "  ✓ $dir (exists)"
        else
            if [[ "$DRY_RUN" == "true" ]]; then
                log_info "  [DRY] Would create: $dir"
            else
                mkdir -p "$target_path"
                log_success "  ✓ Created: $dir"
            fi
        fi
    done
}

apply_post_links() {
    local package="$1"
    local config_path="$package/.stow-post-links"

    if [[ ! -f "$config_path" ]]; then
        return
    fi

    log_info "  Applying post-links from: $config_path"

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]]; then
            continue
        fi

        if [[ "$line" != *:* ]]; then
            log_error "  Invalid post-link entry: $line"
            log_error "  Expected format: <link-path>:<target-path>"
            exit 1
        fi

        local link_rel="${line%%:*}"
        local target_rel="${line#*:}"
        local link_path="$TARGET_DIR/$link_rel"
        local target_path="$TARGET_DIR/$target_rel"
        local link_parent
        link_parent="$(dirname "$link_path")"

        if [[ -z "$link_rel" || -z "$target_rel" ]]; then
            log_error "  Invalid post-link entry: $line"
            log_error "  Both link path and target path are required"
            exit 1
        fi

        if [[ ! -e "$target_path" ]]; then
            log_warn "  Post-link target does not exist yet: $target_rel"
            log_warn "  Creating link anyway: $link_rel -> $target_rel"
        fi

        if [[ -e "$link_path" && ! -L "$link_path" ]]; then
            log_error "  Cannot replace existing non-symlink path: $link_rel"
            log_error "  Existing path: $link_path"
            exit 1
        fi

        if [[ "$DRY_RUN" == "true" ]]; then
            log_info "  [DRY] Would link: $link_rel -> $target_rel"
            continue
        fi

        mkdir -p "$link_parent"
        ln -sfn "$target_path" "$link_path"
        log_success "  ✓ Linked: $link_rel -> $target_rel"
    done <"$config_path"
}

# Check if stow is installed
if ! command -v stow &>/dev/null; then
    log_error "GNU Stow is not installed. Please install it first."
    log_info "macOS: brew install stow"
    log_info "Linux: sudo apt install stow / sudo dnf install stow"
    exit 1
fi

# Validate dotfiles directory
if [[ ! -d "$DOTFILES_DIR" ]]; then
    log_error "Dotfiles directory not found: $DOTFILES_DIR"
    log_info "Set DOTFILES_DIR environment variable to your dotfiles path"
    exit 1
fi

load_file_link_packages
config_name="$(basename "$FILE_LINKS_CONFIG")"

# Show usage if no packages specified
if [[ $# -eq 0 ]]; then
    log_error "No packages specified"
    echo
    echo "Usage: $0 <package> [<package> ...]"
    echo
    echo "Available packages in $DOTFILES_DIR:"
    mapfile -t available_packages < <(
        find "$DOTFILES_DIR" -maxdepth 1 -mindepth 1 -type d \
            ! -name ".*" \
            ! -name "docs" \
            ! -name "tests" |
            while IFS= read -r dir_path; do
                basename "$dir_path"
            done | sort
    )
    for pkg in "${available_packages[@]}"; do
        printf '  - %s [%s]\n' "$pkg" "$(format_package_mode "$pkg")"
    done
    echo
    echo "File-link package list: $FILE_LINKS_CONFIG"
    echo "  - Listed packages: pre-create dirs (file-level symlinks) + post-links"
    echo "  - Other packages: standard stow"
    echo
    echo "Examples:"
    echo "  $0 ai git nvim"
    echo "  $0 zsh tmux"
    echo "  DOTFILES_DIR=/path/to/dotfiles $0 ai"
    echo "  DRY_RUN=true $0 ai nvim  # Preview without making changes"
    exit 1
fi

cd "$DOTFILES_DIR"

# Process each package
for raw_package in "$@"; do
    package="${raw_package%/}"

    if [[ ! -d "$package" ]]; then
        log_warn "Package not found: $package (skipping)"
        continue
    fi

    if is_file_link_package "$package"; then
        log_info "Processing package: $package (mode: file-links — listed in $config_name)"
        prepare_package_dirs "$package"
        run_stow_for_package "$package"
        apply_post_links "$package"
    else
        if [[ "$FILE_LINKS_CONFIG_FOUND" == "true" ]]; then
            log_info "Processing package: $package (mode: standard stow — not listed in $config_name)"
        else
            log_info "Processing package: $package (mode: standard stow — $config_name not found)"
        fi
        log_info "  Skipping directory pre-creation; running standard stow directly"
        run_stow_for_package "$package"
        if [[ -f "$package/.stow-post-links" ]]; then
            log_warn "  Skipping $package/.stow-post-links (add '$package' to $config_name to enable wrapper logic)"
        fi
    fi

    echo
done

log_success "All packages processed successfully"
