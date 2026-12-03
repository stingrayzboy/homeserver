# AGENTS.md

Instructions for AI coding agents (Claude Code, Cursor, Codex, Copilot and others) helping a person
**build, change or troubleshoot this home server**. Humans: start with [`README.md`](README.md).

## What this repo is

Config and a guide for a home server on a used mini PC: Jellyfin, Immich, Nextcloud, Samba,
Prometheus and Grafana, run as **rootless Podman containers described by Quadlet files** on Ubuntu
Server. The repo is the source of truth for the containers. The person's data is **not** in it.

**Be honest about its limits.** There is no scheduled backup yet. The steps have been run on clean VMs (the second time by a fresh agent following only this file and the README), not on every kind of hardware: AMD and NVIDIA paths are untested. Don't tell the user something is tested when it isn't.

## Ground rules

1. **Read first, then change.** Start every task with read-only commands. Say what you intend to do,
   and wait for a yes before anything that changes the system.
2. **Know which machine you are on.** The user's laptop and the server are different machines. Run
   `hostname` before acting, and never run a server command on the laptop or the reverse.
3. **Ask before anything destructive or hard to reverse:**
   - partitioning or formatting disks, or editing `/etc/fstab`
   - `rm -rf` on anything under `~/homeserver` or `~/homelab` (that is the user's data)
   - `podman system prune`, `podman volume prune`, `podman rm -f` on a database container
   - `sudo apt full-upgrade`, reboots, or anything that takes services down
   - changing Samba, SSH or firewall settings in a way that could lock the user out
4. **Secrets never leave the server or enter git.**
   - Real `*.env` files are git-ignored. Only `env/*.env.example` is tracked, with `CHANGE_ME` values.
   - Never print a secret, commit one, or put one on a command line (it shows in `ps` and history).
   - If the user pastes a password into the chat, don't repeat it or save it, and suggest changing it.
   - Prefer SSH keys. Ask the user to run `ssh-copy-id` themselves.
5. **One change at a time, then verify.** After each step run the check listed for it below.
6. **Stay on the user's own network.** Don't scan or probe machines that aren't theirs. Don't open
   router ports; remote access goes through Tailscale.
7. **Commits:** short imperative subject, a body that explains *why*, and the human user as the only
   author. This repo's convention is no AI co-author or "generated with" trailers.

## Repo map

| Path | Purpose | Notes |
| --- | --- | --- |
| `quadlet/*.container`, `*.network` | One systemd service per container | Edit these, never the generated units |
| `systemd-user/` | Weekly auto-update timer drop-in | |
| `monitoring/prometheus.yml` | Scrape config | Copy to `~/homelab/monitoring/prometheus/` |
| `monitoring/gpu-metrics.sh`, `systemd-user/gpu-metrics.*`, `monitoring/grafana/dashboards/gpu.json` | Intel GPU metrics via node-exporter's textfile folder `~/homelab/monitoring/textfile` (must exist before `node-exporter` starts) | Script to `~/homelab/monitoring/`, units to `~/.config/systemd/user/`, dashboard imported in Grafana |
| `host/` | Samba, smartd and SMART exporter examples | Placeholders: `YOUR_USER`, `YOUR_DISK` |
| `env/*.env.example` | Names of the secrets each service needs | Real files live on the server only |
| `scripts/deploy.sh`, `drift.sh` | Push config and detect hand edits | Need `HOMESERVER=<user>@<ip>`; deploy is a dry run unless `--apply` |
| `docs/RUNBOOK.md` | Rebuild, update and rollback | |

## Things that are different on the user's machine (never assume)

- **Disk name:** `/dev/sda` here. NVMe drives are `/dev/nvme0n1`, and `smartctl` then needs
  `-d nvme` instead of `-d sat`. Check with `lsblk`.
- **Disk size:** the Ubuntu installer's guided LVM layout leaves **about half the disk unallocated** (30.47 GB of 60.95 GB on two installs).
  After the install run `sudo vgs`. If `VFree` is more than a few MB, run `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`
  (tested: online, no downtime). Do it before pulling about 7 GB of images.
- **GPU:** no tracked unit maps a GPU. Detect first (`lspci -nn | grep -i -E 'vga|3d|display'`, `ls -l /dev/dri`, `vainfo`, `nvidia-smi`), then follow
  `docs/HARDWARE_ACCELERATION.md`. Copy a GPU drop-in **only when the device exists** (`renderD128` for Intel and AMD, `nvidia-smi` for NVIDIA): a GPU file on a
  machine without it stops Jellyfin from starting. If you cannot tell which GPU the person wants to use, or there is more than one, **ask them**. "The container started"
  is not success: run the hardware-encode test in that document, and say plainly when you could only test the software path (a virtual machine has no GPU).
- **Network:** the units use `10.89.0.0/24` and `10.89.1.0/24`. Change them if they clash with the
  user's LAN. Jellyfin's public address lives in the `10-local.conf` drop-in, not in the unit.
- **User and paths:** units use `%h` (the home directory), so they follow the user. Samba and the
  runbook use `<user>` and `YOUR_USER` placeholders.
- **RAM:** the reference machine has 8 GB. Immich's machine-learning container is the heaviest part.

## Building the server: phases and how to check each

Do these in order. Don't start a phase until the previous check passes.

| Phase | Do | Check (expect) |
| --- | --- | --- |
| 1. Install Ubuntu Server | Human step: USB installer, OpenSSH enabled, root volume set to the maximum size | `lsb_release -d` shows an LTS; `ssh <user>@<ip>` works; **`sudo vgs` shows `VFree` near 0** (else `lvextend`, see below) |
| 2. Base setup | `apt` update, packages from the README, `enable-linger`, Tailscale | `loginctl show-user $USER \| grep Linger` is `yes`; if you installed Tailscale, `tailscale status` lists the machine (skip this check if the user declined it) |
| 3. Folders | The `mkdir` block in the README | `ls ~/homeserver` shows `data appdata media jellyfin shared` |
| 4. Secrets | Create each env file from its example, `chmod 600` | No `CHANGE_ME` left: `grep -l CHANGE_ME ~/homeserver/appdata/*/*.env` prints nothing; DB passwords match between each pair |
| 5. Validate units | Dry run (below), then copy to `~/.config/containers/systemd/` | Generator exits 0 with no warnings |
| 6. Start | `systemctl --user daemon-reload` then `start` the services | Start these six: `jellyfin immich-server immich-machine-learning nextcloud prometheus grafana` (the rest start as their dependencies). **11** containers, all `(healthy)`, within 3 to 15 minutes depending on the download; the SMART exporter is a 12th, root-level one |
| 6b. Hardware acceleration (optional; needs the containers running) | Detect the GPU, install its host driver, copy at most one GPU drop-in | `vainfo` (or `nvidia-smi`) lists the GPU; `podman exec jellyfin ls /dev/dri` shows the device; the hardware-encode test in `docs/HARDWARE_ACCELERATION.md` prints `frame=` lines. **No GPU or a VM: skip, and say so** |
| 6c. Jellyfin address | Copy `host/quadlet-overrides.example/jellyfin.container.d` into `~/.config/containers/systemd/`, replace `SERVER_IP` in `10-local.conf` (keep `:8096`), restart Jellyfin | Unicast discovery returns the right address: `printf 'who is JellyfinServer?' \| nc -u -w2 <ip> 7359` shows `http://<ip>:8096` |
| 6d. Grafana data source | Add Prometheus at `http://host.containers.internal:9090` (not `localhost`) | `GET /api/datasources` lists one; the target page in Prometheus is up |
| 7. Samba | Copy `host/smb.conf.example`, `smbpasswd -a`, restart `smbd` | `smbclient -L //localhost -U <user>` lists the shares |
| 8. Disk health | smartd and the exporter from `host/` | `sudo smartctl -H /dev/<disk>` says PASSED; the exporter answers on `127.0.0.1:9633` |
| 9. Backups | **Not implemented.** Propose a design and ask. | A restore of one file has actually been tried |

### Validate Quadlet files before installing them (read-only)

```bash
D=$(mktemp -d); cp quadlet/* "$D"/
QUADLET_UNIT_DIRS="$D" /usr/lib/systemd/system-generators/podman-system-generator -dryrun -user 2>&1 \
  | grep -a -i -E 'warn|error|invalid|unsupported' || echo "no problems found"
rm -rf "$D"
```

Use `grep -a`: the output contains bytes grep treats as binary. Limits: it reads only the top-level files, so it ignores `*.d` drop-ins, and it does not flag a bad key placed in `[Install]`. Nothing is installed or restarted.

## Common tasks

### Add a new service

Copy an existing unit as the template and keep these properties: a pinned `Image=` tag (never
`:latest` for anything with a database), a `ContainerName=`, the right `Network=`, bind mounts
ending in `:Z` (SELinux-style relabel, harmless on Ubuntu and required elsewhere), an
`EnvironmentFile=` for secrets, a `HealthCmd=` with `HealthInterval`, `HealthTimeout`,
`HealthRetries` and `HealthStartPeriod`, and `Restart=always` with a generous `TimeoutStartSec=`.

Before you pin or add a healthcheck:
- **Confirm the tag exists.** Docker Hub: `curl -s -o /dev/null -w '%{http_code}' https://hub.docker.com/v2/repositories/<org>/<name>/tags/<tag>` (200 means it exists).
- **Test the health command in the running container first:** `podman exec <name> <command>` and check the exit code is 0. Not every image has `curl` or `wget`.

### Update an image

1. Read the release notes (Immich and Nextcloud migrate their databases; Nextcloud must go one major
   version at a time).
2. Make sure there is a backup you can restore. If there isn't, say so and stop.
3. Change the tag in `quadlet/`, validate (above), commit, deploy, and watch `podman ps` until healthy.
4. Roll back by reverting the commit and redeploying. A database that already migrated can't go back:
   restore the backup.

### Diagnose an unhealthy or crashing container

```bash
podman ps -a --format '{{.Names}}\t{{.Status}}'
podman inspect <name> --format '{{.State.Health.Status}}'
journalctl --user -u <name> -n 100 --no-pager
podman logs --tail 100 <name>
loginctl show-user $USER | grep Linger        # must be yes, or nothing starts after a reboot
```

`podman inspect` shows `RestartPolicy: no` for Quadlet containers. That is expected: systemd does the restarting.

### Check for hand edits

`export HOMESERVER=<user>@<ip>; scripts/drift.sh` exits 1 and prints a diff when the server no longer matches git.

## Mistakes already made (don't repeat them)

These came from running this guide on a clean VM:

- **`podman exec` is not a test of a `HealthCmd`.** `exec` skips the shell step Quadlet adds, so a command with nested
  quotes passes under `exec` and then fails as a real healthcheck (`Unterminated quoted string`). Deploy to a test
  machine and check `podman inspect <name> --format '{{.State.Health.Status}}'`. Prefer commands with no quoting.
- **A bind-mounted folder you create is owned by "container root".** Images that run as another user (Prometheus is 65534,
  Grafana is 472) can't write to it. `podman unshare chown -R <uid>:<gid> <dir>` fixes it.
- **Files the containers own are invisible to your user.** `du`, `ls` and plain `restic` get "permission denied", and `du`
  reports **4 KB** for a folder it couldn't open. Measure and back up through `podman unshare`.
- **A restic warning is not success.** "at least one source file could not be read" means an incomplete backup.
- **`Network=host` needs a reason.** It shares the machine's whole network. Use it only when the container must see the host's own
  interfaces (node-exporter) or reach a host-loopback service (Prometheus here), and write the reason in the unit. Otherwise publish ports.
  A container on its own network reaches host services through `host.containers.internal`, but **not** ones bound to `127.0.0.1`.
  Moving a container off the host network breaks any config that says `localhost` (Grafana's data source did).
- **After moving a container off the host network, test `localhost` AND `127.0.0.1`.** With Podman 5.7's pasta the port is published on
  IPv4 and IPv6 regardless of a `0.0.0.0:` prefix. If the app has IPv6 off, `localhost` (which tries `::1` first) gets a *reset*, and curl does
  not fall back. I once claimed a fix for this without testing it, and it did nothing.
- **A LAN broadcast reaches every machine that answers it.** Verify discovery by sending to the intended server's address, not the broadcast
  address: my first check was answered by the test VM.
- **Never print a diff of unit files without masking.** `drift.sh` once printed a password line. It now masks any name containing `PASSWORD`, `PASSWD`, `PASS`, `PW`, `SECRET`, `TOKEN`, `KEY` or `CREDENTIAL` (and `--password`-style flags). It was itself briefly wrong (it said "no drift" when there was drift) until tested against a planted difference.
- **Test the failure path of a checking tool.** Plant a difference and confirm it is reported and the exit code is non-zero.
- **`Restart=always` needs `RestartSec=`.** Without it a crash loop trips systemd's start limit and the unit stays dead.
- **Quadlet drop-ins add to list settings.** Repeating `GroupAdd=keep-groups` (or `AddDevice`, `Volume`) in a drop-in and in the
  base unit makes Podman refuse to start the container. Keep machine-specific lines out of the tracked unit.
- **`Requires=` propagates restarts.** Restarting a database restarts its app. Restart a group in one `systemctl` command.
- **Don't trust a metric from a tool that returned no error.** A poller written in Python silently got `No route to host` in
  one environment while `curl` worked, and every "outage" was bogus. Look at the raw samples before reading the summary.
- **In zsh, never name a variable `path`.** It is tied to `PATH`, and `read n p path` wipes your command path.
- **A script piped to `bash -s` shares stdin with its commands.** A `podman` call inside can swallow the rest of the script. Copy it to the machine and run `bash file </dev/null`.

- **zsh doesn't split `$VAR` into words.** Putting `ssh -o A -o B host` in a variable and running
  `$VAR` fails. Use a shell function, or run the script under `bash`.
- **Run multi-line remote scripts as `ssh host 'bash -s' < script.sh`**, not as a long quoted string.
- **Redacting output by pattern can hide a secret you then commit.** A password sat in plain text in
  a unit file and was masked on screen but would have been committed. Search for known secret
  values across the whole repo and history (`git log -p --all | grep`) before every push.
- **Don't claim monitoring is missing without checking.** Look at running services, systemd units
  (including root-level ones in `/etc/containers/systemd/`) and the Prometheus targets first.
- **A green `podman ps` is not a working feature.** Say "the service is up", not "photo backup works",
  unless you tested the feature.

## Prompts a human can paste

- *"Read AGENTS.md and README.md. Check whether my server is ready for step 5. Only run read-only commands, and tell me what you would change."*
- *"My `<service>` container is unhealthy. Diagnose it with read-only commands and show me the likely cause before changing anything."*
- *"Add `<service>` to this repo following AGENTS.md: pinned tag, healthcheck tested with podman exec, validated with the Quadlet dry run. Show me the diff."*
- *"Design a backup for `~/homeserver/data` and `appdata` to a USB drive plus an offsite copy. Don't install anything yet; propose it and the restore test."*

## For agent tools

Most current agent tools read `AGENTS.md` from the repo root. Claude Code reads `CLAUDE.md`, which
here simply imports this file. If your tool does neither, tell it to read this file first.
