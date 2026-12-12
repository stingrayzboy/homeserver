# Contributing

Thank you for wanting to help. This is a **community-run, open-source** project that sets up and manages a home server for people who may never have used a terminal. You do not need to write code to help (see the README's "Help make it better"), but this page is for when you do.

## The rules that never bend

1. **Tests run on a Linux machine you can throw away (a VM), never on your own computer.** They use stand-ins for `apt`, `sudo`, `systemctl` and `podman`, and they are built never to touch the real machine (`HS_LC_SYSROOT`, `HS_INSTALLERS`), but run them on a VM anyway. `bash -n script.sh` is fine anywhere.
2. **No secret is ever printed, logged, committed or put on a command line.** Passwords go in files with mode 600, through standard input or the environment. A test must check this for anything that handles one.
3. **Removal keeps data by default.** Deleting needs a typed name. Nothing is removed that a module's manifest or receipt does not name, and a link or a mounted drive is never followed.
4. **Be honest about what is tested.** If you could only test part of something, say which part in the pull request. "Not covered" is a section, not a failure.
5. **The product's name is in `brand.conf`.** Do not write it into new code or text: read `HS_BRAND_NAME` and `HS_BRAND_COMMAND`.
6. **Images come from `quay.io`, then the project's own `ghcr.io`, and `docker.io` only when nothing else publishes them,** and only when it is the same image (the same `linux/amd64` digest).
7. **Commits:** a short imperative subject, a body that explains *why*, and you as the author. Do not bypass the hooks.

## Running the tests

```bash
tests/run.sh                    # everything (a few minutes)
tests/run.sh wizard             # one file (tests/wizard.test.sh)
tests/run.sh --coverage-lines   # an approximate coverage report
```

Read [`tests/README.md`](tests/README.md) first: it says what each file covers and how the pretend machine works.

## Where a change goes

| You want to... | Do this |
| --- | --- |
| **Add or change a module** (a service the server can run) | A folder `modules/<name>/` with `module.conf` (what it owns, its ports, its data) and `next-steps.txt` (what only a person can do). For a container: a `quadlet/<name>.container`. For a system module: an installer in `scripts/setup-<name>.sh` and its packages and files in the manifest. Static tests check the manifest for you (every mounted folder accounted for, every deletable path safe). |
| **Teach the hardware step about a machine** | A fixture in `tests/fixtures/machines/<name>/` (copies of `/proc/cpuinfo`, `/proc/meminfo`, the output of `lspci -nn`, `ss -ltnH`, `ip -o link`, `df -Pk /`, `uname -m`, `systemd-detect-virt`) and a test in `tests/probe.test.sh`. **A new rule needs a new fixture.** |
| **Change what a screen says** | `lib/wizard.sh` or the module's `next-steps.txt`. Write for someone who has never used a terminal: short sentences, what happened, what is safe, what to do next. |
| **Fix a bug** | A test that fails first, then the fix. Most bugs here were found by running on a real machine; say how you found yours. |

## A pull request

- One change per pull request, and say what you ran: the number of tests passing, and what you did **for real** on a machine (not only in tests).
- Say what is **not** covered.
- The longer documents explain the reasons: [`docs/PROJECT_CONTEXT.md`](docs/PROJECT_CONTEXT.md) (everything and why), [`docs/WIZARD_PLAN.md`](docs/WIZARD_PLAN.md) (the wizard's design and how each phase was built) and [`AGENTS.md`](AGENTS.md) (the repo map and rules).

## Using an AI assistant

Fine, and the repo is written to be read by one (`AGENTS.md`). You are still the author and you are responsible for what you submit: read every line, and run it on a VM.
