#!/bin/bash
set -euo pipefail

# Find repository root
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "${REPO_ROOT}"

# Optional fetch to get latest from origin
echo "==> Checking remote repository for latest build numbers..."
git fetch origin main --quiet 2>/dev/null || true

# 1. Read origin/main build number
ORIGIN_BUILD=""
if git rev-parse --verify origin/main >/dev/null 2>&1; then
    ORIGIN_BUILD=$(git show origin/main:"Go Transit-Tracker.xcodeproj/project.pbxproj" 2>/dev/null | grep -m1 "CURRENT_PROJECT_VERSION" | tr -dc '0-9' || echo "")
fi

# 2. Read local project build number
LOCAL_BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION" "Go Transit-Tracker.xcodeproj/project.pbxproj" 2>/dev/null | tr -dc '0-9' || echo "1")

# 3. Read git commit-based build count
MAIN_COMMITS=$(git rev-list --count origin/main 2>/dev/null || git rev-list --count main 2>/dev/null || echo 0)
MERGE_BASE=$(git merge-base HEAD origin/main 2>/dev/null || git merge-base HEAD main 2>/dev/null || echo "")
BRANCH_COMMITS=0
if [ -n "${MERGE_BASE}" ]; then
    BRANCH_COMMITS=$(git rev-list --count "${MERGE_BASE}..HEAD" 2>/dev/null || echo 0)
fi
GIT_BUILD=$(( MAIN_COMMITS + BRANCH_COMMITS ))

# Determine highest known build number
HIGHEST="${LOCAL_BUILD:-1}"
if [ -n "${ORIGIN_BUILD}" ] && [ "${ORIGIN_BUILD}" -gt "${HIGHEST}" ]; then
    HIGHEST="${ORIGIN_BUILD}"
fi

echo "Current status:"
echo "  - Local build number in project.pbxproj : ${LOCAL_BUILD}"
[ -n "${ORIGIN_BUILD}" ] && echo "  - Remote origin/main build number       : ${ORIGIN_BUILD}"
echo "  - Git commit-based count               : ${GIT_BUILD} (main: ${MAIN_COMMITS}, branch: +${BRANCH_COMMITS})"
echo "  - Highest recorded build number        : ${HIGHEST}"

# Parse command line argument
AUTO_COMMIT=false
NEW_BUILD=""

for arg in "$@"; do
    case "${arg}" in
        --commit)
            AUTO_COMMIT=true
            ;;
        --sync-git)
            NEW_BUILD="${GIT_BUILD}"
            ;;
        --next|--bump)
            NEW_BUILD=$(( HIGHEST + 1 ))
            ;;
        *)
            if [[ "${arg}" =~ ^[0-9]+$ ]]; then
                NEW_BUILD="${arg}"
            fi
            ;;
    esac
done

if [ -z "${NEW_BUILD}" ]; then
    # Default behavior: bump highest known by 1
    NEW_BUILD=$(( HIGHEST + 1 ))
fi

echo ""
echo "==> Updating project build number to: ${NEW_BUILD}"
agvtool new-version -all "${NEW_BUILD}" 2>&1 | grep -v 'Cannot find.*NO' | grep -v 'Cannot find.*YES' || true

echo ""
echo "✅ Successfully updated build number to ${NEW_BUILD} across all targets."

if [ "${AUTO_COMMIT}" = true ]; then
    echo "==> Creating commit..."
    git add "Go Transit-Tracker.xcodeproj/project.pbxproj" "Go Transit-Tracker-Info.plist" "GoTransitTrackerWidgets/Info.plist" 2>/dev/null || true
    git commit -m "chore: bump build number to ${NEW_BUILD}"
    echo "✅ Committed: chore: bump build number to ${NEW_BUILD}"
fi
