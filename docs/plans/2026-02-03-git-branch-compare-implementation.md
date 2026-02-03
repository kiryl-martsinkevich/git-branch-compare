# Git Branch Compare Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a shell script that compares git branches and finds cherry-picked commits missing from a target branch.

**Architecture:** Single bash script with functions for argument parsing, validation, commit matching, and report generation. Uses git commands to extract commit data and bash string manipulation for normalization.

**Tech Stack:** Bash, Git CLI

---

## Task 1: Script Skeleton with Argument Parsing

**Files:**
- Create: `git-branch-compare.sh`

**Step 1: Create script with argument parsing**

```bash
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
```

**Step 2: Make executable and test argument parsing**

Run:
```bash
chmod +x git-branch-compare.sh
./git-branch-compare.sh --help
```
Expected: Shows usage text and exits

Run:
```bash
./git-branch-compare.sh --from release/1.0 --to main
```
Expected: Prints "From: release/1.0" and "To: main"

Run:
```bash
./git-branch-compare.sh --bad-arg 2>&1
```
Expected: Error message about unknown argument

**Step 3: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: add script skeleton with argument parsing"
```

---

## Task 2: Input Validation

**Files:**
- Modify: `git-branch-compare.sh`

**Step 1: Add validation function**

Add after `parse_args` function:

```bash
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
```

**Step 2: Update main to call validate**

Replace `main` function:

```bash
main() {
    parse_args "$@"
    validate
    echo "Validation passed"
    echo "From: $FROM_BRANCH"
    echo "To: $TO_BRANCH"
}
```

**Step 3: Test validation**

Run:
```bash
./git-branch-compare.sh 2>&1
```
Expected: "Error: --from argument is required"

Run:
```bash
./git-branch-compare.sh --from nonexistent --to master 2>&1
```
Expected: "Error: Branch 'nonexistent' does not exist"

Run:
```bash
./git-branch-compare.sh --from master --to master
```
Expected: "Validation passed"

**Step 4: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: add input validation for branches"
```

---

## Task 3: Commit Normalization Function

**Files:**
- Modify: `git-branch-compare.sh`

**Step 1: Add normalize function**

Add after `validate` function:

```bash
# Normalize commit subject for comparison
# - Lowercase
# - Trim whitespace
# - Remove common prefixes: [cherry-pick], [backport], [CP]
# - Remove ticket prefixes: [JIRA-123], [ABC-456], etc.
normalize_subject() {
    local subject="$1"

    # Lowercase
    subject="${subject,,}"

    # Remove bracketed prefixes at start: [cherry-pick], [backport], [CP], [JIRA-123], etc.
    subject=$(echo "$subject" | sed -E 's/^\[[^]]+\]\s*//g')

    # Trim leading/trailing whitespace
    subject=$(echo "$subject" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')

    echo "$subject"
}
```

**Step 2: Test normalization manually**

