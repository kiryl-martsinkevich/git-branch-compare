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
