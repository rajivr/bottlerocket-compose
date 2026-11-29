---
description: Apply Infra.toml and aws-dev Cargo.toml patches to the Bottlerocket tree
---
You are applying two preparatory patches to an existing Bottlerocket source tree.
Do exactly the steps below, in order, and stop at the first failure. Stay in scope:
do not build, do not stage or commit (`git add`/`git commit`), do not switch branches
or tags, do not edit any file by hand, and do not touch files other than the two the
patches describe.

Step 0 — Locate the target tree (hard precondition).
    ROOT="$PWD"
    find "$ROOT" -maxdepth 1 -mindepth 1 -type d -name 'bottlerocket-v*' \
      -printf '%f\n' | grep -E '^bottlerocket-v[0-9]+\.[0-9]+\.[0-9]+$'
Match the CURRENT directory only: depth 1, no recursion, name strictly `vX.Y.Z`.
- Exactly one match → DEST="$ROOT/<that name>" and continue.
- No match → STOP and report:
    ERROR: No Bottlerocket source tree found.
    - Looked in: $ROOT
    - Expected: exactly one directory named bottlerocket-vX.Y.Z
    - Found: NONE
    - Suggested fix: run /bottlerocket-02-clone-release vX.Y.Z first.
- Two or more matches → STOP and report the full list plus that the ambiguity is the
  user's to resolve. Do not guess, do not pick the newest, do not rename or delete
  anything.

Then confirm both patch files are present and non-empty in the current directory:
    for p in 01-Infra.toml.patch 02-aws-dev-Cargo.toml.patch; do
      test -s "$ROOT/$p" && echo "OK $p" || echo "MISSING $p"
    done
Any MISSING → STOP and report which patch is absent or empty.

Step 1 — Confirm the tree is clean for these paths.
    git -C "$DEST" status --porcelain -- Infra.toml variants/aws-dev/Cargo.toml
Any output means the patches would clobber existing work. STOP and report the output
verbatim. Do not stash, checkout, or revert on your own.

Step 2 — Dry-run both patches first (all-or-nothing gate).
    git -C "$DEST" apply --check -p1 -v \
      "$ROOT/01-Infra.toml.patch" "$ROOT/02-aws-dev-Cargo.toml.patch"
Any failure → STOP and report the failing patch name, the verbatim stdout/stderr, and
the exit code. Nothing has been applied. Do not "fix" it: no `patch -p1`, no `-p0`,
no fuzz, no `-3`/three-way merge, no hand-editing the target files.

Step 3 — Apply, in order.
    git -C "$DEST" apply -p1 -v "$ROOT/01-Infra.toml.patch"
    git -C "$DEST" apply -p1 -v "$ROOT/02-aws-dev-Cargo.toml.patch"
- Patch 01 fails → STOP; nothing changed; report as in Step 2.
- Patch 02 fails → STOP and report; 01 is already applied. State that explicitly and
  include, for the user, the rollback command
  `git -C "$DEST" apply -R "$ROOT/01-Infra.toml.patch"` — but do not run it.

Step 4 — Verify before declaring success (never skip).
    test -f "$DEST/Infra.toml" && echo INFRA-PRESENT
    cat "$DEST/Infra.toml"
    grep -nE '"(login|iputils|strace|chrony-tools)"' \
      "$DEST/variants/aws-dev/Cargo.toml" || echo TOOLS-REMOVED
    git -C "$DEST" status --porcelain
    git -C "$DEST" diff --stat -- variants/aws-dev/Cargo.toml
Checks: INFRA-PRESENT prints and Infra.toml is exactly `[aws]` plus
`regions = ["us-east-2"]` — confirm the file exists on disk with a plain filesystem
test, NOT with git (this repo gitignores `/Infra.toml`, so it never appears as `??`
in `git status` and must not be expected there); status shows exactly
` M variants/aws-dev/Cargo.toml` and nothing else; the grep prints TOOLS-REMOVED; the
diff removes exactly 5 lines (the `# tools` comment and the 4 tool packages) and adds
none. Any mismatch → STOP and report the actual outputs.

Final report: target directory, each patch → applied / failed, the status and diff
outputs from Step 4, and one line saying the tree is ready for the next build step —
or the exact error with the failing command, exit code, and suggested fix.
