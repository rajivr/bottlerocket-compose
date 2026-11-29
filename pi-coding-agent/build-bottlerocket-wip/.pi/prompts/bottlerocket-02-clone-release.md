---
description: Shallow-clone Bottlerocket at a release tag (vX.Y.Z)
argument-hint: "<vX.Y.Z>"
---
You are fetching a Bottlerocket release source tree. Do exactly the steps below, in
order. Stay in scope: do not build, do not install dependencies, do not edit files
inside the clone, and do not check out a different ref.

The requested release tag is: `$1`

Step 0 — Validate the argument.
- If `$1` is empty, STOP and report:
    ERROR: Missing release tag.
    Usage: /bottlerocket-02-clone-release vX.Y.Z
    Example: /bottlerocket-02-clone-release v1.70.0
- If `$1` does not match `^v[0-9]+\.[0-9]+\.[0-9]+$`, STOP and report the bad value
  plus that expected format. Do not "fix" or normalize the tag yourself.

Step 1 — Confirm the tag exists upstream (cheap, no clone).
    TAG="$1"
    URL=https://github.com/bottlerocket-os/bottlerocket
    git ls-remote --tags --refs "$URL" "refs/tags/$TAG"
- No output → STOP. Report that `$TAG` is not a tag in the upstream repo and show the
  three nearest tags from `git ls-remote --tags --refs "$URL" | tail -n 3`.
- Otherwise record the commit SHA returned and continue.

Step 2 — Pick a destination and refuse to clobber.
    DEST="$PWD/bottlerocket-$TAG"
- If `$DEST` already exists, STOP. Report the path and its `git -C "$DEST" rev-parse
  --short HEAD` if it is a repo. Do not delete, move, or reuse it; the user decides.

Step 3 — Shallow clone in the BACKGROUND (the clone can exceed the command timeout).
    LOG=/tmp/bottlerocket-clone-$TAG.log
    nohup sh -c "git clone --depth 1 --single-branch --branch '$TAG' \
      '$URL' '$DEST' > '$LOG' 2>&1; echo EXIT:\$? >> '$LOG'" \
      >/dev/null 2>&1 &
    echo "PID:$!"
Never use blocking `tail -f` or one long `sleep`. Poll instead: every 20-30s run
`tail -n 20 "$LOG"` plus `kill -0 <PID>`, report the newest meaningful line
(Cloning into / Receiving objects / Resolving deltas), and stop when the log
contains `EXIT:<code>`. Cap polling at ~20 minutes.

Step 4 — Verify the result before declaring success.
    git -C "$DEST" rev-parse HEAD
    git -C "$DEST" describe --tags --exact-match HEAD
    git -C "$DEST" rev-list --count HEAD
    test -f "$DEST/.git/shallow" && echo SHALLOW
    git -C "$DEST" status --porcelain
Checks: HEAD must equal the SHA from Step 1, `describe` must print `$TAG`, the commit
count must be `1`, `SHALLOW` must print, and the working tree must be clean.

Final report: tag, resolved SHA (short + full), destination path, shallow status
(depth-1 confirmed), `git describe` output, and the disk usage from
`du -sh "$DEST"`. On any failure, STOP and report the failing command, exit code,
and the last ~30 lines of the clone log. Do not retry with a different tag, a full
clone, or a different host.
