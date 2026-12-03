<p align="center">
  <img src="docs/banner.svg" alt="Home Server: media, photos, files and monitoring on a used mini PC" width="100%">
</p>

<p align="center">
  <img alt="Ubuntu" src="https://img.shields.io/badge/Ubuntu-Server%20LTS-E95420?logo=ubuntu&logoColor=white&style=for-the-badge">
  <img alt="Podman" src="https://img.shields.io/badge/Podman-rootless-892CA0?logo=podman&logoColor=white&style=for-the-badge">
  <img alt="Tailscale" src="https://img.shields.io/badge/Tailscale-remote%20access-242424?logo=tailscale&logoColor=white&style=for-the-badge">
  <br>
  <img alt="Jellyfin" src="https://img.shields.io/badge/Jellyfin-media-00A4DC?logo=jellyfin&logoColor=white&style=for-the-badge">
  <img alt="Immich" src="https://img.shields.io/badge/Immich-photos-4250AF?logo=immich&logoColor=white&style=for-the-badge">
  <img alt="Nextcloud" src="https://img.shields.io/badge/Nextcloud-files-0082C9?logo=nextcloud&logoColor=white&style=for-the-badge">
  <img alt="Grafana" src="https://img.shields.io/badge/Grafana-dashboards-F46800?logo=grafana&logoColor=white&style=for-the-badge">
  <img alt="Prometheus" src="https://img.shields.io/badge/Prometheus-metrics-E6522C?logo=prometheus&logoColor=white&style=for-the-badge">
  <br>
  <img alt="status" src="https://img.shields.io/badge/status-running%2C%20no%20backup%20yet-F59E0B?style=for-the-badge">
</p>

# 🏠 Build your own home server

Keep your **movies, photos and files on hardware you own**, and reach them from any device, at
home or away. This repo is how I built mine from a used mini PC, written so you can build yours.

> ⚠️ **Honest status.** Everything below runs on my server today, but it is **not finished**:
> there is **no backup yet**, and I have **not rebuilt it from this repo on a clean machine**. Treat
> the steps as a guide checked against my running setup, not a tested installer.

## 🎯 The objective

Replace a pile of subscriptions and cloud accounts with one quiet box in a cupboard:

> **Your own streaming library, your own photo backup, your own Dropbox, and your own shared
> drives. One small PC, one SSD, no monthly bill.**

## ✅ What it can do today

State of my server on 2 December 2026. **Running** means the service is up; I checked that the
services are up, not every feature end to end (for example, I have not verified Jellyfin's hardware
transcoding or a full phone backup).

| | Goal | How | Today |
| :-: | --- | --- | --- |
| 🎬 | **Stream my movies, TV and music** to any device | <img src="https://cdn.simpleicons.org/jellyfin" width="22" height="22" alt="jellyfin"> Jellyfin, 54 GB of media | ✅ Running |
| 📸 | **Back up my phone's photos** automatically | <img src="https://cdn.simpleicons.org/immich" width="22" height="22" alt="immich"> Immich, with a nightly database dump | ✅ Running &nbsp;·&nbsp; ⚠️ the only copy is on this disk |
| ☁️ | **Sync and share files** like Dropbox | <img src="https://cdn.simpleicons.org/nextcloud" width="22" height="22" alt="nextcloud"> Nextcloud | ✅ Running |
| 📁 | **Open shared folders** from a Mac or PC | 📂 Samba: Movies, TV, Music, Home Videos, Shared (one user) | ✅ Running |
| 🌍 | **Reach it from anywhere**, with no open router ports | <img src="https://cdn.simpleicons.org/tailscale" width="22" height="22" alt="tailscale"> Tailscale | ✅ Connected |
| 📊 | **See the server's health**: CPU, memory, disk, temperature, SMART | <img src="https://cdn.simpleicons.org/prometheus" width="22" height="22" alt="prometheus"> Prometheus + <img src="https://cdn.simpleicons.org/grafana" width="22" height="22" alt="grafana"> Grafana, `smartd` | ✅ Collecting &nbsp;·&nbsp; ❌ nothing alerts me yet |
| 🔁 | **Rebuild or roll back** from git | this repo, <img src="https://cdn.simpleicons.org/podman" width="22" height="22" alt="podman"> Podman Quadlet | ⚠️ written, not tested on a clean machine |
| 🛟 | **Survive a dead disk** | n/a | ❌ no backup yet |

