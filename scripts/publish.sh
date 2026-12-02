#!/usr/bin/env bash
# Publishes what scripts/sync.sh changed in the working tree: one commit on a fixed branch, then a
# pull request from it. When the repository does not let GitHub Actions open pull requests (Settings,
# Actions, General, "Allow GitHub Actions to create and approve pull requests"), it opens or updates a
# tracking issue with the compare link instead, and moves to a pull request by itself on the first run
# after that setting is turned on. With nothing to publish it deletes the branch, which closes any
# pull request from it, and closes the tracking issue.
#
#   scripts/publish.sh <brand checkout> <branch> <report file> <title>
#
# Needs GH_TOKEN and GITHUB_REPOSITORY; BASE_BRANCH defaults to main.
set -euo pipefail
dir="${1:?brand checkout}"
branch="${2:?branch}"
report="$(cd "$(dirname "${3:?report file}")" && pwd)/$(basename "$3")"
title="${4:?title}"
repo="${GITHUB_REPOSITORY:?}"
base="${BASE_BRANCH:-main}"
author_name="Roméo Chevrier"
author_email="impr.visible@gmail.com"
compare="https://github.com/$repo/compare/$base...$branch"
cd "$dir"

tracking_issue() {
  gh issue list --repo "$repo" --state open --limit 100 --json number,title \
    --jq "map(select(.title == \"$title\")) | .[0].number // empty"
}

if [ -z "$(git status --porcelain)" ]; then
  echo "Nothing to publish."
  if git ls-remote --exit-code --heads origin "$branch" >/dev/null; then
    git push -q origin --delete "$branch"
    echo "Deleted $branch."
  fi
  issue="$(tracking_issue)"
  if [ -n "$issue" ]; then
    gh issue close "$issue" --repo "$repo" --comment "The brand assets are in sync again; nothing left to publish."
    echo "Closed issue #$issue."
  fi
  exit 0
fi

git checkout -q -B "$branch"
git add -A
git -c user.name="$author_name" -c user.email="$author_email" commit -q \
  -m "$title" -m "Signed-off-by: $author_name <$author_email>"
if git fetch -q --depth=1 origin "$branch" 2>/dev/null && git diff --quiet FETCH_HEAD HEAD; then
  echo "$branch already holds this re-sync."
else
  git push -q --force origin "HEAD:refs/heads/$branch"
  echo "Pushed $branch."
fi

pr="$(gh pr list --repo "$repo" --head "$branch" --base "$base" --state open --json url --jq '.[0].url // empty')"
if [ -n "$pr" ]; then
  gh pr edit "$pr" --repo "$repo" --body-file "$report" >/dev/null
else
  err="$(mktemp)"
  if ! pr="$(gh pr create --repo "$repo" --head "$branch" --base "$base" --title "$title" --body-file "$report" 2>"$err")"; then
    if grep -q "not permitted to create or approve pull requests" "$err"; then
      pr=""
      echo "GitHub Actions may not open pull requests here yet; using a tracking issue."
    else
      cat "$err" >&2
      exit 1
    fi
  fi
fi

issue="$(tracking_issue)"
if [ -n "$pr" ]; then
  echo "Pull request: $pr"
  if [ -n "$issue" ]; then
    gh issue close "$issue" --repo "$repo" --comment "Superseded by $pr."
    echo "Closed issue #$issue."
  fi
  exit 0
fi

body="$(mktemp)"
{
  echo "The sources moved and the re-sync is ready on \`$branch\`, but GitHub Actions may not open pull"
  echo "requests in this repository yet."
  echo
  echo "- Review and open it by hand: $compare"
  echo "- Or turn on Settings, Actions, General, \"Allow GitHub Actions to create and approve pull requests\""
  echo "  (it has to be allowed for the organization first): the next run opens the pull request and"
  echo "  closes this issue."
  echo
  cat "$report"
} > "$body"
if [ -n "$issue" ]; then
  gh issue edit "$issue" --repo "$repo" --body-file "$body" >/dev/null
  echo "Updated issue #$issue."
else
  url="$(gh issue create --repo "$repo" --title "$title" --body-file "$body")"
  echo "Opened issue $url."
fi
