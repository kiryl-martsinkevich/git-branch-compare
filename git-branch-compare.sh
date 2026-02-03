#!/usr/bin/env bash

set -euo pipefail

# Global variables
FROM_BRANCH=""
TO_BRANCH=""

usage() {
    cat <<EOF
Usage: $(basename "$0") --from <branch> --to <branch>

Compare git branches and find cherry-picked commits missing from target branch.

Arguments:
    --from <branch>    Source branch containing commits to check
    --to <branch>      Target branch to verify commits exist in
    --help             Show this help message

Examples:
    $(basename "$0") --from release/1.0 --to main
    $(basename "$0") --from release/1.0 --to main > missing-commits.md
EOF
    exit 0
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --from)
                FROM_BRANCH="$2"
                shift 2
                ;;
            --to)
                TO_BRANCH="$2"
                shift 2
                ;;
            --help)
                usage
                ;;
            *)
                echo "Error: Unknown argument '$1'" >&2
                echo "Run '$(basename "$0") --help' for usage." >&2
                exit 1
                ;;
        esac
    done
}

validate() {
    # Check we're in a git repository
    if ! git rev-parse --git-dir > /dev/null 2>&1; then
        echo "Error: Not inside a git repository" >&2
        exit 1
    fi

    # Check required arguments
    if [[ -z "$FROM_BRANCH" ]]; then
        echo "Error: --from argument is required" >&2
        exit 1
    fi

    if [[ -z "$TO_BRANCH" ]]; then
        echo "Error: --to argument is required" >&2
        exit 1
    fi

    # Check branches exist
    if ! git rev-parse --verify "$FROM_BRANCH" > /dev/null 2>&1; then
        echo "Error: Branch '$FROM_BRANCH' does not exist" >&2
        exit 1
    fi

    if ! git rev-parse --verify "$TO_BRANCH" > /dev/null 2>&1; then
        echo "Error: Branch '$TO_BRANCH' does not exist" >&2
        exit 1
    fi
}

# Normalize commit subject for comparison
# - Lowercase
# - Trim whitespace
# - Remove common prefixes: [cherry-pick], [backport], [CP]
# - Remove ticket prefixes: [JIRA-123], [ABC-456], etc.
normalize_subject() {
    local subject="$1"

    # Lowercase
    subject="${subject,,}"

    # Trim leading/trailing whitespace first
    subject=$(echo "$subject" | sed -E 's/^[[:space:]]+|[[:space:]]+$//')

    # Remove all bracketed prefixes at start: [cherry-pick], [JIRA-123], etc.
    subject=$(echo "$subject" | sed -E 's/^(\[[^]]+\][[:space:]]*)+//')

    # Final trim (in case brackets left trailing space)
    subject=$(echo "$subject" | sed -E 's/^[[:space:]]+|[[:space:]]+$//')

    echo "$subject"
}

# Build associative arrays for commit matching
# Sets globals: TARGET_SUBJECTS (normalized subject -> 1)
#               TARGET_CHERRY_PICKS (source hash -> 1)
declare -A TARGET_SUBJECTS=()
declare -A TARGET_CHERRY_PICKS=()

build_target_index() {
    local to_branch="$1"

    # Get all commits in target branch with subject and body
    while IFS= read -r line; do
        if [[ "$line" =~ ^COMMIT:(.+)$ ]]; then
            local hash="${BASH_REMATCH[1]}"
        elif [[ "$line" =~ ^SUBJECT:(.*)$ ]]; then
            local subject="${BASH_REMATCH[1]}"
            local normalized
            normalized=$(normalize_subject "$subject")
            TARGET_SUBJECTS["$normalized"]=1
        elif [[ "$line" =~ \(cherry\ picked\ from\ commit\ ([a-f0-9]+)\) ]]; then
            local source_hash="${BASH_REMATCH[1]}"
            TARGET_CHERRY_PICKS["$source_hash"]=1
        fi
    done < <(git log "$to_branch" --format="COMMIT:%H%nSUBJECT:%s%nBODY:%b%n---")
}

# Check if a commit from source branch exists in target
# Returns 0 if found (not missing), 1 if missing
commit_exists_in_target() {
    local hash="$1"
    local subject="$2"

    # Method 1: Check normalized subject match
    local normalized
    normalized=$(normalize_subject "$subject")
    if [[ -n "${TARGET_SUBJECTS[$normalized]:-}" ]]; then
        return 0
    fi

    # Method 2: Check cherry-pick trailer references this commit
    # Check both full hash and short hash (first 7 chars)
    if [[ -n "${TARGET_CHERRY_PICKS[$hash]:-}" ]]; then
        return 0
    fi
    local short_hash="${hash:0:7}"
    if [[ -n "${TARGET_CHERRY_PICKS[$short_hash]:-}" ]]; then
        return 0
    fi

    # Not found
    return 1
}

# Find all commits in source branch missing from target
# Populates MISSING_COMMITS array with "hash|author|date|subject" entries
declare -a MISSING_COMMITS

find_missing_commits() {
    local from_branch="$1"
    local to_branch="$2"

    MISSING_COMMITS=()

    # Get commits in from_branch but not in to_branch
    while IFS='|' read -r hash author date subject; do
        if ! commit_exists_in_target "$hash" "$subject"; then
            MISSING_COMMITS+=("$hash|$author|$date|$subject")
        fi
    done < <(git log "$to_branch..$from_branch" --format="%H|%an|%as|%s")
}

generate_report() {
    local from_branch="$1"
    local to_branch="$2"

    local total_source
    total_source=$(git rev-list --count "$to_branch..$from_branch")
    local found_count=$((total_source - ${#MISSING_COMMITS[@]}))
    local missing_count=${#MISSING_COMMITS[@]}
    local today
    today=$(date +%Y-%m-%d)

    cat <<EOF
# Missing Cherry-Picks Report

**From:** \`$from_branch\`
**To:** \`$to_branch\`
**Generated:** $today

## Summary

- Commits in \`$from_branch\` (not in \`$to_branch\`): $total_source
- Commits also in \`$to_branch\`: $found_count
- **Missing commits: $missing_count**

EOF

    echo "## Missing Commits"
    echo ""

    if [[ $missing_count -eq 0 ]]; then
        echo "All commits have been cherry-picked."
    else
        echo "| Commit | Author | Date | Subject |"
        echo "|--------|--------|------|---------|"

        for entry in "${MISSING_COMMITS[@]}"; do
            IFS='|' read -r hash author date subject <<< "$entry"
            local short_hash="${hash:0:7}"
            # Escape pipe characters in subject for markdown table
            subject="${subject//|/\\|}"
            echo "| \`$short_hash\` | $author | $date | $subject |"
        done
    fi

    cat <<EOF

---
*Generated by git-branch-compare.sh*
EOF
}

main() {
    parse_args "$@"
    validate

    build_target_index "$TO_BRANCH"
    find_missing_commits "$FROM_BRANCH" "$TO_BRANCH"
    generate_report "$FROM_BRANCH" "$TO_BRANCH"
}

main "$@"
