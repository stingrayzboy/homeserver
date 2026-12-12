# Tests

Plain Bash. Nothing to install: `tests/run.sh` is all it takes.

```bash
tests/run.sh                  # everything
tests/run.sh secrets backup   # only tests/secrets.test.sh and tests/backup.test.sh
tests/run.sh -v               # also show each test's output (default: only failures are shown)
```

Most tests need **Linux** (the scripts use GNU tools, `systemd` and `/sys`). On another system those tests print `SKIP`; the checks that
read the repository itself still run. GitHub Actions runs the full suite on every pull request (`.github/workflows/tests.yml`).

## How a test works

* Each `tests/*.test.sh` defines functions named `test_*` and ends with `run_tests "$@"`.
* Every test runs in its **own sandbox**: a fresh temporary `HOME` and a `bin/` folder first on `PATH`.
* The scripts under test run **for real**. What is pretend is the machine around them: `podman`, `sudo`, `systemctl`, `ssh`, `rsync`,
  `restic`, `lspci` and the like are small stand-ins ("stubs", see `stub` in `lib.sh`) that **log each call** and answer from the test.
  A test can then say "`systemctl --user restart jellyfin.service` was asked for" without a server.
* Tests never touch the real server, the network or `/etc`, and they never contain a password.
* A prompt that needs a person (`setup-secrets.sh`) is driven through a real pseudo-terminal by `pty_run.py`.

## What is covered