**At a glance:** 11 containers · 6 services · 1 SSD (19% used, 78 of 437 GB) · 4.7 GB of photos and
files · security updates install themselves.

## 🧩 How it fits together

<p align="center">
  <img src="docs/architecture.svg" alt="Your phone, laptop and TV reach the home server over Wi-Fi or Tailscale. The server runs Jellyfin, Immich, Nextcloud, Samba, Prometheus and Grafana, all on one SSD." width="100%">
</p>

## 🧱 The stack

| | Service | What it does | Port |
| :-: | --- | --- | --- |
| <img src="https://cdn.simpleicons.org/jellyfin" width="22" height="22" alt="jellyfin"> | [Jellyfin](https://jellyfin.org) | Movies, TV and music streaming | 8096 |
| <img src="https://cdn.simpleicons.org/immich" width="22" height="22" alt="immich"> | [Immich](https://immich.app) | Photo and video backup from your phone | 2283 |
| <img src="https://cdn.simpleicons.org/nextcloud" width="22" height="22" alt="nextcloud"> | [Nextcloud](https://nextcloud.com) | File sync and sharing | 8081 |
| 📂 | Samba | Network shares for Mac and Windows | 445 |
| <img src="https://cdn.simpleicons.org/prometheus" width="22" height="22" alt="prometheus"> | [Prometheus](https://prometheus.io) + node-exporter | Collects CPU, memory and disk metrics | 9090, 9100 |
| <img src="https://cdn.simpleicons.org/grafana" width="22" height="22" alt="grafana"> | [Grafana](https://grafana.com) | Dashboards for those metrics | 3000 |
| 💽 | smartd + smartctl-exporter | Disk health tests and SMART metrics | 9633 (local) |
| <img src="https://cdn.simpleicons.org/tailscale" width="22" height="22" alt="tailscale"> | [Tailscale](https://tailscale.com) | Private remote access | n/a |
| <img src="https://cdn.simpleicons.org/podman" width="22" height="22" alt="podman"> | [Podman](https://podman.io) Quadlet | Runs every container as a systemd service | n/a |

## 🐳 Why Podman and Quadlet, not Docker Compose

Every service here is a small [Quadlet](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet) file that Podman turns into a
systemd service, instead of one Docker Compose file. The same container images run either way. What
changes is who manages them.

| | Compose on Docker | This project (Quadlet on Podman) |
| --- | --- | --- |
| Who runs the containers | A root-owned Docker daemon | Your user, with no central daemon (rootless) |
| Start at boot, in order | Daemon starts first, then a restart policy | systemd starts each unit, with `Requires=` and `After=` |
| Logs | `docker compose logs` | `journalctl --user`, the OS's own journal |
| Health | `healthcheck:` | `HealthCmd=`, and systemd can wait until healthy |
| Updates | Add a tool such as Watchtower | `AutoUpdate=registry`, which rolls back an unhealthy image |
| In git | One big file | One file per service, small diffs, and a drift check |
| Runs on Mac or Windows | Yes | No: Linux with systemd only |

**The honest trade-off:** Compose is easier to start with and works everywhere, and most apps ship a
Compose file, so I translated Immich and Nextcloud by hand. One unit, the SMART exporter, runs as root
because reading disk health needs raw device access. The full reasoning, a Compose-to-Quadlet cheat sheet
and when you should pick Compose instead are on the
[wiki page](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet).

## 🗺️ Contents

[What you need](#-what-you-need) · [Step by step](#-step-by-step) · [Keeping it running](#-keeping-it-running) · [Backups](#-backups-do-this-before-you-trust-it) · [What I would do differently](#-what-i-would-do-differently) · [Repo layout](#-repo-layout) · [Troubleshooting](#-troubleshooting) · [Build it with an AI agent](#-build-it-with-an-ai-agent) · [Why Podman and Quadlet](#-why-podman-and-quadlet-not-docker-compose) · [Wiki](https://github.com/stingrayzboy/homeserver/wiki)

---

## 🧰 What you need

**My build**

| | | |
| :-: | --- | --- |
| <img src="https://cdn.simpleicons.org/hp" width="22" height="22" alt="hp"> | Machine | HP EliteDesk 800 G4 Desktop Mini |
| <img src="https://cdn.simpleicons.org/intel" width="22" height="22" alt="intel"> | CPU | Intel Core i5-8500T, 6 cores |
| 🧠 | Memory | 8 GB |
| 💾 | Storage | 480 GB SATA SSD (Crucial BX500) |
| <img src="https://cdn.simpleicons.org/ubuntu" width="22" height="22" alt="ubuntu"> | OS | Ubuntu Server 26.04.1 LTS |

**Hardware you need**

- **A used small-form-factor PC.** Business mini PCs are cheap, quiet and sip power. Mine is an
  **HP EliteDesk 800 G4 Desktop Mini** (Intel Core i5-8500T, 6 cores, 8 GB RAM, one 480 GB SATA SSD).
  Dell OptiPlex Micro and Lenovo ThinkCentre Tiny machines of similar age should work the same way,
  but I have only run this on the HP.
- **RAM:** 8 GB works for me, but it is tight with Immich's machine-learning container and
  Nextcloud. 16 GB is more comfortable.
- **Storage:** an SSD of at least 256 GB. Check whether your model has room for a second drive
  (many have an M.2 slot plus a 2.5" bay) before you buy, because a second drive is what lets you
  separate your data from the OS.
- **An Intel CPU with integrated graphics** if you want hardware video transcoding in Jellyfin
  (Quick Sync). Optional.
- **A wired Ethernet connection** to your router.
- **A USB stick (8 GB or more)** to install Ubuntu, and **another computer** to prepare it and to
  log in over SSH.
- **Strongly recommended:** an external USB drive for backups, and a small UPS. A power cut while
  databases are writing is the likeliest way to corrupt them.

**Software and accounts**

- **Ubuntu Server LTS.** I run 26.04.1 LTS. Other current LTS releases should work, but I haven't
  tried them.
- A free **Tailscale** account, if you want remote access.
- Comfort with a terminal. You will copy commands and edit text files.

## 🪜 Step by step

Replace `<user>` with your username and `<server-ip>` with the server's address on your network.

### 1. 💿 Install Ubuntu Server

1. Download the Ubuntu Server LTS ISO and write it to the USB stick with a tool such as balenaEtcher.
2. Plug the stick into the mini PC and power it on. Open the one-time boot menu (on HP machines
   this is usually **F9**; the BIOS setup is usually **F10**) and boot from the stick.
3. In the installer: choose the minimal Ubuntu Server install, tick **Install OpenSSH server**, and
   set the hostname (mine is `homeserver`) and your user.
4. Storage: the default (LVM) works. **Tip:** the default gives the whole disk to the root volume, which leaves no room for LVM
   snapshots later. If you want snapshots, make the root volume smaller than the disk.
5. Reboot, remove the stick, and log in from your other computer: `ssh <user>@<server-ip>`.

In your router, give the server a **DHCP reservation** so its address never changes.

### 2. 🔧 Basic setup

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y unattended-upgrades podman samba smbclient smartmontools rsync ffmpeg \
  intel-media-va-driver intel-gpu-tools
sudo dpkg-reconfigure -plow unattended-upgrades     # security updates install themselves
sudo loginctl enable-linger <user>                  # user services start at boot
```

Put your SSH key on the server so you never type a password (run this on your own computer):
`ssh-copy-id <user>@<server-ip>`. Then, if you like, turn off password logins by adding
`PasswordAuthentication no` to `/etc/ssh/sshd_config.d/10-keys-only.conf` and running
`sudo systemctl restart ssh`.

Install Tailscale from [tailscale.com/download](https://tailscale.com/download/linux), then
`sudo tailscale up`, and install the Tailscale app on your phone and laptop.

### 3. 📥 Get this repo and make the folders

```bash
git clone https://github.com/<your-account>/homeserver.git ~/homeserver-config
mkdir -p ~/homeserver/{data/photos,data/nextcloud,media/{movies,tv,music,homevideos},shared} \
         ~/homeserver/appdata/{immich/postgres,immich/model-cache,nextcloud/postgres,nextcloud/html,grafana} \
         ~/homeserver/jellyfin/{config,cache} \
         ~/homelab/monitoring/{grafana,prometheus/data}
```

### 4. 🔐 Create your secrets

Each service reads a private env file that is **never** committed. Copy each template and fill it
in. `CHANGE_ME` marks what you must set. Generate passwords with `openssl rand -base64 24`.

| Template in `env/` | Copy it to |
| --- | --- |
| `immich-server.env.example` | `~/homeserver/appdata/immich/server.env` |
| `immich-postgres.env.example` | `~/homeserver/appdata/immich/postgres.env` |
| `nextcloud-server.env.example` | `~/homeserver/appdata/nextcloud/server.env` |
| `nextcloud-postgres.env.example` | `~/homeserver/appdata/nextcloud/postgres.env` |
| `grafana.env.example` | `~/homeserver/appdata/grafana/grafana.env` |

Rules that matter: the database password in `immich-server.env` must equal the one in
`immich-postgres.env` (same for Nextcloud), and set `NEXTCLOUD_TRUSTED_DOMAINS` to your server's
address. The values I filled in (container names, `immich` and `nextcloud` as database names)
come from my own units, but I have not started a fresh install from them. For
`POSTGRES_INITDB_ARGS`, check Immich's current documentation.

`chmod 600` every env file.

### 5. 🚀 Start the services

The `quadlet/` folder holds one file per service. Podman's Quadlet turns each into a systemd
service that restarts on failure and starts at boot.

```bash
mkdir -p ~/.config/containers/systemd
cp ~/homeserver-config/quadlet/* ~/.config/containers/systemd/
cp ~/homeserver-config/monitoring/prometheus.yml ~/homelab/monitoring/prometheus/
systemctl --user daemon-reload
systemctl --user start jellyfin immich-server nextcloud prometheus grafana
```

The first start downloads the images, which takes a few minutes. Starting `immich-server` also
starts its database and cache. Then check them:

```bash
podman ps                      # every container should say (healthy) after a minute or two
journalctl --user -u immich-server -n 50      # logs for one service
```

Edit before you start: in `quadlet/jellyfin.container`, change `JELLYFIN_PublishedServerUrl` to
your server's address, and the `AddDevice=/dev/dri/renderD128` line if you have no Intel GPU.

Then open:

- Jellyfin: `http://<server-ip>:8096` (finish the setup wizard, add your media folders)
- Immich: `http://<server-ip>:2283` (create the admin, then add the Immich app on your phone and
  turn on backup)
- Nextcloud: `http://<server-ip>:8081`
- Grafana: `http://<server-ip>:3000` (add Prometheus at `http://localhost:9090`, then import
  dashboard **1860**, "Node Exporter Full")

### 6. 📁 Network shares

Copy `host/smb.conf.example` over `/etc/samba/smb.conf` (replace `YOUR_USER`), then:

```bash
sudo smbpasswd -a <user>        # a Samba password, separate from your login password
sudo systemctl restart smbd
```

On a Mac, Finder, Go, Connect to Server, `smb://<server-ip>`. On Windows, `\\<server-ip>`.

### 7. 💽 Disk health

```bash
sudo cp ~/homeserver-config/host/smartd.conf.example /etc/smartd.conf   # set your disk name
sudo systemctl enable --now smartmontools
sudo cp ~/homeserver-config/host/system/smartctl-exporter.container /etc/containers/systemd/
sudo systemctl daemon-reload && sudo systemctl start smartctl-exporter
```

The sample config runs a short disk test daily at 02:00 and a long one on Saturdays at 03:00.
Prometheus already scrapes the exporter. Note that `smartd` only mails `root`, which goes nowhere
unless you set up mail, so **nothing alerts you yet**.

## 🔄 Keeping it running

> 📌 The healthchecks, exact version pins and weekly Jellyfin update described here are in this repo, and
> the generated units pass Podman's Quadlet validation. **I have not applied them to my own running server
> yet**, so today it still runs the older units.

- **Health:** every unit has a healthcheck, so `podman ps` shows `(healthy)` or `(unhealthy)`.
- **Security updates** install themselves (`unattended-upgrades`).
- **Image updates are deliberate.** Immich and Nextcloud are pinned to exact versions because they
  change their databases when they upgrade: read the release notes, back up, then change the tag.
  Only Jellyfin updates itself, weekly on Sundays, and rolls back if the new image is not healthy.
- **Drift:** `scripts/drift.sh` tells you if the server was edited by hand and no longer matches
  this repo. `scripts/deploy.sh` pushes changes from your computer (a dry run unless you pass
  `--apply`). Both need `export HOMESERVER=<user>@<server-ip>` first.
- **Rebuilding, updating and rolling back:** see [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

## 🛟 Backups: do this before you trust it

**This repo does not back anything up yet.** On my server the photos, Nextcloud files and
databases all live on the same disk as the system, and Immich's nightly database dump sits
on that disk too. If the SSD dies, they are gone.

Follow **3-2-1**: three copies, on two kinds of media, one of them offsite. A practical version:

1. A nightly [restic](https://restic.net) (or borg) backup of `~/homeserver/data` and
   `~/homeserver/appdata` to an external USB drive.
2. A second copy offsite: Backblaze B2, or another machine on your Tailscale network.
3. **Restore something once.** A backup you have never restored is a guess.

For the databases, rely on Immich's own dumps (in `data/photos/backups`) and add a `pg_dump` of
the Nextcloud database before you copy files. I have not written or tested this yet.

## 🔭 What I would do differently

My own review of this setup found:

- **One consumer SSD holds everything.** A second disk (and a backup) comes first.
- **No UPS.** Add one, plus NUT for a clean shutdown.
- **Monitoring ports** (3000, 9090, 9100) listen on every network interface, and the web apps use
  plain HTTP. Fine on a trusted home network; use `tailscale serve` for HTTPS if you reach them
  remotely.
- **SSH still accepts passwords** by default. Use keys.
- **Alerts:** SMART data is collected but nothing tells you when a disk is failing.

## 🤖 Build it with an AI agent

You can hand most of this to an AI coding agent such as Claude Code, Cursor or Codex. Open this repo
in the agent and point it at [`AGENTS.md`](AGENTS.md): it lists the ground rules (read-only first,
ask before anything destructive, never touch secrets), what to check after each phase, and mistakes
already made, so the agent doesn't repeat them.

Try a first prompt like:

> *Read AGENTS.md and README.md. Check whether my server is ready for step 5. Only run read-only
> commands, and tell me what you would change.*

Keep your hands on the wheel for the human parts (the Ubuntu installer, your router, your passwords)
and for anything that deletes data. An agent will happily run a command that wipes a disk if you let it.

## 🗂️ Repo layout

| Path | What |
| --- | --- |
| `quadlet/` | One `.container` per service, plus the `immich` and `nextcloud` networks |
| `systemd-user/` | Weekly auto-update timer for Jellyfin |
| `monitoring/prometheus.yml` | Prometheus scrape config |
| `host/` | Samba, smartd and the SMART exporter, as examples to adapt |
| `env/` | Secret templates. Real `*.env` files are git-ignored. |
| `scripts/` | `deploy.sh` and `drift.sh` |
| `docs/RUNBOOK.md` | Rebuild, update and rollback procedures |
| `AGENTS.md`, `CLAUDE.md` | Instructions for AI agents that help build and run the server |

## 🩺 Troubleshooting

- **A container is `unhealthy` or keeps restarting:** `journalctl --user -u <name> -n 100`, then
  `podman logs <name>`.
- **Nothing starts after a reboot:** `loginctl show-user <user> | grep Linger` must say `yes`.
- **Immich or Nextcloud can't reach their database:** the passwords in the two env files must match.
- **A share asks for a password and refuses it:** you need `smbpasswd -a <user>`, and it is separate
  from your login password.

## 📜 Disclaimer

This is a hobby project written down as I learned it. It comes with no warranty. Back up before you
trust it with anything you care about.
