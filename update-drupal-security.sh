#!/bin/bash
# =============================================================================
# Drupal Security Update Script - PSA-2026-05-18
# https://www.drupal.org/psa-2026-05-18
#
# ONLY applies to currently supported branches: 11.3.x, 11.2.x, 10.6.x, 10.5.x
# Upcoming highly critical release on May 20, 2026 (17:00-21:00 UTC)
#
# Usage:
#   ./update-drupal-security.sh /ruta/al/proyecto
#   DRY_RUN=true ./update-drupal-security.sh /ruta/al/proyecto
# =============================================================================

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'
log()   { echo -e "${GREEN}[✓]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
error() { echo -e "${RED}[✗]${NC} $1"; }
info()  { echo -e "${BLUE}[i]${NC} $1"; }
title() { echo -e "${CYAN}══════════════════════════════════════════════════════════════${NC}"; }

DRY_RUN="${DRY_RUN:-false}"
SKIP_DRUSH="${SKIP_DRUSH:-false}"

# ─── PSA-2026-05-18 Version Mapping ───────────────────────────────────────────
# Only applies to currently supported branches:
#   11.3.x, 11.2.x, 10.6.x, 10.5.x
# EOL versions (11.1, 10.4, 9.x, etc.) are excluded from this script.
get_target_version() {
    local ver="$1"
    local maj=$(echo "$ver" | cut -d. -f1)
    local min=$(echo "$ver" | cut -d. -f2)

    case "${maj}.${min}" in
        11.3|11.2|10.6|10.5)
            echo "latest"
            ;;
        *)
            echo "NOT_SUPPORTED"
            ;;
    esac
}

# ─── Detect Drupal version from composer.lock ─────────────────────────────────
detect_drupal_version() {
    local lock_file="$1/composer.lock"
    if [ ! -f "$lock_file" ]; then
        return 1
    fi
    python3 -c "
import json, sys
try:
    with open('$lock_file') as f:
        data = json.load(f)
    for pkg in data.get('packages', []):
        if pkg['name'] == 'drupal/core':
            print(pkg['version'].lstrip('v'))
            sys.exit(0)
    sys.exit(1)
except Exception:
    sys.exit(1)
" 2>/dev/null || true
}

# ─── Detect Drupal packages from composer.json ───────────────────────────────
detect_core_packages() {
    local json_file="$1/composer.json"
    if [ ! -f "$json_file" ]; then
        return
    fi
    python3 -c "
import json, sys
try:
    with open('$json_file') as f:
        data = json.load(f)
    req = {**data.get('require', {}), **data.get('require-dev', {})}
    core_pkgs = [p for p in ['drupal/core-recommended', 'drupal/core', 'drupal/core-composer-scaffold',
                              'drupal/core-project-message', 'drupal/core-vendor-hardening',
                              'drupal/core-recipe-unpack'] if p in req]
    print(' '.join(core_pkgs))
except Exception:
    sys.exit(1)
" 2>/dev/null || true
}

# ─── Check if drush is available ─────────────────────────────────────────────
has_drush() {
    local dir="$1"
    if [ "$SKIP_DRUSH" = "true" ]; then
        return 1
    fi
    if [ -x "$dir/vendor/bin/drush" ]; then
        return 0
    fi
    if command -v drush &>/dev/null; then
        return 0
    fi
    return 1
}

# ─── Run drush commands ──────────────────────────────────────────────────────
run_drush() {
    local dir="$1"
    local action="$2"

    if [ "$DRY_RUN" = "true" ]; then
        info "[DRY-RUN] Would run: drush $action"
        return
    fi

    local drush_cmd
    if [ -x "$dir/vendor/bin/drush" ]; then
        drush_cmd="$dir/vendor/bin/drush"
    else
        drush_cmd="drush"
    fi

    case "$action" in
        updb)
            log "Running database updates..."
            (cd "$dir" && $drush_cmd updb -y 2>&1 | head -20) || warn "drush updb completed with warnings"
            ;;
        cr)
            log "Rebuilding cache..."
            (cd "$dir" && $drush_cmd cr 2>&1 | head -10) || warn "drush cr completed with warnings"
            ;;
        cex)
            log "Exporting configuration..."
            (cd "$dir" && $drush_cmd cex -y 2>&1 | head -20) || warn "drush cex completed with warnings"
            ;;
    esac
}