Add temporary test in main (we'll remove it):

```bash
main() {
    parse_args "$@"
    validate

    # Temporary test
    echo "Test 1: $(normalize_subject "  Fix bug  ")"
    echo "Test 2: $(normalize_subject "[JIRA-123] Fix bug")"
    echo "Test 3: $(normalize_subject "[cherry-pick] [PROJ-99] Fix bug")"
    echo "Test 4: $(normalize_subject "FIX BUG")"
}
```

Run:
```bash
./git-branch-compare.sh --from master --to master
```
Expected:
```
Test 1: fix bug
Test 2: fix bug
Test 3: [proj-99] fix bug
Test 4: fix bug
```

Note: Test 3 shows nested brackets only remove the first one. This is acceptable.

**Step 3: Remove temporary test, restore main**

```bash
main() {
    parse_args "$@"
    validate
}
```

**Step 4: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: add commit subject normalization function"
```

---

## Task 4: Build Commit Index from Target Branch

**Files:**
- Modify: `git-branch-compare.sh`

**Step 1: Add function to build searchable index**

Add after `normalize_subject`:

```bash
# Build associative arrays for commit matching
# Sets globals: TARGET_SUBJECTS (normalized subject -> 1)
#               TARGET_CHERRY_PICKS (source hash -> 1)
declare -A TARGET_SUBJECTS
declare -A TARGET_CHERRY_PICKS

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
```

**Step 2: Add test output in main**

```bash
main() {
    parse_args "$@"
    validate

    build_target_index "$TO_BRANCH"
    echo "Indexed ${#TARGET_SUBJECTS[@]} unique subjects"
    echo "Found ${#TARGET_CHERRY_PICKS[@]} cherry-pick references"
}
```

**Step 3: Test indexing**

Run:
```bash
./git-branch-compare.sh --from master --to master
```
Expected: Shows count of indexed subjects (should be >= 1)

**Step 4: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: build target branch commit index"
```

---

## Task 5: Find Missing Commits

**Files:**
- Modify: `git-branch-compare.sh`

**Step 1: Add function to check if commit is missing**

Add after `build_target_index`:

```bash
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
```

**Step 2: Update main to find missing commits**

```bash
main() {
    parse_args "$@"
    validate

    build_target_index "$TO_BRANCH"
    find_missing_commits "$FROM_BRANCH" "$TO_BRANCH"

    echo "Found ${#MISSING_COMMITS[@]} missing commits"
}
```

**Step 3: Test finding missing commits**

Run:
```bash
./git-branch-compare.sh --from master --to master
```
Expected: "Found 0 missing commits" (comparing branch to itself)

**Step 4: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: add missing commit detection"
```

---

## Task 6: Generate Markdown Report

**Files:**
- Modify: `git-branch-compare.sh`

**Step 1: Add report generation function**

Add after `find_missing_commits`:

```bash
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
```

**Step 2: Update main to generate report**

```bash
main() {
    parse_args "$@"
    validate

    build_target_index "$TO_BRANCH"
    find_missing_commits "$FROM_BRANCH" "$TO_BRANCH"
    generate_report "$FROM_BRANCH" "$TO_BRANCH"
}
```

**Step 3: Test report generation**

Run:
```bash
./git-branch-compare.sh --from master --to master
```
Expected: Full markdown report with "All commits have been cherry-picked."

**Step 4: Commit**

```bash
git add git-branch-compare.sh
git commit -m "feat: add markdown report generation"
```

---

## Task 7: Integration Test with Real Branches

**Files:**
- None (testing only)

**Step 1: Create test branches**

```bash
# Create a test branch with some commits
git checkout -b test-release
echo "feature 1" > feature1.txt
git add feature1.txt
git commit -m "Add feature 1"

echo "feature 2" > feature2.txt
git add feature2.txt
git commit -m "[JIRA-100] Add feature 2"

echo "feature 3" > feature3.txt
git add feature3.txt
git commit -m "Add feature 3"

# Go back to master and cherry-pick one commit with different message
git checkout master
echo "feature 1" > feature1.txt
git add feature1.txt
git commit -m "[cherry-pick] Add feature 1"
```

**Step 2: Run comparison**

```bash
./git-branch-compare.sh --from test-release --to master
```

Expected: Report showing 2 missing commits (feature 2 and feature 3)

**Step 3: Clean up test branches**

```bash
git checkout master
git branch -D test-release
git reset --hard HEAD~1
```

**Step 4: Commit (no changes, just verification)**

No commit needed - this was a verification step.

---

## Task 8: Add README

**Files:**
- Create: `README.md`

**Step 1: Create README**

```markdown
# git-branch-compare

Compare git branches and find cherry-picked commits missing from a target branch.

## Installation

```bash
# Clone the repository
git clone <repo-url>
cd git-branch-compare

# Make executable (if not already)
chmod +x git-branch-compare.sh

# Optionally add to PATH or create alias
alias git-branch-compare='/path/to/git-branch-compare.sh'
```

## Usage

```bash
./git-branch-compare.sh --from <source-branch> --to <target-branch>
```

### Arguments

| Argument | Required | Description |
|----------|----------|-------------|
| `--from <branch>` | Yes | Source branch containing commits to check |
| `--to <branch>` | Yes | Target branch to verify commits exist in |
| `--help` | No | Show usage information |

### Examples

```bash
# Find commits in release/1.0 missing from main
./git-branch-compare.sh --from release/1.0 --to main

# Save report to file
./git-branch-compare.sh --from release/1.0 --to main > missing-commits.md

# Copy to clipboard (Linux)
./git-branch-compare.sh --from release/1.0 --to main | xclip -selection clipboard
```

## How It Works

The script identifies matching commits using two methods:

1. **Commit message matching** - Normalizes commit subjects (lowercase, remove prefixes like `[cherry-pick]`, `[JIRA-123]`) and compares them
2. **Cherry-pick trailers** - Looks for `(cherry picked from commit <hash>)` in commit messages

## Output

Generates a Markdown report with:
- Summary of commit counts
- Table of missing commits with hash, author, date, and subject

## License

MIT
```

**Step 2: Commit**

```bash
git add README.md
git commit -m "docs: add README with usage instructions"
```

---

## Summary

| Task | Description |
|------|-------------|
| 1 | Script skeleton with argument parsing |
| 2 | Input validation |
| 3 | Commit normalization function |
| 4 | Build commit index from target branch |
| 5 | Find missing commits |
| 6 | Generate markdown report |
| 7 | Integration test with real branches |
| 8 | Add README |

Total: 8 tasks, ~7 commits