| File | What it checks |
|---|---|
| `static.test.sh` | the repository itself: syntax, executable bits, pinned images, unit names/networks/dependencies, `check.sh` counts match the units, secrets and the download stack stay out of git, manifests point at real files, JSON/XML, the Kodi sudoers rule allows nothing but two console switches, markdown links |
| `secrets.test.sh` | `setup-secrets.sh`: files created private, pairs agree, never overwritten, nothing printed without a terminal, every prompt rule |
| `check.test.sh` | `check.sh`: pass/fail on container counts and each web page |
| `config.test.sh` | the settings loader (`lib/config.sh`) and `scripts/config.sh`: every line form and type, precedence of the four layers, injection attempts that must run nothing, CRLF/BOM/long lines, secret-looking names, Bash 3.2 safety, and that every default equals the value the scripts used before |
| `render.test.sh` | `render-units.sh`: no drop-in with the default settings, reset-then-set for limits, web ports, exposure and the auto-update label (the other published ports kept), timer schedules (and that they sort after the tracked one), the Prometheus retention flag, the two monitoring files filled in from the settings, only generated files touched, refusals, the services a service pulls in, and (when the machine has Podman 5) the real Quadlet generator merging the result into one limit |
| `modules.test.sh`, `module.test.sh` | the module manifests (valid, wired to real units, one module per unit, the default install is exactly what is in `quadlet/`), what is installed in every starting state (clean, built the README way, partial, stopped, package only), receipts (what they hold, idempotent, never a secret), adoption, and `select` (including the wizard's own settings layer) |
| `lifecycle.test.sh` | `module.sh remove`, `install` and `repair` and `lib/lifecycle.sh`, with a Podman that keeps state: the plan and `--dry-run`, keep-data and delete-data, the typed confirmation, shared images and networks, older layers, links and mount points never crossed, a copy first, dependents refused, removing everything and forgetting the record, an interrupted removal finished by running it again, and asking a person at a terminal |
| `tui.test.sh` | `lib/tui.sh`: colour, Unicode and emoji decisions, widths (an emoji is two columns), wrapping, boxes that are exactly as wide as the window, the number-key list, choose, yes/no, ask, hidden passwords (never echoed), progress; and through a real pseudo-terminal the arrow keys, space, enter, `b`, `q`, `?`, Ctrl-C (exit 130, cursor shown, "Nothing was changed") and colours only on a colour terminal |
| `tailscale.test.sh` | remote access: the installer (package source, install, sign-in with a QR code, never a key or a risky flag, safe to repeat, says so when the phone never approves, refuses root) and the removal in its fixed order (sign out, turn off, remove the package; refuses to cut your own Tailscale connection; hands services back to the home network; never edits your own settings file; leaves a pre-existing package alone; the last step is told to you), with a `tailscale` that keeps state |
| `install.test.sh` | `install.sh` and `scripts/make-release.sh`: a release is a tarball, a checksum file and an installer that knows its version; the installer finds the latest release by itself (including one published with no files attached, using GitHub's archive and printing its checksum), uses a named one with `--version`, explains when no release is published or there is no connection, verifies the checksum when the release has one (and one given by the person), refuses a tampered or missing download, refuses to run as root, never touches a folder it did not make, moves an earlier release aside without touching settings or data, links the command, starts the wizard with the keyboard (and says so when there is none); releases are built in the sandbox and "downloaded" with `file://`, so nothing uses the network or publishes |
| `nextsteps.test.sh` | the "Your turn" list: each live check done, not done and not answering, nothing guessed for what cannot be checked, the address and ports filled in, only installed modules listed, the saved plain-text file (no colour codes), the QR code and its hint, the list at the end of an install, and static checks on every `next-steps.txt` (title, a step, real placeholders, no password or address) |
| `wizard.test.sh` | `brand.conf`; the `dominara` command and its link; the screens on a pretend machine and a saved one (status, the wizard stopping when the hardware refuses, a dry run, saying no, choosing nothing, installing, hardware decisions written to the wizard's own layer, add, remove keeping or deleting data, repair); and the way into the databases (shell, dump, reset-password for Immich and Nextcloud, never printing or passing the password on a command line, config.php edited without needing the database, failure leaves everything unchanged) |
| `probe.test.sh` | the hardware probe and rules against saved machines (`tests/fixtures/machines/*`: the owner's build before and after the low-power encoder, a port clash, a small VM, AMD, NVIDIA, two graphics chips, a Wi-Fi laptop, a Raspberry Pi, an old PC, an unsupported processor): every fact, every decision with its level and effect, the exit code on `refuse`, our own ports not counted as a clash, nothing changed and no sudo |
| `system.test.sh` | the system modules (shared folders, web console, TV box, backups) through `module.sh remove` and `install`, with a pretend root for `/etc` and `/usr/local` and a `sudo`, `apt-get`, `userdel` and `systemctl` that log what they are asked: only added packages go, a package another module needs stays, settings and accounts kept unless the data is deleted, the backup password and drive never touched, installers recorded and never run for real |
| `bootstrap.test.sh` | `bootstrap.sh`: folders, units, configs, address detection, idempotence; the storage check runs first and a failure stops everything; the weekly auto-update timer is installed and switched on |
| `preflight.test.sh` | `preflight.sh` against pretend disks: unassigned LVM space, an unpartitioned tail, a filesystem smaller than its volume, read-only, low space, unmounted fstab drives, dangling links |
| `deploy.test.sh` | `deploy.sh`: dry run, `--apply` order (backup, copy, pre-pull, restart), optional units, secrets created on the server |
| `drift.test.sh` | `drift.sh`: what counts as drift, optional files, secret masking |
| `backup.test.sh` | `backup.sh`: dumps, failure statuses, heat guard, upgrade wait, metrics |
| `restore.test.sh` | `restore.sh`: never overwrites live data, dump checks, the confirmation and the order of a database load |
| `verify.test.sh` | `verify.sh`: restore sampling and byte-for-byte comparison |
| `snapshot.test.sh` | `host-snapshot.sh`: archives, permissions, stamp |
| `restore-server.test.sh` | `restore-server.sh`: plan changes nothing; disaster vs clone identity; `--apply` under a sandbox root |
| `setup-backup.test.sh`, `setup-kodi.test.sh` | the one-time setup scripts: refusals, what gets installed where |
| `kodi-host.test.sh` | the three `/bin/sh` boot scripts of the TV box |
| `gpu-metrics.test.sh` | `gpu-metrics.sh` against a pretend `/sys` |

## Known gaps (honest list)

* Anything that needs a real disk or root cannot run in CI: partitioning in `setup-backup.sh`, `mkfs`, the real `sudo`, and a live
  `systemd`. Those paths are tested up to the point where the script asks the system to act.
* `bootstrap.sh --start` (pulling images and starting services) and the live-mode linger check only run on a real server.
* The Kodi X server, audio and remote behaviour are hardware checks: see `docs/KODI_HARDWARE_CHECKS.md`.
* Line coverage is approximate. `bash tests/run.sh --coverage` (or `--coverage-lines` to list the lines that never ran) makes every script under test write the lines it runs to a trace file (Bash's own `set -x`, switched on through `BASH_ENV` by `tests/cov-init.sh`), then `tests/coverage.sh` prints a per-script table. Nothing is installed. It is not kcov: a line counts as code unless it is blank, a comment, a bare `then/fi/done/}`, a case label, a function header, a continuation line or a here-document body, so treat the percentages as a guide to the gaps. While measuring, `sh` is bash (the Kodi scripts are dash, which cannot write a trace); the static tests still check them as POSIX sh. The biggest gaps are paths that need a real disk (`setup-backup.sh` formatting) and the unit-file comparison in `drift.sh`; `install-grafana-provisioning.sh` has no test yet.

## Adding a test

Add a `test_<what_it_promises>` function to the right file. Prefer asserting an outcome (a file, an exit code, a logged call) over
matching exact wording. When a bug is found, add the test that would have caught it first.
