# Platform plan: one place for the server's settings

**Status:** phase 1 is built (see "Phase 1, as built" in section 5, which lists where it differs from this plan); phases 2 and 3 are still proposals. **Goal:** turn the bootstrap from a set of scripts with settings buried
inside them into a platform installer driven by one small, readable configuration, without a big reorganisation and without anything that needs a
parser to be installed.

## 1. Why

Today the settings of this server are spread through the code:

| What | Where it lives today |
| --- | --- |
| Where data and monitoring live (`~/homeserver`, `~/homelab`) | about 40 literals across scripts and unit files |
| The backup drive, state, dump and snapshot folders | `${BACKUP_MOUNT:-/mnt/backup}` style defaults, repeated in five scripts |
| Backup retention (7 daily, 4 weekly, 12 monthly) | one `restic forget` line in `backup/backup.sh` |
| Backup, verify and update times (03:30, Sunday 05:30, Sunday 04:00) | three timer files |
| How hot the CPU may get during a backup (pause at 88, resume at 80) | defaults inside `backup/backup.sh` |
| Which services start | a hand-typed list in `scripts/bootstrap.sh`, plus `optional/enabled` |
| Ports and who may reach them | `PublishPort=` lines in each unit (LAN for most, `127.0.0.1` for Loki and Alloy) |
| Memory limits | `PodmanArgs=--memory=...` on two of sixteen units |
| Metric and log retention (30 days) | `prometheus.container` and `loki-config.yml` |
| The free space the server needs (20 GB) | defaults inside `scripts/preflight.sh` |

To change one of these you edit code, and nothing tells you what the effective settings are. This plan gives each of them a single named setting
with a documented default that equals today's value, so **the first phase changes no behaviour at all**.

**Not goals:** a new directory layout (section 8), a templating or deployment framework, storing secrets, replacing the quadlet files, or managing
more than one server.

## 2. The format: files Bash reads itself

No YAML, TOML or JSON: reading those from Bash needs a parser (`yq`, `jq`, Python) installed on every server and on the Mac that runs
`deploy.sh`. The format is flat `KEY=value` lines:

```bash
# config/storage.example.conf
BACKUP_MOUNT=/mnt/backup            # path
PREFLIGHT_MIN_FREE_GB=20            # int
RETAIN_DAILY=7                      # int
```

Rules (a loader that enforces them is the heart of phase 1):

1. **Never `source`d, never `eval`ed.** A sourced file can run commands, so a typo or a pasted line could do harm as the user running the
   installer. The loader reads the file line by line, checks every line against a strict pattern, and only then assigns the variable with
   `printf -v`. A line that does not match is an error that names the file and line number; nothing is assigned.
