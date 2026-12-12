# Project context: everything we know about this project

**What this file is.** One place that explains the project end to end: what it is, who it is for, how it is built, why each decision was made, what was learned the hard way, and where it is going. It is written for a new person or a new AI agent who has to pick the work up cold. Detail lives in the other documents; this file says where to find it and keeps the reasoning that would otherwise be lost in chat history.

**Status of this file:** written on 12 December 2026 and brought up to date the same day, after every wizard phase (W0 to W7) was built. Phases W3 to W7 are in open pull requests until the owner merges them. If it disagrees with the code, the code wins; fix this file.

**Contents**

1. [The project in one page](#1-the-project-in-one-page)
2. [Who is involved and how we work](#2-who-is-involved-and-how-we-work)
3. [The hardware and the real server](#3-the-hardware-and-the-real-server)
4. [Architecture](#4-architecture)
5. [The settings system](#5-the-settings-system)
6. [Modules, receipts and the lifecycle engine](#6-modules-receipts-and-the-lifecycle-engine)
7. [The wizard: what it will be](#7-the-wizard-what-it-will-be)
8. [How it is tested](#8-how-it-is-tested)
9. [Decision log: what we chose and why](#9-decision-log-what-we-chose-and-why)
10. [Lessons: what went wrong and what it taught us](#10-lessons-what-went-wrong-and-what-it-taught-us)
11. [Roadmap and open items](#11-roadmap-and-open-items)
12. [Rules that never bend](#12-rules-that-never-bend)
13. [History: how we got here](#13-history-how-we-got-here)
14. [Glossary](#14-glossary)
15. [Where to find things](#15-where-to-find-things)

---

## 1. The project in one page

**What it is.** Configuration, scripts and a guide for running a **home server on a used mini PC**: your movies, photos and files on hardware you own, reachable from any device, optionally doubling as a TV box. It runs:

| Job | Software | Port |
| --- | --- | --- |
| Movies, TV, music | Jellyfin | 8096 |
| Phone photo backup | Immich (server, machine learning, PostgreSQL with vector search, Valkey cache) | 2283 |
| Your own "Google Drive" | Nextcloud (with PostgreSQL and Valkey) | 8081 |
| Metrics and charts | Prometheus, Grafana, node-exporter | 9090, 3000 |
| Logs | Loki, Alloy (reads the systemd journal) | 3100, 12345 (both local only) |
| Shared folders on the network | Samba (not a container) | 445 |
| Web console | Cockpit (not a container) | 9091 |
| TV box | Kodi as an appliance (not a container) | none |
| Remote access | Tailscale (not a container) | none |
| Backups | restic to a USB drive, with a weekly restore test | none |

That is 13 containers plus the system pieces.

**How it runs.** Rootless **Podman** containers described by **Quadlet** files, so systemd (the machine's own service manager) starts, orders, restarts, logs and health-checks them. No always-on root daemon. The repository is the source of truth for the containers; **the person's data is never in it.**

**Who it is for.** A person who wants their own server and may never have used a terminal. The long-term product is a **guided wizard** (`dominara`) that asks plain-language questions, installs only what the person chose, tells them exactly what to do in the browser or on their phone, and can add, repair and **cleanly remove** any of it later.

**Name.** The product and its permanent command are called **dominara** (decided 12 December 2026). The repository, the settings folder (`~/.config/homeserver`), the backup units (`homeserver-backup.*`) and the data folders (`~/homeserver`) keep the old word for now: renaming them is a separate, optional migration. The name is one setting (`brand.conf`, built in phase W5), never hard-coded in new code.

**Where it stands.**
- The server runs on the owner's real machine (13 containers) and the install has been followed from a blank VM several times, including once by an AI agent given only the README.
- The **settings system** (one place for every setting) is built and merged.
- The **module system** and the **lifecycle engine** (install, repair, remove, with data kept by default) are built for every module, including remote access (Tailscale).
- **The wizard is built:** the terminal library, the hardware probe and its rules, the `dominara` command (`status`, `next`, `add`, `remove`, `repair`, `db`, `probe`, `module`), the guided "Your turn" list with live ticks, and the one-line installer and release tooling. It has been run end to end, with real arrow keys, on a clean VM.
- **Still needed from a person:** the Tailscale sign-in has been verified up to the phone, not through it (it needs the owner's phone and account); no release is published yet; and the real trial with someone who has never used a terminal has not happened.

---

## 2. Who is involved and how we work

| Role | Who | What they do |
| --- | --- | --- |
| Owner, author, decision maker | **Faraz Noor** | Every commit is theirs. Decides scope, names, trade-offs; does the steps only a person can (a phone sign-in, a USB drive, the real server) |
| AI assistant | Claude Code | Designs, writes code and tests, validates on the test VM, opens pull requests. It does **not** sign commits as itself: the repo convention is the human as the only author, with no AI trailer or label |
| Real server | The owner's mini PC at home | Runs the services for real. **Never touched without being asked.** |
| Test VM | A fresh Ubuntu Server VM, rebuilt whenever needed | Where every test and every real-machine check runs. **Tests never run on the owner's laptop.** |
| GitHub | `stingrayzboy/homeserver` (code) and its wiki (the long guide) | CI runs the whole suite on every pull request |

**The working loop, which has held for every phase:**

```mermaid
flowchart LR
    A["Plan in a document<br>owner approves"] --> B["Build one phase<br>on its own branch"]
    B --> C["Tests on the test VM<br>never on the laptop"]
    C --> D["Run it for real on the VM<br>real apt, systemd, Podman"]
    D --> E["Fix what the real machine<br>showed, add a test for each"]
    E --> F["Pull request with results<br>and an honest 'not covered' list"]
    F --> G["CI green, rebase-merge"]
    G --> A
```

Step D matters more than it looks: **every phase so far had at least one bug that the pretend-machine tests could not see** (section 10).

---

## 3. The hardware and the real server

| Part | The owner's build |
| --- | --- |
| Machine | HP EliteDesk 800 G4 Desktop Mini (65 W), a used business mini PC |
| CPU | Intel Core i5-8500T, 6 cores, with Intel graphics (hardware video decode and encode) |
| Memory | 8 GB (about 7 GB usable) |
| Storage | One 480 GB SATA SSD |
| Network | Wired Ethernet; Tailscale for away-from-home |
| Temperatures | 30 to 60 degrees C idle; about 66 to 69 playing a film through Kodi; a few seconds near 90 when all 13 containers start at boot |

**Why a used business mini PC:** cheap, quiet, 10 to 35 W, Intel graphics that Jellyfin and Kodi can use, and easy to find. The buying guide in the wiki lists what to check before buying.

**What is and is not verified** (be honest about this; do not tell anyone something is tested when it is not):
- Verified on the real server: all 13 containers, Jellyfin played from an Xbox and from Kodi, Intel hardware transcoding, Cockpit, the Kodi TV box on 1080p H.264.
- Verified only on VMs: the backup and restore tooling, the whole install from blank, and every lifecycle phase.
- **Not tested anywhere:** AMD and NVIDIA GPU paths, 4K/HEVC/HDR in the TV box, a real USB remote, HDMI-CEC, an Immich phone backup end to end, a Nextcloud sync, the backup on the real server (see the incident below).

**The thermal incident (4 December).** The first backup shut the real server down twice (a hardware thermal cut). The owner chose **not** to cap the CPU; the cooling is the open fix. A GPU transcode alone also reached 94 to 100 degrees C until Intel's low-power encoder (HuC) was enabled, which brought it to about 86. The backup is therefore **not running on the real server** today.

---

## 4. Architecture

### 4.1 The big picture

```mermaid
flowchart TB
    subgraph Devices["Your devices"]
        Phone["Phone: Immich, Nextcloud, Jellyfin apps"]
        PC["Mac or PC: Samba shares, browser"]
        TV["TV: Kodi on this machine, or Xbox and others via Jellyfin"]
    end

    subgraph Server["The mini PC (Ubuntu Server LTS)"]
        direction TB
        subgraph Containers["Rootless Podman containers, one Quadlet file each"]
            JF["Jellyfin"]
            IM["Immich + ML + PostgreSQL + Valkey"]
            NC["Nextcloud + PostgreSQL + Valkey"]
            MON["Prometheus, Grafana, Loki, Alloy, node-exporter"]
        end
        subgraph System["System services (apt packages)"]
            SMB["Samba"]
            CK["Cockpit"]
            KODI["Kodi appliance + its own user"]
            TS["Tailscale"]
            BK["restic backup + timers"]
        end
        SD["systemd: starts, orders, restarts, logs, health-checks everything"]
        DATA[("~/homeserver: your data<br>~/homelab: monitoring config")]
    end

    Phone -->|"LAN or Tailscale"| Containers
    PC --> SMB
    TV --> JF
    KODI --> JF
    Containers --- DATA
    SMB --- DATA
    BK -->|"nightly, encrypted"| USB[("USB drive")]
    SD --> Containers
    SD --> System
```

### 4.2 Why Podman and Quadlet (and not Docker Compose)

- **Rootless, no always-on root daemon.** A compromised container is a normal user's problem, not root's.
- **systemd does the supervising.** After a power cut the machine comes back by itself, in the right order, with health gates. Compose is better for quick portable one-file setups; a server that must recover alone is where systemd-managed units earn their keep.
- **Same images as Docker.** Nothing is lost by choosing Podman.
- The units use `%h` (the home folder) so they follow whoever the user is.
- **Pinned image tags, never `:latest`** for anything with a database; the update path is deliberate (see the update procedure in `AGENTS.md`).

### 4.3 Where images come from (decided 12 December 2026)

The project is **community-run and open source only**, and Docker Hub has drifted away from that. The rule, recorded in `AGENTS.md`:

1. **quay.io** first,
2. else **the project's own ghcr.io**,
3. **docker.io only when nothing else publishes the image.**

A switch is only made when the image is **the same bytes**: the linux/amd64 manifest digest must match the one already in use, and an existing `@sha256:` pin is kept only if it also resolves in the new registry. Done: Prometheus and node-exporter (quay.io), Jellyfin and Valkey (ghcr.io; Immich's Valkey pin is the same manifest list there). Still on docker.io because nothing else publishes them: Grafana, Loki, Alloy, Nextcloud, PostgreSQL (the CentOS PostgreSQL on quay.io is not a drop-in).

### 4.4 Networks and exposure

- Containers sit on small private Podman networks (`10.89.0.0/24`, `10.89.1.0/24`; change them if they clash with your LAN). Some containers use the host network on purpose where a private network breaks them (Prometheus is the documented example; the network audit in the wiki says which and why).
- Loki and Alloy have **no login**: they listen on localhost only.
- Each web port is a setting, and `EXPOSE_<SERVICE>=lan|localhost|tailscale` decides who may reach it. **No router port is ever opened:** remote access is Tailscale only.
- A stock Ubuntu Server has no firewall; Cockpit listens on every interface. Never forward 9091.

### 4.5 Data layout (what is yours)

| Path | What | Removal keeps it? |
| --- | --- | --- |
| `~/homeserver/media/*`, `~/homeserver/jellyfin` | Movies, TV, music, Jellyfin settings | Yes, unless you delete it |
| `~/homeserver/data/photos`, `~/homeserver/appdata/immich` | Photos, Immich database and passwords | Yes |
| `~/homeserver/data/nextcloud`, `~/homeserver/appdata/nextcloud` | Files, database, passwords | Yes |
| `~/homeserver/appdata/backup` | The backup encryption password | **Always** |
| `~/homelab/monitoring/*` | Prometheus, Grafana, Loki data and config copies | Data yes, config copies no |
| `~/.config/containers/systemd` | The Quadlet unit files and their drop-ins | Removed with the module |
| `~/.config/homeserver` | Settings, receipts, removal markers, logs | Machine-wide, kept |

---

## 5. The settings system

**Goal:** one place for every setting that used to be buried in scripts (about 40 hard-coded paths, retention numbers, ports, memory limits, times). Phase 1 changed no behaviour; later phases made the settings reach the units.

**Format.** Flat `KEY=value` lines read by Bash itself, **never `source`d or `eval`d**, matched against a strict pattern. No YAML, TOML or JSON, because reading those from Bash needs a parser installed on every server and on the Mac that runs the deploy script. A line that is not valid is refused with its file and line number. **Secrets are refused** in these files.

**Six groups, 68 settings:** `host`, `storage`, `backup`, `services`, `network`, `monitoring`. The defaults and the list of allowed settings live in `config/*.example.conf`.

**Precedence (later wins):**

```mermaid
flowchart LR
    D["1 defaults<br>config/*.example.conf"] --> W["2 wizard<br>~/.config/homeserver/wizard/"]
    W --> M["3 this machine<br>~/.config/homeserver/*.conf"]
    M --> C["4 this checkout<br>config/local/ (not committed)"]
    C --> E["5 environment"]
```

The wizard's layer (2) exists so the wizard can write and delete its own answers **without ever editing a file the person owns**; the person's own files still win. `scripts/config.sh show` labels where each value came from.

**How settings reach the machine.** `scripts/render-units.sh` writes small **generated drop-ins** next to the unit files (limits, ports, exposure, update units and schedules, retention) only when a value differs from git. Generated drop-ins start with the marker `# Generated by scripts/render-units.sh`, which is how the engine tells them from a person's own (`10-local.conf`, `20-gpu.conf`). A limit or a port needs a restart; bootstrap prints the exact line and **never restarts or stops anything itself.**

**Safety checks around it:** `scripts/preflight.sh` is a read-only storage gate (the Ubuntu installer's default layout leaves about half the disk unallocated; it catches that, a read-only disk, a drive in fstab that is not mounted, under 20 GB free), and bootstrap refuses to go on until it passes.

Detail and the reasons for each choice: `docs/PLATFORM_PLAN.md`.

---

## 6. Modules, receipts and the lifecycle engine

### 6.1 Modules

A **module** is the unit of choosing, installing, describing, testing and removing. Each is a folder `modules/<id>/module.conf` in the same flat format. Adding a service means adding a folder, not editing a script.

| Module | What the person gets | Kind | Needs |
| --- | --- | --- | --- |
| `media` | Jellyfin | container | |
| `photos` | Immich (with its database and cache) | container | |
| `files` | Nextcloud (with its database and cache) | container | |
| `monitoring` | Prometheus, Grafana, Loki, Alloy, node-exporter | container | |
| `settop` | Kodi TV box | system | `media` |
| `nas` | Samba shares, disk-health tools | system | |
| `console` | Cockpit web console | system | |
| `remote` | Tailscale | system | |
| `backup` | restic backups to USB | system | |

A manifest says what the module owns: its units, folders, secrets, ports, **data paths** (kept unless deleted), **config paths** (always removed), who shares its data, how to detect it on a machine that was set up by hand, and for system modules its installer, packages, root-owned files, settings, accounts and what must never be deleted. **Static tests check every manifest**: every folder a unit mounts must be named, every deletable path must be inside the project's folders, and every root-owned path must be a specific file under `/etc` or `/usr/local`.

### 6.2 Receipts: how the engine knows what is its own

When a module is installed, a **receipt** (`~/.config/homeserver/receipts/<id>.receipt`) records the units, drop-ins, images, networks, folders, secret files, system files, timers and packages. Removal only ever touches what a manifest or receipt names. Three kinds of knowledge:

| Source | Meaning | Effect on removal |
| --- | --- | --- |
| `installer` | The engine ran the installer and recorded which packages were already there first (`receipts/<id>.pre`) | Packages it **added** may be removed |
| `inferred` | Built from what is on a machine set up by hand (the README way) | Packages are **unproven**: kept unless `--remove-packages` |
| none | A package is present but nothing of ours | "Nothing set up by this project": left completely alone |

Other state files: `removing/<id>.state` (an interrupted removal, so re-running finishes it), `removed/<id>` (a module taken off with its settings kept, so it no longer looks installed, and a later `--delete-data` can finish the job), `removals.log`.

### 6.3 The removal engine

```mermaid
flowchart TD
    P["THE PLAN: every step, in order<br>(--dry-run stops here)"] --> Q{"Confirmed?<br>--yes or a person at a terminal"}
    Q -->|no| X["Nothing changed"]
    Q -->|yes| DD{"Delete data?"}
    DD -->|"yes: type the module name<br>or --confirm-delete"| CP["optional checked copy first<br>--copy-to DIR"]
    DD -->|"no (the default)"| S1
    CP --> S1["1 stop units and timers"]
    S1 --> S2["2 remove containers"]
    S2 --> S3["3 drop-ins: generated go,<br>yours stay unless data deleted"]
    S3 --> S4["4 unit files, unused network files,<br>stop the network's service"]
    S4 --> S5["5 images and older layers,<br>both name spellings,<br>kept while another unit uses them"]
    S5 --> S6["6 Podman networks"]
    S6 --> S6b["6b system modules: root-owned files,<br>only receipt-proven packages,<br>accounts and settings per mode"]
    S6b --> S7["7 take it out of the wizard's choice"]
    S7 --> S8["8 config copies"]
    S8 --> S9["9 data: kept, or deleted<br>(never a link, never across a mount)"]
    S9 --> S10["10 forget the receipt, log it"]
    S10 --> S11{"11 verify nothing is left"}
    S11 -->|"all clear"| OK["Done, marker removed"]
    S11 -->|"LEFT: lines"| BAD["Exit 1, marker kept:<br>run it again to finish"]
```

**Commands** (`scripts/module.sh`, to become `dominara ...` in W5): `list`, `status`, `adopt`, `receipt`, `select`, `install`, `repair`, `remove`; options `--dry-run`, `--yes`, `--keep-data` (default), `--delete-data --confirm-delete ID`, `--copy-to DIR`, `--all` (dependents first), `--forget`, `--remove-packages`, `--autoremove`.

**Safety rules, all tested:**
- Only paths a manifest names; inside `~/homeserver`, `~/homelab` or `~/backup-host`; no `..`.
- A symlink, or a mount point at or under a data folder, is **left alone**, reported as `LEFT`, and the exit code is 1.
- Media folders are kept while the shared-folders module is installed.
- A module another installed module needs cannot be removed (the TV box needs media).
- The person's own `SERVICES_ENABLED` is never overwritten; they are told.
- Shared images and networks are counted from the installed units and kept until the last user goes; images are compared by repository and tag, because Podman keeps `repo:tag` and `repo@digest` as two images.
- `sudo` steps are marked in the plan and `sudo` is asked once, before anything changes.
- **Never touched: the backup drive, its repository, the encryption password file.**
- Tailscale has its own fixed order: refuse to cut the connection you are using, sign out then turn it off, hand services back to the home network, remove the package and source, and tell the person to delete the machine from their admin page.

---

## 7. The wizard: what it will be

Full design and, per phase, what was actually built: **`docs/WIZARD_PLAN.md`** (about 600 lines, with screens; sections 10b to 10j are "as built"). The essentials:

**Three starting points.** A *clean* machine (install the chosen modules), a machine *partly set up* (show "Your server today", offer Add, Change, Repair, Remove), or a machine built *the README way* (adopt it by building inferred receipts, then the same menu).

**The questions are about goals, not software** ("Stream my movies", "Back up my family's photos", "Replace Google Drive", "Share folders", "A web page to manage the server", "Reach it when I am away"). Each goal switches on modules. Choosing nothing is refused with an explanation.

**A hardware step** probes the machine (memory, disk, GPU, ports in use), applies a small rule set (for example "photos warn under 8 GB", "Intel graphics: use the low-power encoder"), and shows the result in plain words before changing anything.

**Passwords.** Database passwords are **generated, never typed**, and never shown unless asked. There is a supported way in (`dominara db shell|dump|reset-password`) because a generated password nobody knows must never lock the owner out. Only the passwords a person actually uses (Samba, the backup) are theirs to choose.

**The part only the person can do** (browser or phone) is a generated, checkable **next-steps** checklist, written to a file on the server, with live checks and a QR code.

**Terminal experience.** Pure Bash, no extra packages: banner, boxes, colours with fallbacks (`NO_COLOR`, narrow windows), checkbox lists, yes/no, hidden password prompt, progress and spinner, each tested through a pseudo-terminal.

**Distribution.** A one-line install from a release with a checksum, on Ubuntu Server LTS x86-64 first.

**Removal in the wizard.** "Remove everything the wizard manages, or choose modules?" Then for each module "remove it, keep my data" (default) or "remove it and delete its data" (typed name, sizes shown, optional copy first). The engine in section 6 is exactly what these screens will call.

**Tailscale gets a first-class lifecycle**, because remote access that cannot be turned off cleanly would be worse than none. Install shows a sign-in link for the person's phone. Removal, in order: warn if they are connected *through* Tailscale; log out so the machine's key stops working; put any service bound to the Tailscale address back to a reachable setting; remove the package and source; **tell them to delete the machine on their Tailscale admin page** (logging out stops access but the entry stays in their account). Testing needs the owner's phone.

---

## 8. How it is tested

**The rule: tests run only on the test VM, never on the owner's laptop.** (The laptop is managed by the owner's employer; nothing new is installed there, and the VM has exactly the environment the project targets.) Syntax checks with `bash -n` are fine anywhere.

- **Harness:** a small pure-Bash framework (`tests/lib.sh`), one `*.test.sh` per area, run with `tests/run.sh` (also `--coverage-lines` for an approximate line-coverage report).
- **Pretend machine:** stand-ins for `systemctl`, `podman`, `apt-get`, `sudo`, `userdel`, `dpkg-query`, `mountpoint`, `findmnt` that keep state in files and log what they were asked (`tests/lib_lifecycle.sh`). The real manifests, units and scripts are used; only the machine is pretend.
- **Isolation, enforced:** every test gets an empty pretend root for `/etc` and `/usr/local` (`HS_LC_SYSROOT`) and harmless stand-ins for every installer (`HS_INSTALLERS`). A test can never read the real machine or run a real installer. (This rule exists because a test once did, on the VM.)
- **Static tests** check invariants across the repo: no script keeps a private default for a setting, every mounted folder is accounted for in a manifest, every deletable path is safe, shellcheck is clean.
- **Pseudo-terminal tests** (`tests/pty_run.py`) drive the interactive prompts (y/n, typed names).
- **Numbers today:** 591 passing, 0 failing, 1 skipped (a GPU-dependent guard); approximate line coverage 90.7% (the lifecycle engine 100%).
- **CI:** GitHub Actions runs the suite on every pull request.
- **Then the real machine.** After the tests pass, each phase is run for real on the VM (real apt, systemd, accounts, Podman) and the results go in the pull request, with an honest "not covered" list.

---

## 9. Decision log: what we chose and why

| # | Decision | Why | Where |
| --- | --- | --- | --- |
| 1 | Podman + Quadlet, rootless | No root daemon; systemd supervises; recovers alone after a power cut | wiki: Why Podman and Quadlet |
| 2 | The repo holds config, never data or secrets | Safe to publish; real `.env` files are git-ignored; scripts print no secrets | `AGENTS.md` rules 4 |
| 3 | Flat `KEY=value` settings read by Bash, never sourced | No parser to install; no code execution from a config file; works on the Mac that runs deploy | `PLATFORM_PLAN.md` |
| 4 | Generated drop-ins with a marker, never edit generated units | The engine can tell its files from the person's; settings reach units without a templating framework | `PLATFORM_PLAN.md` |
| 5 | Phase 4 (renaming directories) not done | Risk without benefit; the folder is already a variable | `PLATFORM_PLAN.md` |
| 6 | Bootstrap never restarts or stops anything | A config change must not cause a surprise outage; it prints the one command instead | settings docs |
| 7 | Storage gate before any install | The installer's default layout wastes half the disk; discovered on two real installs | `preflight.sh` |
| 8 | Engine first, screens later | Removal is the riskiest code; prove it before anything pretty depends on it | `WIZARD_PLAN.md` section 10 |
| 9 | Modules are folders with a manifest | Add a service by adding a folder; one description drives install, status, removal | `WIZARD_PLAN.md` section 3 |
| 10 | Receipts; removal touches only what is named | "Clean" is only safe if it is bounded; unproven packages are asked about, not removed | `WIZARD_PLAN.md` section 8.1 |
| 11 | Data is kept by default; deleting needs the typed name; optional checked copy first | The worst outcome is losing a family's photos; the default must be safe | owner, Dec 2026 |
| 12 | Removal offered as "everything or choose modules", each with or without data | The owner's explicit requirement | owner, Dec 2026 |
| 13 | Adopt README-era installs by inferring receipts | The owner's real server was built by hand and must be manageable | owner, Dec 2026 |
| 14 | `apt remove` only packages the wizard added | Never remove something the owner installed for another reason | owner, Dec 2026 |
| 15 | Podman clean-up includes container, image, layer history, networks, volumes, with sharing respected | Owner: "most services are podman, so container removal, image purge, history purge" | owner, Dec 2026 |
| 16 | DB passwords generated, never typed, with a `db shell/dump/reset-password` way in | Nobody should invent a database password; but the owner must never be locked out | owner, Dec 2026 |
| 17 | Tailscale tested by phone sign-in, never a stored key | No credential is ever handed over or stored | owner, Dec 2026 |
| 18 | "Image Backups" means Immich photo backup plus pruning Podman images on removal | Clarified by the owner | owner, Dec 2026 |
| 19 | Pure Bash terminal UI | No dependency to install; the same tooling as everything else | `WIZARD_PLAN.md` |
| 20 | The wizard has its own settings layer | It can write and delete its answers without touching the person's files | `WIZARD_PLAN.md` section 8.5 |
| 21 | Ubuntu Server 26.04 on x86-64 first | Narrow, testable target; widen later | plan defaults |
| 22 | One brand setting; the product and command are **dominara** | The owner will market it under that name; the old word must not be scattered through new code | owner, 12 Dec 2026 |
| 23 | Images: quay.io, then project ghcr.io, docker.io last, only for identical bytes | Community-supported, open source only; Docker Hub has drifted | owner, 12 Dec 2026 |
| 24 | Tests only on the VM; never touch the real server unasked | The laptop is employer-managed; the real server holds real data | owner |
| 25 | Commits authored by the human only, no AI attribution | Repo convention | `AGENTS.md` rule 7 |
| 26 | Rebase-merge, one pull request per phase, each tested on a fresh VM | Linear history; every phase independently reviewable | working practice |
| 27 | W1 split: W1a containers, W1b system modules | The second touches the operating system (sudo, apt, accounts) and deserved its own review | Dec 2026 |
| 28 | A module taken off with its settings kept leaves a `removed/<id>` note | Kept settings must not make a removed module look installed | W1b |
| 29 | A module may declare optional units | Leaving out the memory-hungry photo recognition on a small machine must not make the module look "partial" | W5 |
| 30 | The wizard's screens never act themselves; every change goes through the tested engine | The riskiest code is proven once, and screens stay thin | W5 |
| 31 | The hardware step is a probe (facts) plus rules (decisions with reasons), tested against saved machines; a new rule needs a new fixture | Rules are only trustworthy if they ran against a machine that is not this one | W4 |
| 32 | The databases' passwords are generated silently, with `dominara db` as the way in | Nobody should invent or remember them, and nobody must be locked out | owner, W5 |
| 33 | Anything that may be unknown is shown as unknown ("I cannot check this one"), never guessed | A wrong tick or a guessed hardware fact is worse than an honest gap | W4, W6 |
| 34 | The installer installs the latest release published on the Releases page (nothing else has to be uploaded), verifies it against `SHA256SUMS` when the release has one and always prints the checksum, never touches a folder it did not make, and publishing a release is a person's act | Trust is the product; the tooling must not publish for itself, and the owner wants a release made in the GitHub UI to be picked up automatically | W7, owner |
| 35 | Remote access is explained on its own screen, defaults to no, signs in with the phone, and never stores a key | It changes who can reach the server | owner, W2 |
| 36 | The README leads with the wizard and the management commands and asks for stars and contributions | The owner's direction, 12 Dec 2026 | owner |

---

## 10. Lessons: what went wrong and what it taught us

**On the real server (December 2026)**

| What happened | What we changed |
| --- | --- |
| A password was printed by the drift diff and stayed in a session log | `drift.sh` masks secret values and is tested to |
| A check was answered by the wrong machine (a test VM replied to a LAN broadcast) | Test against the server's own address; keep the test VM off when idle |
| `localhost` stopped working on the server itself: IPv6 first, Jellyfin has IPv6 off | A documented workaround (`EnableIPv6=true`), tested on a VM, **not changed on the real server** |
| A claimed fix was never tested and cost two redeploys | Never claim a fix works without testing it |
| `drift.sh` said "no drift" when there was drift, after a change to mask secrets | Planted a difference to expose it; fixed and tested |
| The first backup shut the server down twice (thermal cut) | Backup removed from the server; cooling is the open item; a heat guard exists in the backup policy |

**While building the lifecycle engine.** Every one of these was invisible to the pretend-machine tests and found only by running on the real VM:

| Found by running for real | Lesson |
| --- | --- |
| Podman keeps `repo:tag` and `repo@digest` as two images, so the last module to go left 132 MB behind | Fakes must model the real thing's quirks, not a tidied version |
| A network's systemd service stays "active (exited)" after the network is removed, so a reinstall never recreated it and every container failed with "network not found" | Remove then re-add is a test scenario, not an afterthought |
| A plan printed before the first receipt used different wording from the real run | A plan must be computed exactly as the real run is |
| Purging a package and then "restoring the original file" left a stray `smb.conf` | Order of steps matters; restore only if the package stays |
| A module taken off with data kept could never be deleted later | Every state needs a way out |
| A test called an installer and ran a **real** `apt-get` on the VM | Tests must be isolated from the machine by construction, not by care |
| `kill`/`pkill -f` with a pattern that also matches my own command line killed my own session | Select processes by ID |
| Resetting Nextcloud's database password the obvious way **broke Nextcloud**: its real login is a different database user and it keeps its own copy of the password in `config.php`, which `occ` cannot change once the database has the new one | Test a destructive helper on the real stack, and know what else holds a copy of a secret |
| A "verify the new password" over loopback proved nothing: inside the database container loopback trusts any password | A check must be able to fail |
| The installer sourced `/etc/os-release`, which defines `VERSION` and overwrote the installer's own variable | Never `source` a file you do not own into your own namespace |
| `[ -r /dev/tty ]` is true with no terminal; `grep -q` closing a pipe under `pipefail` hid an exit code | Try the thing, do not test the permission; compute into a variable |
| Coverage runs left 600 to 800 MB each in `/tmp` and filled the test VM | Tools clean up after themselves |
| A fake `id` that invented a user made bootstrap fail silently | A stand-in should fake the one thing under test and defer to the real tool for the rest |
| A shell command with `$V:path` in zsh copied the repo to a wrong local folder (`:h` is a path modifier) | Write `${V}:path` |
| Deleting a merged base branch closes the stacked pull request, and it cannot be reopened | Retarget before deleting the branch, or open a replacement |
| A killed `pkill -f` pattern matched the SSH shell itself | Kill by process ID |

---

## 11. Roadmap and open items

### 11.1 The wizard phases

| Phase | What | State |
| --- | --- | --- |
| Settings 1 to 3 | One place for every setting; settings reach units; policy | **Merged** (PRs 5 to 12) |
| Plan | `docs/WIZARD_PLAN.md` | **Merged** (PR 13) |
| **W0** | Modules, inventory, receipts, adoption; bootstrap installs only chosen modules | **Merged** (PR 14) |
| **W1a** | Remove, install and repair the container modules | **Merged** (PR 15) |
| Registries | quay.io and ghcr.io first | **Merged** (PR 17) |
| **W1b** | The system modules: shared folders, web console, TV box, backup | **Merged** (PR 18) |
| **W2** | Tailscale install and its ordered removal; the `EXPOSE_*=tailscale` hand-back; the admin-page instructions | **Built** (PR 26); verified up to the phone sign-in. **The real sign-in and sign-out need the owner's phone** |
| **W3** | Terminal library `lib/tui.sh` (boxes, colours, checkbox list, prompts, progress) with pseudo-terminal tests | **Built** (PR 20) |
| **W4** | Hardware probe and the rule set, with fixtures of real machines | **Built** (PR 21) |
| **W5** | The wizard and the `dominara` command, `brand.conf`, `dominara db` | **Built** (PR 22) |
| **W6** | Guided next steps per module, live checks, the checklist file, the QR code | **Built** (PR 24) |
| **W7** | One-line installer, releases and checksums | **Built** (PR 25): nothing published. Still to do: publish a first release, the fresh-VM matrix, a real trial with a person who has never used a terminal |

### 11.2 Open items on the real server (from the wiki roadmap)

Fix the cooling and retry the backup; run the backup for real (about 270 GB, the first run takes hours); alerts (nothing tells the owner when something fails); SSH keys only and change a password that appeared in logs; test the AMD and NVIDIA paths; test Jellyfin's weekly auto-update and rollback; an Immich phone backup, Nextcloud sync and a restore, end to end; a UPS; a second disk; HTTPS through Tailscale; Kodi on 4K/HEVC/HDR, a real remote and HDMI-CEC; per-container and endpoint monitoring.

### 11.3 Not decided yet

Whether to publish a rename migration for the folder, unit and settings names that still carry the old word; how the wizard behaves on non-Ubuntu or non-x86 machines (out of scope for the first release); where the release downloads are hosted.

---

## 12. Rules that never bend

1. **Read first, then change.** Say what you intend to do and wait for a yes before anything that changes the system.
2. **Know which machine you are on.** The laptop, the test VM and the real server are different machines.
3. **Never touch the real server unasked.** Never run tests on the laptop.
4. **Ask before anything destructive or hard to reverse:** formatting disks, editing fstab, `rm -rf` under `~/homeserver` or `~/homelab`, pruning Podman, upgrades and reboots, anything that could lock the owner out.
5. **Secrets never leave the server or enter git, logs, chat or a command line.** Real `*.env` are git-ignored; scripts keep generated passwords out of their output; if someone pastes a password, do not repeat it and suggest changing it.
6. **Stay on the owner's own network.** No scanning other machines; no router ports; remote access is Tailscale.
7. **One change at a time, then verify.** "The container started" is not success.
8. **Be honest about what is tested.** Say plainly what was not.
9. **Data is kept by default;** deleting needs the typed name; the backup drive, repository and password are never touched.
10. **Commits:** a short imperative subject, a body that explains why, the human as the only author, no AI trailer or label. Do not bypass hooks.
11. **The wiki is live:** do not publish to it without being told.
12. **Do not work around a denied permission;** adjust instead.

---

## 13. History: how we got here

| When | What |
| --- | --- |
| Early December 2026 | The guide and the units are built; deployed to the real server on 3 December (measured outages, rollback documented); Grafana from files; cooling and Intel low-power encoding; the network, Cockpit and a Kodi TV box on the real server (4 to 8 December); the first backup's thermal incident (4 December) |
| 8 December | Honest status published: 13 containers verified on the real server; the install followed from blank four times |
| Up to 12 December | **Settings system**, phases 1 to 3 (PRs 5 to 12): one place for 68 settings, generated drop-ins, storage gate, 458 tests |
| Up to 12 December | **Wizard plan** (PR 13): profiles, modules, lifecycle, passwords, Tailscale, terminal experience, phases; the owner answers the open questions |
| 12 December | **Everything below happened in one day.** **W0** (PR 14) modules and receipts; **W1a** (PR 15) container-module lifecycle, with two bugs found only on the real VM; **registries** (PR 17) moved to quay.io and ghcr.io; **W1b** (PR 18) system modules, with four more real-machine findings; the product named **dominara**; then **W3** terminal library (PR 20), **W4** hardware probe (PR 21), **W5** the command, wizard and `dominara db` (PR 22), **W6** next steps with live ticks (PR 24), **W7** the installer (PR 25) and **W2** Tailscale (PR 26), and the README rewritten around the wizard |

---

## 14. Glossary

| Term | Meaning |
| --- | --- |
| **Podman** | A container engine with a Docker-compatible command line, no central daemon, rootless by default |
| **Quadlet** | Part of Podman: a small `.container` file that systemd turns into a service |
| **Drop-in** | A small file in `<unit>.container.d/` that adds to or overrides a unit. Ours are generated (marker line); the person's are `10-local.conf`, `20-gpu.conf` |
| **Rootless** | Containers run as the normal user, not root |
| **Module** | A chosen, installed, removable capability, described by `modules/<id>/module.conf` |
| **Container module / system module** | Runs as Podman containers / is installed with apt and system files |
| **Receipt** | The record of what a module installed; the boundary of what removal may touch |
| **Inferred receipt** | Built from what is on a machine set up by hand; cannot prove packages were ours |
| **Marker** | `removing/<id>.state`: an unfinished removal that running the command again will finish |
| **Wizard layer** | The settings layer the wizard owns, under the person's own files |
| **Sysroot** | In tests, a pretend root folder for `/etc` and `/usr/local` |
| **Drift** | The server's files differing from git; `drift.sh` reports it (masking secrets) |
| **HuC** | Intel's low-power video encoder firmware; turning it on cut GPU transcode heat dramatically |
| **Tailscale** | A private encrypted link between your own devices; no router port is opened |
| **restic** | The encrypted, deduplicating backup tool |
| **Immich / Jellyfin / Nextcloud** | Photos / media streaming / files and sync |
| **dominara** | The product name and the permanent command (decided 12 December 2026) |

---

## 15. Where to find things

| You want | Look at |
| --- | --- |
| How to build the server | `README.md` (Quick start) and the wiki |
| Rules for AI agents and the repo map | `AGENTS.md` |
| The settings design, with the reasons | `docs/PLATFORM_PLAN.md` |
| The wizard design, screens and every decision | `docs/WIZARD_PLAN.md` (sections 10b to 10d record what was built) |
| Rebuild, update, rollback | `docs/RUNBOOK.md` |
| GPU, hardware decode and encode | `docs/HARDWARE_ACCELERATION.md` |
| The Kodi TV box | `docs/KODI_APPLIANCE.md`, `docs/KODI_HARDWARE_CHECKS.md` |
| How the tests work | `tests/README.md` |
| The long guide, incidents, measurements, hardware and the open roadmap | The wiki: Home, Roadmap, Real-Server-Deploy-Log, Backups, Hardware-and-Buying-Guide, Network-Audit, Monitoring, Settings |
| The module list and their manifests | `modules/*/module.conf` |
| The engine | `lib/lifecycle.sh`, `lib/modules.sh`, `scripts/module.sh` |
