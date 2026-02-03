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

main() {
    parse_args "$@"
    validate

    build_target_index "$TO_BRANCH"
    echo "Indexed ${#TARGET_SUBJECTS[@]} unique subjects"
    echo "Found ${#TARGET_CHERRY_PICKS[@]} cherry-pick references"
}

main "$@"