# ─── Update a single Drupal project ──────────────────────────────────────────
update_project() {
    local project_path="$1"
    local project_name="$2"

    title
    info "Project: $project_name"
    info "Path:    $project_path"
    title

    # Validate project structure
    if [ ! -f "$project_path/composer.json" ]; then
        warn "No composer.json found, skipping."
        return
    fi

    # Detect current version
    local current_version
    current_version=$(detect_drupal_version "$project_path") || true

    if [ -z "$current_version" ]; then
        warn "Could not detect Drupal version (drupal/core not in composer.lock). Skipping."
        return
    fi
    log "Current Drupal version: $current_version"

    # Determine target
    local target
    target=$(get_target_version "$current_version")

    if [ "$target" = "NOT_SUPPORTED" ]; then
        warn "Version $current_version is not a supported branch for this security update. Skipping."
        return
    fi

    # Detect core packages to update
    local core_packages
    core_packages=$(detect_core_packages "$project_path")
    if [ -z "$core_packages" ]; then
        warn "No Drupal core packages found in composer.json. Skipping."
        return
    fi
    info "Core packages: $core_packages"

    if [ "$DRY_RUN" = "true" ]; then
        info "[DRY-RUN] Would run:"
        info "  1. composer update $core_packages --with-all-dependencies"
        info "  2. leer nueva version de composer.lock"
        info "  3. composer require <pkg>:<version> (para fijar version en composer.json)"
        info "  4. composer install"
    else
        echo ""
        info "Step 1/4: Resolving latest versions..."
        (cd "$project_path" && composer update $core_packages --with-all-dependencies 2>&1) || {
            error "Composer update failed for $project_name"
            return
        }

        # Read the new resolved version from composer.lock
        local new_version
        new_version=$(detect_drupal_version "$project_path") || true
        if [ -z "$new_version" ]; then
            error "Could not detect new Drupal version after update."
            return
        fi
        log "Resolved version: $new_version"

        info "Step 2/4: Pinning version $new_version in composer.json..."
        local require_args=""
        for pkg in $core_packages; do
            require_args="$require_args $pkg:$new_version"
        done
        (cd "$project_path" && composer require $require_args --no-update 2>&1) || {
            error "composer require failed for $project_name"
            return
        }
        log "composer.json updated with pinned version $new_version"

        info "Step 3/4: Installing exact version with composer install..."
        (cd "$project_path" && composer install 2>&1) || {
            error "composer install failed for $project_name"
            return
        }
        log "composer install completed successfully."

        info "Step 4/4: Committing composer.json and composer.lock..."
        if [ -d "$project_path/.git" ]; then
            (cd "$project_path" && git add composer.json composer.lock && git commit -m "PSA-2026-05-18: update Drupal core to $new_version" 2>&1) || true
        fi
    fi

    # Run database updates and cache rebuild
    if has_drush "$project_path"; then
        echo ""
        run_drush "$project_path" "updb"
        run_drush "$project_path" "cr"
        info "Consider running 'drush cex' to export config changes if needed."
    else
        warn "Drush not found in $project_path. Run database updates manually."
    fi

    local final_version
    final_version=$(detect_drupal_version "$project_path") || true
    if [ -n "$final_version" ]; then
        log "Final Drupal version: $final_version"
    fi

    echo ""
}

# ─── Main ─────────────────────────────────────────────────────────────────────
echo ""
echo -e "${CYAN}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   Drupal Security Update Script - PSA-2026-05-18           ║${NC}"
echo -e "${CYAN}║   Highly critical release: May 20, 2026, 17:00-21:00 UTC   ║${NC}"
echo -e "${CYAN}║   Only supported branches: 11.3.x, 11.2.x, 10.6.x, 10.5.x ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════════════════════════╝${NC}"

if [ "$DRY_RUN" = "true" ]; then
    warn "DRY RUN MODE - No changes will be made"
    echo ""
fi

if [ $# -lt 1 ] || [ ! -d "$1" ]; then
    echo -e "${YELLOW}Usage: $0 /path/to/drupal/project${NC}"
    echo -e "${YELLOW}   or:  DRY_RUN=true $0 /path/to/drupal/project${NC}"
    exit 1
fi

PROJECT_PATH="$(realpath "$1")"
PROJECT_NAME="$(basename "$PROJECT_PATH")"

update_project "$PROJECT_PATH" "$PROJECT_NAME"

if [ "$DRY_RUN" = "true" ]; then
    echo ""
    info "Dry run complete."
fi
echo ""
