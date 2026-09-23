#!/bin/bash
set -euo pipefail

# Find repository root
REPO_ROOT="${SRCROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "${REPO_ROOT}"

# Try to fetch origin/main in background with a short timeout if network is up
# (Silently ignores errors if offline or no remote)
git fetch origin main --quiet 2>/dev/null || true

# 1. Commits on main / origin/main
MAIN_COMMITS=$(git rev-list --count origin/main 2>/dev/null || git rev-list --count main 2>/dev/null || echo 0)

# 2. Commits on current branch beyond main
MERGE_BASE=$(git merge-base HEAD origin/main 2>/dev/null || git merge-base HEAD main 2>/dev/null || git rev-list --max-parents=0 HEAD 2>/dev/null || echo "")
if [ -n "${MERGE_BASE}" ]; then
    BRANCH_COMMITS=$(git rev-list --count "${MERGE_BASE}..HEAD" 2>/dev/null || echo 0)
else
    BRANCH_COMMITS=0
fi

CALCULATED_BUILD=$(( MAIN_COMMITS + BRANCH_COMMITS ))

# 3. Minimum threshold from CURRENT_PROJECT_VERSION to prevent regressing
CURRENT_VER="${CURRENT_PROJECT_VERSION:-1}"
# Strip non-digits if any
CURRENT_VER_INT=$(echo "${CURRENT_VER}" | tr -dc '0-9')
if [ -z "${CURRENT_VER_INT}" ]; then
    CURRENT_VER_INT=1
fi

if [ "${CALCULATED_BUILD}" -lt "${CURRENT_VER_INT}" ]; then
    BUILD_NUMBER="${CURRENT_VER_INT}"
else
    BUILD_NUMBER="${CALCULATED_BUILD}"
fi

echo "==> [Build Version] Stamping CFBundleVersion = ${BUILD_NUMBER} (main: ${MAIN_COMMITS}, branch: +${BRANCH_COMMITS})"

# Helper to stamp a plist if it exists
stamp_plist() {
    local plist_path="$1"
    if [ -f "${plist_path}" ]; then
        /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER}" "${plist_path}" 2>/dev/null || \
        /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string ${BUILD_NUMBER}" "${plist_path}" 2>/dev/null || true
        echo "    Updated ${plist_path}"
    fi
}

# 1. Target's own built Info.plist
if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${INFOPLIST_PATH:-}" ]; then
    stamp_plist "${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
fi

# 2. Widget extension built Info.plist in BUILT_PRODUCTS_DIR (stamped before embed)
BUILD_DIR_ROOT="${BUILT_PRODUCTS_DIR:-${TARGET_BUILD_DIR:-}}"
if [ -n "${BUILD_DIR_ROOT}" ] && [ -f "${BUILD_DIR_ROOT}/Go Transit-Tracker Widgets.appex/Info.plist" ]; then
    stamp_plist "${BUILD_DIR_ROOT}/Go Transit-Tracker Widgets.appex/Info.plist"
fi

# 3. dSYM Info.plist (if present)
if [ -n "${DWARF_DSYM_FOLDER_PATH:-}" ] && [ -n "${DWARF_DSYM_FILE_NAME:-}" ]; then
    stamp_plist "${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Info.plist"
fi