2. **A line is** blank, a `#` comment, or `KEY=value` where `KEY` matches `^[A-Z][A-Z0-9_]*$`. The value is either bare (`[A-Za-z0-9._/:@%+,=~ -]`
   without leading or trailing spaces) or in double quotes with no `"`, `$`, backtick or backslash inside. No command substitution, no variable
   expansion. The one exception is a leading `~/` or `$HOME/`, which the loader replaces with the home folder itself (so the defaults stay
   readable and today's `$HOME/homeserver` is exactly reproduced).
3. **No arrays, no associative arrays.** `deploy.sh` runs on the Mac's Bash 3.2. Lists are space-separated words
   (`SERVICES_ENABLED="jellyfin immich nextcloud"`); per-service settings use a prefixed name (`SVC_LOKI_MEMORY_MAX=1g`).
4. **The example files are the schema.** A key that is not in `config/*.example.conf` is rejected (this catches typos such as
   `BACKUP_MOUT=`). The trailing comment of each example line names its type: `str`, `int`, `bool` (`yes`/`no`), `path`, `size` (`384m`, `1g`),
   `duration` (`30d`, `720h`, `10min`), `calendar` (a systemd `OnCalendar` value, also checked with `systemd-analyze calendar` when present),
   `addr` (an IPv4 address or empty), or `list` of allowed words. The loader checks each value against its type.
5. **The existing environment variable names are the keys.** `BACKUP_MOUNT`, `BACKUP_DUMPS`, `VERIFY_SAMPLE`, `PREFLIGHT_MIN_FREE_GB` and the rest
   already exist and the 300 tests use them. They keep their names and keep winning over the files, so nothing churns.

### Secrets stay out

- Keys whose name contains `PASSWORD`, `SECRET`, `TOKEN`, `KEY` or `CREDENTIAL` are **refused**, unless the name ends in `_FILE`, `_PATH` or `_DIR`
  (so `RESTIC_PASSWORD_FILE=<path>` is fine: it names where the secret is, it is not the secret).
- Committed files are only `config/*.example.conf`. Real values go in gitignored `config/local/*.conf` or `~/.config/homeserver/*.conf`.
- Passwords stay in `~/homeserver/appdata/*/*.env`, mode 600, created by `setup-secrets.sh`, exactly as now. A static test fails the build if a
  committed config file contains a secret-looking key, and `drift.sh` keeps masking secret values in every report.

### Precedence (later wins)

1. `config/<file>.example.conf` in the checkout: the defaults, equal to today's hardcoded values.
2. `~/.config/homeserver/<file>.conf`: this machine's settings, outside the checkout, survives re-cloning.
3. `config/local/<file>.conf`: this checkout's settings (gitignored).
4. The environment: `BACKUP_MOUNT=/x scripts/...`, exactly as the tests and today's knobs work.

`scripts/config.sh` (phase 1) is the one tool for looking at it: `check` validates every file, `show` prints each effective value and which of the
four it came from, `get KEY` prints one value for use in scripts.

## 3. The files and their keys

Names are the existing variable where one exists; **bold** = new (no behaviour behind it today). A blank default means "as today, nothing set".
`phase` is when the setting starts to take effect (section 5).

### `config/host.example.conf`: who this machine is

| Key | Default | Today | Phase |
| --- | --- | --- | --- |
| `HOST_ADDRESS` | *(empty = detect)* | `bootstrap.sh --address`, else the first private LAN address | 1 |
| **`HOST_GPU`** | `auto` (`auto`, `none`, `intel`, `amd`) | `bootstrap.sh` adds the GPU drop-in when `/dev/dri/renderD128` exists | 2 |
| **`HOST_HOSTNAME`** | *(empty = do not check)* | not managed | 1 (checked, never changed) |
| `HOMESERVER` | *(empty)* | `user@ip` that `deploy.sh` and `drift.sh` use, from the Mac | 1 |

### `config/storage.example.conf`: where things are and how much room they need

| Key | Default | Phase |
| --- | --- | --- |
| `BACKUP_DATA_ROOT` | `$HOME/homeserver` | 1 for scripts; **units: see section 7, question 1** |
| **`LAB_ROOT`** | `$HOME/homelab` | same |
| `BACKUP_MOUNT` | `/mnt/backup` | 1 |
| `BACKUP_STATE` / `BACKUP_DUMPS` / `BACKUP_HOST_DIR` | `$HOME/homelab/backup` / `$HOME/backup-dumps` / `$HOME/backup-host` | 1 |
| `BACKUP_PROM_DIR` | `$HOME/homelab/monitoring/textfile` | 1 |
| `PREFLIGHT_MIN_FREE_GB` / `PREFLIGHT_MAX_UNUSED_MB` | `20` / `1024` | 1 |
| `PREFLIGHT_FSTAB` | `/etc/fstab` | 1 |

### `config/services.example.conf`: what runs, with what limits

| Key | Default | Phase |
| --- | --- | --- |
| **`SERVICES_ENABLED`** | `jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy` (exactly the list `bootstrap.sh` starts) | 2 |
| **`SERVICES_OPTIONAL`** | *(empty)*; replaces the untracked `optional/enabled` file | 2 |
| **`SVC_<NAME>_MEMORY_MAX`** | `SVC_LOKI_MEMORY_MAX=1g`, `SVC_ALLOY_MEMORY_MAX=384m`, every other empty (no limit, as now) | 2 |
| **`SVC_<NAME>_CPU_QUOTA`** | empty | 2 |
| **`UPDATE_UNITS`** | `jellyfin` (the units with `AutoUpdate=registry`) | 2 |
| **`UPDATE_SCHEDULE`** / **`UPDATE_RANDOM_DELAY`** | `Sun *-*-* 04:00:00` / `30min` | 3 |

Container images stay pinned in the quadlet files, **not** in config: a pin is reviewed in git, and a test asserts none is `:latest`.

### `config/network.example.conf`: who can reach what

| Key | Default | Phase |
| --- | --- | --- |
| **`PORT_<NAME>`** | `PORT_JELLYFIN=8096`, `PORT_IMMICH=2283`, `PORT_NEXTCLOUD=8081`, `PORT_GRAFANA=3000`, `PORT_LOKI=3100`, `PORT_ALLOY=12345` | 2 |
| **`EXPOSE_<NAME>`** | `lan` for Jellyfin, Immich, Nextcloud, Grafana; `localhost` for Loki and Alloy (`lan`, `localhost`, `tailscale`) | 3 |

Prometheus and node-exporter use host networking and listen where their `Exec=` line says; they join `EXPOSE_*` in phase 3 through their listen
address.

### `config/monitoring.example.conf`

| Key | Default | Phase |
| --- | --- | --- |
| **`PROM_RETENTION`** | `30d` | 3 |
| **`LOKI_RETENTION`** | `720h` | 3 |
| **`SCRAPE_INTERVAL`** | `15s` | 3 |
| **`GPU_METRICS`** | `auto` | 3 |

### `config/backup.example.conf`

| Key | Default | Phase |
| --- | --- | --- |
| **`RETAIN_DAILY`** / **`RETAIN_WEEKLY`** / **`RETAIN_MONTHLY`** | `7` / `4` / `12` | 1 (read by `backup.sh`) |
| **`BACKUP_SCHEDULE`** / **`BACKUP_RANDOM_DELAY`** | `*-*-* 03:30:00` / `10min` | 3 |
| **`VERIFY_SCHEDULE`** | `Sun *-*-* 05:30:00` | 3 |
| `VERIFY_SAMPLE` / `VERIFY_SUBSET` | `20` / *(unset)* | 1 |
| `BACKUP_PAUSE_AT` / `BACKUP_RESUME_AT` / `BACKUP_GUARD_INTERVAL` | `88` / `80` / `10` (the heat guard) | 1 |
| `RESTIC_PASSWORD_FILE` | `$HOME/homeserver/appdata/backup/restic-password` (a path, not a secret) | 1 |

## 4. Where the code goes

```text
config/                     NEW   *.example.conf (committed: defaults and schema); local/ is gitignored
lib/config.sh               NEW   the loader and validator; no other code in lib/ yet
scripts/config.sh           NEW   check | show | get KEY
scripts/, quadlet/, backup/, monitoring/, host/, systemd-user/, env/, docs/, tests/   unchanged names and places
```

**Installed copies need the loader too.** `backup.sh`, `verify.sh` and `gpu-metrics.sh` run from `~/homelab/...` (copied there by
`setup-backup.sh` and the monitoring steps), not from the checkout. `lib/config.sh` is installed to `~/homelab/lib/config.sh` next to them, and the
chosen settings are read from `~/.config/homeserver/` (rule 2 above), which is outside the checkout and therefore always present. A script that
cannot find the loader falls back to its built-in defaults, so a half-installed machine behaves as it does today.

## 5. Phases

Each phase is its own pull request, small enough to review, with the existing 300-test suite as the safety net.

### Phase 1: the model, with no change in behaviour

- `lib/config.sh`, `scripts/config.sh`, `config/*.example.conf` with the defaults above, `.gitignore` for `config/local/`.
- The scripts read their settings through the loader instead of their private `${VAR:-default}` lines (`backup/*.sh`, `preflight.sh`,
  `setup-backup.sh`, `gpu-metrics.sh`, `bootstrap.sh`, `deploy.sh`, `drift.sh`). With no config files present, every script behaves as before.
- `backup.sh` reads `RETAIN_*` (the only new knob with behaviour in this phase).
- **Done when:** the whole suite passes unchanged; new tests cover the loader (below); a golden test proves each default equals the value it replaced;
  `scripts/config.sh check` runs in CI.

#### Phase 1, as built

What was built, and where it differs from the plan above (the differences are on purpose):

- **Three settings files, not six.** `config/host`, `storage` and `backup` exist now. `services`, `network` and `monitoring` are added in the phase
  whose code reads them, so there are no example files full of settings that do nothing.
- **Every key in the example files is read by a script.** A test fails if one is not. Keys listed in section 3 for later phases (`HOST_GPU`,
  `SERVICES_*`, `SVC_*`, `PORT_*`, `EXPOSE_*`, `*_SCHEDULE`, `PROM_RETENTION` ...) are not accepted yet.
- **`LAB_ROOT` and `BACKUP_HOST_DIR` are not keys yet.** The snapshot of `/etc` is written by a root-owned system unit
  (`homeserver-host-snapshot`) that must agree with `backup.sh` on that folder; they are made configurable together in phase 3. Other paths under
  `~/homelab` are individual keys (`BACKUP_STATE`, `BACKUP_PROM_DIR`), so `LAB_ROOT` is not needed for them.
- **`gpu-metrics.sh` is not converted.** Its only setting is an optional command line argument, and the unit passes none.
- **Installed copies stop instead of guessing (section 4 said they would fall back).** A fallback would keep a second copy of every default in
  each script, which is exactly what this change removes. `setup-backup.sh` now installs the loader and the defaults next to the scripts
  (`~/homelab/backup`, `~/homelab/lib`, `~/homelab/config`), and a copy that cannot find them stops with an error before it touches anything.
  A server whose backup scripts were installed before this change keeps running its old copies until `setup-backup.sh` is run again.
- **New behaviour in phase 1:** `RETAIN_*` (the retention, previously typed into `backup.sh`), `HOST_HOSTNAME` (checked by `preflight.sh`, never
  changed), `HOST_ADDRESS` and `HOMESERVER` as settings. Everything else reproduces the old default exactly (a test lists all 20).
- **A mistake in a settings file stops the script before it changes anything**, with the file, the line and what is wrong (section 7, question 3).
- `scripts/config.sh check|show|get` is the one tool for looking at the settings.

### Phase 2, refined after measuring (this replaces the Phase 2 text below it where they differ)

**How a drop-in really merges (tested on Podman 5.7 with the Quadlet generator's `--dryrun`, which is the version Ubuntu 26.04 installs).** A drop-in
*adds* to list keys: a second `PodmanArgs=--memory=2g` after the unit's own `--memory=1g` gives two conflicting flags, and a second `PublishPort=`
publishes both. An **empty assignment first resets the list**: `PodmanArgs=` then `PodmanArgs=--memory=2g --memory-swap=2g` gives exactly one limit.
So every generated drop-in uses *reset, then set*, and only for a key whose wanted value differs from the tracked unit's own.

**Ports are not a one-line change, so phase 2 is split.** A port number also lives in: `scripts/check.sh` (the web checks), `monitoring/prometheus.yml`
(Alloy's 12345 and Loki's 3100), `monitoring/grafana/provisioning/datasources/datasources.yml`, `scripts/drift.sh` (the Grafana checks), the
Jellyfin announce URL written by `bootstrap.sh` into `10-local.conf`, and the Kodi box's `wait-for-jellyfin`. A `PORT_*` setting that changed only the
unit would quietly break monitoring and the health check.

- **Phase 2a** (settings that touch only the unit, the start list and `check.sh`):
  - `SVC_<UNIT>_MEMORY_MAX` and `SVC_<UNIT>_CPUS` for each of the 13 containers (defaults: Loki `1g`, Alloy `384m`, as the units already say; the rest empty);
  - `UPDATE_UNITS` (default `jellyfin`, the unit with `AutoUpdate=registry`);
  - `SERVICES_ENABLED` (default: exactly the list `bootstrap.sh` starts today), which also drives what `check.sh` expects;
  - `HOST_GPU` (`auto`, `none`, `intel`, `amd`).
- **Phase 2b** (one coordinated change): `PORT_*` with every place above following it, and `SERVICES_OPTIONAL` replacing the local `optional/enabled` file.

**Mechanism.**

- `scripts/render-units.sh print UNIT | apply | check` renders `~/.config/containers/systemd/<unit>.container.d/50-config.conf` from the settings, using
  `lib/render.sh`. The file starts with a "generated, do not edit" marker; **it exists only when a setting differs from the tracked unit**, so default
  settings produce no drop-ins at all and the units on a server stay byte-identical to git.
- `bootstrap.sh` runs `apply`. It writes or removes **only files carrying that marker**; every other drop-in (`10-local.conf`, `20-gpu.conf`, yours) is
  never touched.
- **Where the settings live:** on the server (`~/.config/homeserver/`), because that is where `bootstrap.sh` runs. `drift.sh` (run from the Mac) copies the
  renderer to a temporary folder on the server, asks it to `check` the server's drop-ins against the server's own settings, and deletes the folder, the
  same way `deploy.sh` already runs `setup-secrets.sh` there.
- `SERVICES_ENABLED` decides what `bootstrap.sh` **starts**. It never stops a running service that is not listed; it says so and prints the command
  (a server's services are only stopped when its owner says so). `check.sh` works out the containers and healthchecks it should see from the enabled
  services and their `Requires=` chain, so a smaller set is judged against itself, not against 13.
- `HOST_GPU=none` skips the GPU drop-in and its group note; `intel` and `amd` add it when `/dev/dri/renderD128` exists and say so when it does not;
  `auto` is today's detection.

#### Phase 2a, as built

- Keys: `SERVICES_ENABLED`, `UPDATE_UNITS`, `SVC_<UNIT>_MEMORY_MAX` and `SVC_<UNIT>_CPUS` (13 units, 26 keys) in the new `config/services.example.conf`, and `HOST_GPU`
  in `host`. The defaults equal what the unit files and `bootstrap.sh` already said: Loki `1g`, Alloy `384m`, nothing else limited, `jellyfin` auto-updates.
  Two additions to the loader: the type `cpus`, and the word `optional` after a type, which lets a key whose default is a limit be set to empty (no limit).
- `lib/render.sh` and `scripts/render-units.sh print|apply|check` as described above. `bootstrap.sh` runs `apply`, starts exactly `SERVICES_ENABLED`, pulls only
  those images and what they Require, waits for the healthy count those services should reach, and says (never acts) when a running service is not enabled.
  `check.sh` derives its container and healthcheck counts and its web pages from the same list; `drift.sh` ships the renderer to the server in one tar stream
  and has the server `check` its own drop-ins against its own settings.
- `apply` also prints the `systemctl --user restart` line for each service whose drop-in changed: a running container keeps its old limits until restarted,
  and a service is only restarted when its owner says so.

#### Phase 2b, as built

- **Ports.** `PORT_JELLYFIN`, `PORT_IMMICH`, `PORT_NEXTCLOUD`, `PORT_GRAFANA` in the new `config/network.example.conf` (type `port`, 1 to 65535). The
  renderer rewrites only the host side of the unit's own `PublishPort=` and re-emits every other published port unchanged (Jellyfin keeps its discovery
  port `7359/udp`), as one reset-then-set drop-in that shares the file with any limit for that unit. The loader refuses a port that two settings share or
  that the stack already uses (Prometheus 9090, Cockpit 9091, node-exporter 9100, Loki 3100, Alloy 12345, Jellyfin discovery 7359, SSH, Samba).
  What follows a port: `check.sh` (the pages it asks, and the address it prints), the Jellyfin announce URL in `10-local.conf` (a new file gets the port;
  an existing file, which is yours, has only the port on that one line changed, and a note says so), `drift.sh`'s Grafana checks (the port is read from
  the server's own settings), and the Kodi box's Jellyfin address (`setup-kodi.sh` writes a marked `JELLYFIN_URL` line only when the port differs from the
  shipped one, and removes it when the port goes back). The Jellyfin add-on's own server address, inside Kodi, cannot be set from a script: it is typed once.
- **Left out on purpose:** `PORT_PROMETHEUS`, `PORT_LOKI`, `PORT_ALLOY`. They are the monitoring stack's plumbing: Prometheus scrapes Alloy on 12345 and
  Grafana reads Prometheus on 9090 and Loki on 3100 through provisioned files, so moving them means rendering those files too. Their *exposure* (which
  address they listen on) is phase 3.
- **`SERVICES_OPTIONAL`** replaces the local `optional/enabled` file; the file is still read and the two are merged, each name once, so nothing that worked
  stops working. `bootstrap.sh` now installs, pulls and starts the listed optional units (`deploy.sh` and `drift.sh` already knew about them). A unit
  with no `SVC_` settings, which is what every optional unit is, is never given a drop-in. Taking a name out of the list does not remove the installed unit.

#### Phase 3, as built

- **Schedules.** `UPDATE_SCHEDULE`, `UPDATE_RANDOM_DELAY` (services) and `BACKUP_SCHEDULE`, `BACKUP_RANDOM_DELAY`, `VERIFY_SCHEDULE` (backup). A timer whose
  schedule differs from the tracked one gets `<timer>.timer.d/zz-config.conf` (reset `OnCalendar=`, then set; the delay only where it is a setting). The file
  is called `zz-config.conf` because systemd reads drop-ins in name order and the tracked update schedule is `schedule.conf`: a name that sorted earlier would
  lose. A timer is looked after only where it is installed (the update timer once `bootstrap.sh` has put its schedule there; the backup timers once
  `setup-backup.sh` has). The calendar type is checked with `systemd-analyze calendar` when the machine has it.
- **Who may reach a port.** `EXPOSE_JELLYFIN`, `_IMMICH`, `_NEXTCLOUD`, `_GRAFANA`, `_LOKI`, `_ALLOY` = `lan` (all networks, what the units always did),
  `localhost`, or `tailscale` (the machine's Tailscale address; no address is an error). It applies to every port the service publishes, and shares the one
  `PublishPort` reset-then-set with `PORT_*`. Loki and Alloy default to `localhost`, as their units already said. `check.sh` and `drift.sh` ask a
  Tailscale-only service on its Tailscale address. Prometheus and node-exporter use host networking and are not covered.
- **Monitoring policy.** `PROM_RETENTION` is the flag on the one `Exec=` line of the Prometheus unit (a drop-in carries the whole line with that flag
  changed). `LOKI_RETENTION` and `SCRAPE_INTERVAL` live in two config files that `bootstrap.sh` copies: each now has one `# @SETTING` marker on the line that
  holds the value, `render-units.sh install` fills it in (a file with the default settings is byte-identical to the one in git), and `drift.sh` no longer
  compares those two files from the Mac but has the server compare its installed copies with its own settings. The new `promdur` type (15s, 30d, 720h, 1y)
  is what Prometheus and Loki accept, which is narrower than the `duration` type (no `min`).
- **`render-units.sh validate`** works everything out and writes nothing; `bootstrap.sh` runs it first, so a setting that cannot be met stops the run before
  any file is changed.
- **Not done:** `GPU_METRICS` (the GPU exporter's timer is still switched on by hand from the Extras page), exposure of the host-network units, and
  **phase 4, the directory renames**, which the plan always called optional.

### Phase 2: configuration reaches the units

- `bootstrap.sh` renders **drop-ins** from the config into `~/.config/containers/systemd/<unit>.container.d/50-config.conf`: published ports,
  memory and CPU limits, and which services are enabled and started. The tracked `quadlet/*.container` files remain the plain defaults; the drop-ins
  only override. This is the same mechanism `bootstrap.sh` already uses for the Jellyfin address and GPU.
- `optional/enabled` becomes `SERVICES_OPTIONAL`.
- `drift.sh` learns that the expected state is *the tracked file plus the rendered drop-in*.
- **Done when:** with default config the rendered drop-ins are empty or absent and `drift.sh` is unchanged; a changed setting produces exactly
  the expected drop-in and nothing else (tests); a fresh VM built with a non-default config comes up and passes `check.sh`.

### Phase 3: policy

- Backup, verify and update **schedules** and **retention** as generated timer drop-ins; monitoring retention and scrape interval written into the
  Prometheus and Loki settings; network exposure (`EXPOSE_*`) including binding to the Tailscale address.
- **Done when:** each policy change is visible in `drift.sh`, takes effect after one `bootstrap.sh` run, and is covered by a test and one VM run.

### Phase 4 (optional, later): the directory renames in section 8

## 6. How it is tested

- **Loader unit tests (run on macOS Bash 3.2 and on Linux):** every valid form; blank lines and comments; CRLF line endings and a UTF-8 BOM
  (rejected with a clear message); duplicate keys (last wins, and `check` warns); unknown key; wrong type for each type; a secret-looking key
  refused and `_FILE` accepted; **injection attempts** (`$(touch x)`, backticks, `;`, `&&`, `$VAR`, a quote that closes early, a very long line)
  must be rejected without creating the file or running anything; precedence of all four layers; the `~/` and `$HOME/` rule; nothing assigned
  when any line of a file is invalid.
- **Golden defaults:** a test for each moved default asserts the example file's value equals what the script used before (and that the literal
  is gone from the script).
- **Static:** every key a script reads exists in an example file and every example key is read somewhere or marked `reserved`; no committed config
  file holds a secret-looking key; `lib/config.sh` passes `shellcheck` and `bash -n` under 3.2 rules (no `declare -A`, `mapfile`, `${var,,}`).
- **VM:** each phase ends with a real run on a fresh VM (the same build, check and reboot sequence as for the preflight work).

## 7. Open questions (with the proposed answer)

1. **Relocating `~/homeserver` or `~/homelab`.** The unit files mount `%h/homeserver/...` and a drop-in can only *add* a `Volume=`, not change
   one. Until quadlets are rendered from templates, `BACKUP_DATA_ROOT` and `LAB_ROOT` are honoured by the scripts but the units still use the
   defaults, and `check` warns if they differ. *Proposed:* declare them fixed for now; revisit in phase 4 together with the renames, and meanwhile a
   symlink covers the "my data is on another drive" case (`preflight.sh` already checks such links).
2. **Applying a change.** *Proposed:* re-running `scripts/bootstrap.sh` is the one way (it is already safe to repeat); it prints which units
   it changed and which need a restart, and `drift.sh` stays the check that the machine matches.
3. **A bad value in the middle of a re-run.** *Proposed:* `bootstrap.sh` validates all config first (like the storage check) and stops before
   changing anything.
4. **Per-machine vs per-checkout settings.** Both exist (rules 2 and 3) because the repo is cloned on the Mac too, for `deploy.sh`.
   *Proposed:* keep both; `config.sh show` makes the source obvious.

## 8. What the original spec asked for, and where it lands

| Spec | Here |
| --- | --- |
| Central configuration model: host identity, storage locations, enabled services, resource limits, network exposure, backup policy, monitoring policy | Section 3: `host`, `storage`, `services` (enabled services and limits), `network`, `monitoring`, `backup` |
| `config/{host,storage,network,services,monitoring}.yaml` | `.conf`, same names, plus `backup` (the spec lists backup policy but gives it no file). Not YAML, for the reason in section 2 |
| Secrets outside ordinary config files and Git | Section 2: refused by name, only examples committed, passwords stay in `env/` and `appdata/*.env` |
| Evolve the current repository, no large reorganisation | Section 4: two additions (`config/`, `lib/`), everything else keeps its place |
| `bootstrap/`, `deploy/`, `quadlets/`, `scripts/`, `docs/`, `tests/` | `docs/` and `tests/` exist. Bootstrap and deploy are `scripts/bootstrap.sh` and `scripts/deploy.sh`; `quadlet/` is the quadlets. Renaming them touches the wiki, `drift.sh`, the tests and the docs, so it is a separate mechanical phase 4, only if wanted |
| Make the bootstrap an actual platform installer | Phases 1 to 3: it validates the configuration, checks the storage (done: `preflight.sh`), renders it into the units and verifies the result |
