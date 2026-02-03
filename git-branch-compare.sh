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

main() {
    parse_args "$@"
    echo "From: $FROM_BRANCH"
    echo "To: $TO_BRANCH"
}

main "$@"
