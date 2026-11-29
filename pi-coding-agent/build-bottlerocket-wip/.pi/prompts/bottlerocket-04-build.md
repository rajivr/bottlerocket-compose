---
description: Build the aws-dev variant, then register its AMI - both in the background, in order
---
You are running a two-step Bottlerocket image build. There are exactly two commands,
and they must run one at a time, in this order:

  1. `cargo make -e BUILDSYS_VARIANT=aws-dev`
  2. `cargo make -e BUILDSYS_VARIANT=aws-dev ami`

Both run in the BACKGROUND; background is not parallel. The order and the
one-at-a-time rule are non-negotiable: a second `cargo make` in the same tree fights
the first over `build/` and Docker. Stay in scope: no file edits, no
`git add`/`commit`/`checkout`, no dependency installs, no extra `-e` flags, no other
targets (`build-variant`, `ami-public`, `ami-private`, `repo`, `publish`), no other
variants, and no retries with different flags.

Step 0 - Locate the target tree (hard precondition).
    ROOT="$PWD"
    find "$ROOT" -maxdepth 1 -mindepth 1 -type d -name 'bottlerocket-v*' \
      -printf '%f\n' | grep -E '^bottlerocket-v[0-9]+\.[0-9]+\.[0-9]+$'
Match the CURRENT directory only: depth 1, no recursion, name strictly `vX.Y.Z`.
- Exactly one match -> DEST="$ROOT/<that name>" and continue.
- No match -> STOP and report:
    ERROR: No Bottlerocket source tree found in the current directory.
    - Looked in: $ROOT
    - Expected: exactly one directory named bottlerocket-vX.Y.Z
    - Found: NONE
    - Suggested fix: run /bottlerocket-02-clone-release vX.Y.Z first.
- Two or more matches -> STOP, list them, and state that the ambiguity is the user's
  to resolve. Do not guess, do not pick the newest, do not rename or delete anything.

Step 1 - Read-only preflight (fail fast; builds nothing, changes nothing).
Run all of these from "$DEST" and record the output:
    test -s "$DEST/Infra.toml" && grep -nA2 '\[aws\]' "$DEST/Infra.toml"
    command -v docker && docker info --format '{{.ServerVersion}}'
    command -v aws && aws sts get-caller-identity --output text
    df -h "$DEST" | tail -1
    git -C "$DEST" describe --tags --exact-match HEAD
    pgrep -af 'cargo-make|twoliter|docker build' || echo NO-ACTIVE-BUILD

STOP and report an ERROR block (the failing check, its verbatim output, one-sentence
suggested fix) if any of these hold:
- `Infra.toml` is missing, or has no `[aws]` section with a non-empty `regions` list -
  the `ami` step needs a region. Suggested fix: run /bottlerocket-03-apply-patches.
- `docker` is missing or `docker info` fails - the build runs inside containers.
- `aws sts get-caller-identity` fails - without credentials the AMI cannot register.
- Fewer than ~20G free on the filesystem holding "$DEST".
- `NO-ACTIVE-BUILD` did not print - report the PIDs, because a concurrent build in
  this tree will corrupt the result.
If a check cannot run because the tool is absent, say so and continue; do not install
anything at this stage.

Step 2 - Command 1, in the BACKGROUND (this takes tens of minutes to hours).
    LOG=/tmp/br-aws-dev-build.log
    nohup sh -c "cd '$DEST' && cargo make -e BUILDSYS_VARIANT=aws-dev \
      > '$LOG' 2>&1; echo EXIT:\$? >> '$LOG'" >/dev/null 2>&1 &
    echo "PID:$!"
Run exactly that command, unchanged: no task name (a bare `cargo make` resolves to the
default `build` alias), no extra `-e` variables, no `--` arguments, no `-j`/`BUILDSYS_JOBS`
tweaks. Any task name must come last, after the `-e` flags. Use nohup/setsid so it
survives the end of your command, and never `wait` for it later - each command runs in
a fresh shell, so note the PID and LOG yourself.

