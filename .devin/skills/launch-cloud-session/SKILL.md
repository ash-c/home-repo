---
name: launch-cloud-session
description: Launch a Devin Cloud session to implement a plan from a local session
argument-hint: "[plan-file] [extra instructions]"
allowed-tools:
  - read
  - grep
  - glob
  - exec
permissions:
  allow:
    - Exec(devin)
    - Exec(git remote)
---

Launch a Devin Cloud session in the background to implement a local plan file and return the session URL.

User arguments (optional): `$ARGUMENTS`

## Steps

1. **Resolve the plan file.**
   - If the user passed a file path in `$ARGUMENTS`, use it (and treat any remaining text as extra instructions).
   - Otherwise, use the plan file written by the current session (e.g. `~/.devin/plans/plan-<session-id>.md`), if known.
   - Otherwise, pick the most recently modified `~/.devin/plans/plan-*.md`.
   - Read the plan file. If no plan file exists or multiple recent plan files make the choice ambiguous, list the candidates and ask the user which one to use before continuing.

2. **Infer the target repository.**
   - Inspect the plan text for:
     - Known repositories from this repo's `AGENTS.md`: `github-infra`, `mahere`, `portfolio` (and `home-repo` if the plan targets it).
     - GitHub `owner/repo` references (e.g. `ash-c/<repo>`).
     - Local checkout paths such as `~/projects/<repo>` or `/home/ash/projects/<repo>`.
   - When a local checkout exists, confirm `owner/repo` with `git -C <repo-dir> remote get-url origin`.
   - If the plan references multiple repositories or does not clearly identify a single target repo, ask the user which repository to target rather than guessing.

3. **Compose the cloud prompt.**
   - Create a temporary prompt file with `mktemp /tmp/cloud-prompt-XXXX.md` containing:
     1. A short preamble instructing Cloud Devin to work in `<owner>/<repo>`, read the repository's `AGENTS.md` (and any referenced docs/ADRs), implement the plan on a new branch, run the repository's checks, and open a PR.
     2. The full contents of the resolved plan file.
     3. Any extra instructions provided by the user in `$ARGUMENTS`.

4. **Pre-flight check.**
   - Run `devin auth status`.
   - If not authenticated, tell the user to run `devin auth login` and stop.

5. **Launch in the background.**
   - Create a log file with `mktemp /tmp/cloud-session-XXXX.log`.
   - Run `devin --cloud -p --prompt-file <prompt-file>` detached from the inferred repo's local checkout directory (so cwd inference can attach the repo; fall back to the current directory if no local checkout exists):
     ```bash
     cd <repo-dir> && nohup devin --cloud -p --prompt-file "<prompt-file>" > "<log-file>" 2>&1 </dev/null &
     ```
   - Poll `<log-file>` briefly (e.g. every 1 second for up to 15 seconds) for a session URL matching `https://app.devin.ai/sessions/...` or a `devin-<id>` session ID.
   - Report the session URL and how to resume (`devin --cloud -r <url>` or `/open web`), then return control immediately without waiting for the cloud session to complete.
   - If the command exits with an error, show the log output. If the URL has not appeared yet after polling, report `<log-file>` and the background PID so the user can check it.

6. **Fallback (no `exec` access).**
   - If `exec` is unavailable (for example, the local session is still in Plan mode), print the exact `cd <repo-dir> && devin --cloud -p --prompt-file <prompt-file>` command (along with the composed prompt text or instructions to pass the plan file) for the user to run manually.
