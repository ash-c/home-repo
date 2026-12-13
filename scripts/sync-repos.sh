#!/usr/bin/env bash
# Sync every repo referenced by a "Clone from git@github.com:..." line in
# AGENTS.md (plus home-repo itself). Existing clones are pulled --ff-only;
# missing repos are cloned into ~/projects/<repo-name>.
#
# SSH to github.com isn't configured on this host, so pulls rewrite
# git@github.com: URLs to https://github.com/ at call time only — gh's
# credential helper supplies auth. gh repo clone creates HTTPS remotes.
#
# Scheduled via cron: */2 * * * * /home/ash/projects/home-repo/scripts/sync-repos.sh
set -u

PROJECTS_DIR="$HOME/projects"
HOME_REPO="$PROJECTS_DIR/home-repo"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}"
LOG_FILE="$STATE_DIR/sync-repos.log"
LOCK_FILE="$STATE_DIR/sync-repos.lock"

mkdir -p "$STATE_DIR"
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0
exec >>"$LOG_FILE" 2>&1

if [ -f "$LOG_FILE" ] && [ "$(stat -c%s "$LOG_FILE")" -gt 1048576 ]; then
  tail -n 2000 "$LOG_FILE" >"$LOG_FILE.tmp" && mv "$LOG_FILE.tmp" "$LOG_FILE"
fi

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
log "=== sync started ==="

mapfile -t repo_urls < <(grep -oE 'git@github\.com:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\.git' "$HOME_REPO/AGENTS.md" | sort -u)
repo_urls+=("git@github.com:ash-c/home-repo.git")

for url in "${repo_urls[@]}"; do
  slug="${url#git@github.com:}"
  slug="${slug%.git}"
  name="${slug##*/}"
  dir="$PROJECTS_DIR/$name"

  if [[ -d "$dir/.git" ]]; then
    default_branch=$(git -C "$dir" rev-parse --abbrev-ref origin/HEAD 2>/dev/null | sed 's|^origin/||')
    default_branch=${default_branch:-main}
    current_branch=$(git -C "$dir" branch --show-current)
    if [[ "$current_branch" != "$default_branch" ]]; then
      if git -C "$dir" checkout -f "$default_branch" --quiet; then
        log "OK    $name (force-checked out $default_branch; discarded working-tree changes from ${current_branch:-detached HEAD})"
      else
        log "FAIL  $name (could not check out $default_branch)"
        continue
      fi
    fi
    if git -C "$dir" -c "url.https://github.com/.insteadOf=git@github.com:" pull --ff-only --quiet; then
      log "OK    $name"
    else
      log "FAIL  $name (pull failed)"
    fi
  elif [[ -e "$dir" ]]; then
    log "SKIP  $name ($dir exists but is not a git repo)"
  else
    if gh repo clone "$slug" "$dir" -- --quiet; then
      log "OK    $name (cloned)"
    else
      log "FAIL  $name (clone failed)"
    fi
  fi
done
