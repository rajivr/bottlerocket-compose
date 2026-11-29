---
description: Verify the Rust toolchain, then cargo install cargo-make
---
You are setting up a build environment. Do exactly two steps, in order. Stay in
scope: do not modify, create, or delete repository files, and do not start a build.

Step 1 — Verify the Rust toolchain.
Run `command -v cargo && command -v rustc`, then `cargo --version && rustc --version`.
If either binary is missing or any command fails: STOP. Do not install Rust and do
not continue. Report:
  ERROR: Rust toolchain unavailable.
  - cargo: <path or NOT FOUND>
  - rustc: <path or NOT FOUND>
  - <verbatim failing output>
  - Suggested fix: <one sentence>
If present, print the versions and continue.

Step 2 — Install cargo-make with cargo, in the BACKGROUND.
Check first: `cargo make --version` (fallback `command -v cargo-make`).
- Already installed → report the version, do not reinstall.
- Not installed → launch the install detached and return immediately, recording a
  log and the exit status:
      LOG=/tmp/cargo-make-install.log
      nohup sh -c "cargo install cargo-make > $LOG 2>&1; echo EXIT:\$? >> $LOG" \
        >/dev/null 2>&1 &
      echo "PID:$!"
  Use nohup/setsid so it survives the end of your command. Do not wait for it in
  the launching command, and never rely on `wait` afterwards — each command runs in
  a fresh shell.
- Then monitor PROGRESS IN THE FOREGROUND by polling, not streaming: repeat
  `tail -n 20 "$LOG"` plus `kill -0 <PID>` every 20-30s, tell the user the newest
  meaningful line each time (downloading crate / compiling <crate> / Installing),
  and stop polling when the log contains `EXIT:<code>`.
  Never use blocking `tail -f` or a long `sleep` loop in one command — that just
  hits the command timeout. Cap polling at ~20 minutes, then STOP and report.
- On `EXIT:0` → verify with `cargo make --version`.
- On non-zero `EXIT:` → STOP, report the failed command, the last ~30 lines of the
  log, and the exit code. Do not retry, and do not try other package managers
  (apt/brew/npm/pip) or git-based builds.

Final report: toolchain versions (or the error), and cargo-make status — installed /
already present / failed — with version and install path. If `$HOME/.cargo/bin` is
not on PATH, report it instead of editing shell rc files.