Step 3 - Monitor Step 2 by polling, to completion.
Poll every 60s: one short `tail -n 40 "$LOG"` plus `kill -0 <PID>` per poll. Report
only the newest meaningful line (fetching SDK / installing twoliter / building
package <name> / docker build / creating image). NEVER use a blocking `tail -f`, never
`sleep` for minutes inside one command, never `wait`. The run is finished only when
the log contains `EXIT:<code>` - cargo make's last normal-looking lines are not proof
of success.
- `EXIT:0` -> Step 4.
- Non-zero -> STOP. Report the failing command, exit code and the last ~40 lines of the
  log, and state explicitly that command 2 (`ami`) was NOT run. Do not retry, do not
  add flags (no `BUILDSYS_ALLOW_FAILED_LICENSE_CHECK`,
  no `BUILDSYS_UPSTREAM_SOURCE_FALLBACK`), and do not fall back to `twoliter` or
  `docker build` by hand.
- No log growth for ~30 minutes while the PID is alive -> report it as stalled with the
  last ~40 lines plus `docker ps`, and ask before doing anything. Do not kill it
  yourself.

Step 4 - Verify Step 2 before starting command 2 (never skip).
    grep -c 'EXIT:0' "$LOG"
    find "$DEST/build/images" -mindepth 3 -maxdepth 3 -type f -printf '%10s  %p\n' | sort -k2
    du -sh "$DEST/build"
    df -h "$DEST" | tail -1
Require both: the log contains `EXIT:0`, and at least one variant artifact exists under
`build/images/<arch>-aws-dev/<version>/` (an `.img.lz4` and/or `.vmdk`). A zero exit
with no artifacts is a failure, not a success - STOP and report it. Record the artifact
paths and sizes for the final report.

Step 5 - Command 2, in the BACKGROUND, only after Step 4 passes.
    LOG2=/tmp/br-aws-dev-ami.log
    nohup sh -c "cd '$DEST' && cargo make -e BUILDSYS_VARIANT=aws-dev ami \
      > '$LOG2' 2>&1; echo EXIT:\$? >> '$LOG2'" >/dev/null 2>&1 &
    echo "PID:$!"
The same flags as Step 2 plus the `ami` task name at the end - the task name is
required, and it must come after the `-e` flags. Do not add `PUBLISH_REGIONS` (the
region comes from `Infra.toml`), do not substitute `ami-public`/`ami-private`, and do
not run this at all if Step 2 did not exit 0.

Step 6 - Monitor Step 5 the same way, then verify.
Poll `$LOG2` every 60s until `EXIT:<code>`; cap this one at ~90 minutes (it snapshots
and registers an image - slow, but not build-slow).
    grep -c 'EXIT:0' "$LOG2"
    find "$DEST/build/images" -name 'amis.json' -printf '%T@ %p\n' | sort -n | tail -3
    find "$DEST/build/images" -name 'amis.json' \
      -exec sh -c 'echo "== $1"; cat "$1"' _ {} \;
Require both: the log contains `EXIT:0`, and an `amis.json` exists (normally
`build/images/<arch>-aws-dev/<version>/amis.json`). Read the AMI ID per region from it.
If the log claims success but no `amis.json` appeared, STOP and report that instead of
claiming success. On non-zero -> STOP, report the exit code and the last ~40 lines of
$LOG2, and state that the image from Step 2 is still valid and only registration
failed. Do not re-run the build, and do not retry `ami` more than once without new
information from the user.

Final report:
- Tree: absolute path, `git describe --tags --exact-match HEAD`, variant `aws-dev`.
- Command 1: `cargo make -e BUILDSYS_VARIANT=aws-dev` -> succeeded / failed, exit code,
  wall-clock time, artifact paths + sizes, log path.
- Command 2: `cargo make -e BUILDSYS_VARIANT=aws-dev ami` -> succeeded / failed, exit
  code, wall-clock time, AMI name + ID per region, log path.
- One closing line: either "Both commands succeeded; the aws-dev AMI <id> is registered
  in <region>." or the exact error with the failing command, exit code, and suggested
  fix.
