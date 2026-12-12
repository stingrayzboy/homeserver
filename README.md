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
  <img alt="Cockpit" src="https://img.shields.io/badge/Cockpit-web%20console-0066CC?logo=cockpit&logoColor=white&style=for-the-badge">
  <img alt="Kodi" src="https://img.shields.io/badge/Kodi-TV%20box%20and%20travel%20mode-17B2E7?logo=kodi&logoColor=white&style=for-the-badge">
</p>

# 🏠 Build your own home server

Your **movies, photos and files on a used mini PC you own**, reachable from any device. Jellyfin (media), Immich (photos), Nextcloud (files), Samba (shared folders)
Grafana + Prometheus (health), an optional **Cockpit** web console (manage the whole box from a browser) and a **Kodi TV-box mode** (plug it into a TV for travel, use a USB remote), all rootless Podman containers or plain Ubuntu packages described by the files in this repo.

**Time:** about 1 to 2 hours, plus about 7 GB of downloads. **Status:** running on my own mini PC; built from a blank Ubuntu install on fresh VMs, the latest in 5 minutes with `scripts/bootstrap.sh`, and it survives a reboot.
**Not included:** alerts, and backups (optional tooling, tested on a VM, paused on mine). [Details and history](https://github.com/stingrayzboy/homeserver/wiki).

## 🧰 What you need

- A **used mini PC**: x86, **8 GB of RAM (tight with Immich; 16 GB is comfortable)**, an SSD of 256 GB or more, wired Ethernet. Mine is an HP EliteDesk 800 G4 Mini (i5-8500T); Dell OptiPlex Micro and Lenovo Tiny should work (untested).
  An Intel CPU with integrated graphics also gives you hardware video transcoding.
- A **USB stick** (8 GB) and **another computer** to install from and to log in over SSH.
- Comfort copying commands into a terminal. Nice to have: a small UPS, a free [Tailscale](https://tailscale.com) account for remote access.

## 🪜 Quick start

Replace `<user>` and `<server-ip>` with your user name and the server's address (on your router's device list).

### 1. Install Ubuntu Server 26.04 LTS

Write the Ubuntu Server ISO to the stick (balenaEtcher), boot from it (HP: **F9** boot menu, **F10** BIOS), choose the minimal install, tick **Install OpenSSH server**, set a hostname and user.
**On the storage screen, edit `ubuntu-lv` and set its size to the maximum**: the default leaves half the disk unused (fixable later with
`sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`). Reboot, remove the stick, then `ssh <user>@<server-ip>`. Give the server a **DHCP reservation** on your router so its address never changes.

> ✅ `df -h /` shows close to your whole disk. You do not have to remember this: **`scripts/bootstrap.sh` starts with a storage check (`scripts/preflight.sh`) and refuses to go on** if part of the disk is unused, a drive in `/etc/fstab` is not mounted, the disk is read-only or space is short (below).

### 2. Install packages and get this repo (on the server)

```bash
sudo apt update && sudo NEEDRESTART_MODE=a apt full-upgrade -y     # NEEDRESTART_MODE=a stops a "restart services?" screen from waiting for a key
sudo apt install -y podman git curl pciutils rsync samba smbclient smartmontools unattended-upgrades
sudo apt install -y intel-media-va-driver vainfo ffmpeg && sudo usermod -aG render,video $USER   # Intel graphics. AMD: mesa-va-drivers instead. No GPU, or a VM: skip this line
sudo loginctl enable-linger $USER             # lets your services start at boot
git clone https://github.com/stingrayzboy/homeserver.git ~/homeserver-config && cd ~/homeserver-config
```

**Before anything else, check that all of your storage is available** (read-only, takes a second; the next step runs it too and stops if it fails):

```bash
scripts/preflight.sh        # expect "Storage is fully available"; if not, every line starting ✘ says what to run
```

It catches the installer's half-empty disk (the `lvextend` line above), a disk with unpartitioned space, a filesystem smaller than its volume, a read-only disk, a drive in `/etc/fstab` that is not mounted, and less than 20 GB free.

Three folders, once: `~/homeserver-config` is this repo, `~/homeserver` holds your data, `~/homelab` holds monitoring data.

### 3. Run the setup script

```bash
scripts/bootstrap.sh
```

It first runs the storage check and stops, having changed nothing, if it fails. Then it creates the folders and owners, copies the configs, dashboards and service files, **asks for your passwords** (type your own, or press **Enter** to generate a strong one that is shown **once**: save it in a password manager),
downloads the images (it lists each one) and starts everything. About 5 to 15 minutes. It prints the address it chose for your server; if that is wrong, press Ctrl-C and run `scripts/bootstrap.sh --address <the-right-one>`. Safe to run again: it never overwrites passwords. **If you ran the GPU line in step 2, reboot once when it finishes** (`sudo reboot`) so Jellyfin can use the GPU. Then:

```bash
scripts/check.sh        # expect "All good": 13 containers, every web page answers
```

If something is not up yet, wait a minute and run it again. If one stays down: `journalctl --user -u <name> -n 50` ([Troubleshooting](https://github.com/stingrayzboy/homeserver/wiki/Troubleshooting)).
Prometheus's Targets page shows one red `smartctl` entry until you add disk-health monitoring from Extras: that is expected.

### 4. Open it

| What | Address | First time |
| --- | --- | --- |
| Jellyfin (media) | `http://<server-ip>:8096` | Setup wizard; add your media folders (they are under `/media`) |
| Immich (photos) | `http://<server-ip>:2283` | Create the admin, then add the Immich phone app and turn on backup |
| Nextcloud (files) | `http://<server-ip>:8081` | User `admin`; password: `grep ADMIN_PASSWORD ~/homeserver/appdata/nextcloud/server.env` |
| Cockpit (admin console, optional) | `https://<server-ip>:9091` | [Extras](https://github.com/stingrayzboy/homeserver/wiki/Extras): one copy-paste block, then sign in with your server user |
| Grafana (health) | `http://<server-ip>:3000` | User `admin`; password: `grep PASSWORD ~/homeserver/appdata/grafana/grafana.env`. The data sources and the Performance and Logs dashboards are already loaded |

That is a working server. **Step 5 is how you get your movies and photos onto it** from a Mac or PC; everything after that is optional.

### 5. Shared folders for your Mac or PC

```bash
cd ~/homeserver-config
sudo cp host/smb.conf.example /etc/samba/smb.conf && sudo sed -i "s/YOUR_USER/$USER/g" /etc/samba/smb.conf
sudo smbpasswd -a $USER          # a Samba password, separate from your login password
sudo systemctl restart smbd
```

Mac: Finder, Go, Connect to Server, `smb://<server-ip>`. Windows: `\\<server-ip>`.

## ⚙️ Settings

The numbers the scripts use (where the backup drive is mounted, how many snapshots to keep, how much free space the install needs, the server's address) are **settings**, each with a default equal to what the scripts always did, so you change nothing unless you want to.

```bash
scripts/config.sh show      # every setting, its value, and where the value came from
scripts/config.sh check     # find a typo or a wrong value: names the file and the line
```

To change one, put a line in `~/.config/homeserver/<file>.conf` (this machine) or `config/local/<file>.conf` (this checkout, not committed), for example `RETAIN_DAILY=14` in `backup.conf`, `SVC_IMMICH_SERVER_MEMORY_MAX=3g` (a memory limit) or `SERVICES_ENABLED="jellyfin nextcloud"` (which services run) in `services.conf`; then run `scripts/bootstrap.sh`, which writes the small drop-in files (`PORT_GRAFANA=3300` in `network.conf` moves a web page to another port and every place that used the number follows it; `EXPOSE_GRAFANA=localhost` keeps a page off your network; `BACKUP_SCHEDULE="*-*-* 02:00:00"` in `backup.conf` moves the backup; `PROM_RETENTION=90d` in `monitoring.conf` keeps metrics longer) and tells you which service to restart (it never restarts or stops anything itself); or set the variable for one run (`RETAIN_DAILY=14 backup/backup.sh`). The allowed settings and their defaults are in `config/*.example.conf`. A file is read, never run, and a mistake stops the script before it changes anything. **Passwords never go in these files**: names that look like secrets are refused. Design and roadmap: [`docs/PLATFORM_PLAN.md`](docs/PLATFORM_PLAN.md).

## 🧩 Choose only what you need

The server is built from **modules**: Jellyfin (media), Immich (photos), Nextcloud (files), monitoring (Grafana and Prometheus), and the extras (the TV box, shared folders, the web console, remote access, backups). By default `scripts/bootstrap.sh` installs all four container modules, as it always did. To install fewer:

```bash
scripts/module.sh list                 # what each module is, in plain words, and what it needs
scripts/module.sh select media files   # install only these next (their database and cache come with them)
scripts/bootstrap.sh
scripts/module.sh status               # what is installed and running, per module
```

`select --clear` goes back to every module. Choosing fewer **never removes** anything that is already installed. `scripts/module.sh adopt` records what a server built the README way contains, as receipts.

### Taking a module off the server

```bash
scripts/module.sh remove photos --dry-run     # the plan: every step, nothing changed
scripts/module.sh remove photos --yes         # remove it, KEEP your photos and passwords
scripts/module.sh remove photos --delete-data --confirm-delete photos --yes   # remove it and DELETE its data
scripts/module.sh remove --all --yes          # every module, the ones that need others first
```

The same works for the extras: `scripts/module.sh install nas` (shared folders), `console` (the web page), `settop` (Kodi; `-- --vm` on a test VM) and `backup` (`-- --device /dev/sdX`), and `remove` takes them off. These touch the machine itself, so steps that need `sudo` say so in the plan. **Only packages this project installed are removed** (an old install that has no record asks for `--remove-packages`), `--autoremove` also clears what was installed only for them, the Kodi account and your saved settings stay unless you delete the data, and **the backup drive, its repository and the encryption password file are never touched**. Remote access (Tailscale) is the next phase.

Removal stops the containers, takes out the unit files and generated drop-ins, removes the images (and old image layers) that no other installed module uses, removes the module's network, and takes the module out of what bootstrap installs, so it does not come back. **Your data is kept unless you ask for it to be deleted**, deleting needs the module's name typed (or `--confirm-delete`), `--copy-to DIR` makes a checked copy first, and links and mounted drives are never followed. If it is interrupted, run the same command again. `scripts/module.sh install photos` adds a module back, and picks up the data that was kept.

## ➕ Extras (all optional, each a short copy-paste block)

On the wiki's **[Extras page](https://github.com/stingrayzboy/homeserver/wiki/Extras)**: hardware transcoding, **disk health (SMART)**, **GPU and heat graphs**, a **web console ([Cockpit](https://cockpit-project.org): graphs, logs, updates, terminal and containers in your browser)**, **remote access (Tailscale)** and Nextcloud's address list, **SSH keys only**.
**Backups** have their own [page](https://github.com/stingrayzboy/homeserver/wiki/Backups): `scripts/setup-backup.sh` makes a nightly, encrypted, restore-tested backup to a USB drive. It stopped my own small server twice from heat, so do the first run in a cool room.

## 🔄 Keeping it running

- **Health:** `scripts/check.sh`. Security updates install themselves. Image versions are **pinned on purpose**: Immich and Nextcloud change their databases when they upgrade, so read the release notes first, then change the tag in `quadlet/`.
- **Push changes from your own computer:** `export HOMESERVER=<user>@<server-ip>`, then `scripts/deploy.sh` (a preview) and `scripts/deploy.sh --apply`. It keeps the last 5 rollback copies.
- **Has the server drifted from this repo?** `scripts/drift.sh` (read-only) checks the units, configs, running images, password files, SMART, Grafana and the backup. Rebuild, update and rollback steps: [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

## 🩺 Troubleshooting

- **A container is `unhealthy` or restarts:** `journalctl --user -u <name> -n 100`, then `podman logs <name>`.
- **Nothing starts after a reboot:** `loginctl show-user $USER | grep Linger` must say `yes`.
- **Immich or Nextcloud can't reach their database:** the two env files must hold the same database password.
- **A share refuses your password:** `sudo smbpasswd -a $USER` (it is separate from your login).
- More: the [Troubleshooting page](https://github.com/stingrayzboy/homeserver/wiki/Troubleshooting).

## 📺 Use it as a TV box (Kodi)

<p align="center">
  <img src="docs/images/kodi/10-library-on-home.png" alt="Kodi home screen showing the Jellyfin library with posters" width="49%">
  <img src="docs/images/kodi/12-playing-sintel.png" alt="Kodi playing a film from Jellyfin" width="49%">
</p>

Plug the mini PC into a TV or monitor and it comes up in **[Kodi](https://kodi.tv)**, full screen, as a launcher for your Jellyfin library. It needs no network once set up, and works with a **USB remote**, keyboard and mouse. Jellyfin keeps running as it is; Kodi runs next to it as its own locked-down user.

```bash
scripts/setup-kodi.sh            # installs Kodi; it starts now and at every boot
scripts/setup-kodi.sh --undo     # take it away again
```

**Two jobs, no switch:** what is plugged in decides. **Server mode**: Ethernet and no screen is the home server as before (Kodi waits quietly). **Server and TV together**: Ethernet and a screen. **Travel mode**: a TV by HDMI and no Ethernet makes it a set-top box that plays your whole library offline. Plug a screen in at any time and Kodi appears within seconds.

**Debug mode, no other device needed:** plug in a keyboard, press **Ctrl+Alt+T** for a login prompt and a terminal, **Ctrl+Alt+F7** to go back to Kodi.

**What it costs** (measured on the real mini PC): about **340 MB of RAM** while playing, Kodi at about **12% of one CPU core** for 1080p because the **Intel graphics decode the video** (confirmed: VAAPI), package temperature **66 to 69 °C** over 8 minutes, about 290 MB of disk, and no new network ports. Kodi is on screen about 20 seconds after boot, or about 30 with no network cable (the boot's wait for the network is capped at 15 seconds).

**Status: works on the real mini PC** (an HP EliteDesk 800 G4 Mini with a 1080p monitor, keyboard and mouse). **Not tested yet:** 4K, HEVC and HDR on a TV, the sound level on a TV, and a real USB remote. The measured timings, the nuances and the screenshots are in [`docs/KODI_APPLIANCE.md`](docs/KODI_APPLIANCE.md), the evidence in [`docs/KODI_HARDWARE_CHECKS.md`](docs/KODI_HARDWARE_CHECKS.md) and the [wiki page](https://github.com/stingrayzboy/homeserver/wiki/Kodi-TV-Box).

## 📚 More

[Wiki](https://github.com/stingrayzboy/homeserver/wiki): [Why Podman and Quadlet](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet) · [Hardware and buying guide](https://github.com/stingrayzboy/homeserver/wiki/Hardware-and-Buying-Guide) · [Monitoring](https://github.com/stingrayzboy/homeserver/wiki/Monitoring) · [Backups](https://github.com/stingrayzboy/homeserver/wiki/Backups) · [Network audit](https://github.com/stingrayzboy/homeserver/wiki/Network-Audit) · [Clean-install test report](https://github.com/stingrayzboy/homeserver/wiki/Clean-Install-Test-Report) · [Roadmap](https://github.com/stingrayzboy/homeserver/wiki/Roadmap).

| Path | What |
| --- | --- |
| `quadlet/` | One `.container` per service (plus the networks) |
| `scripts/` | `bootstrap.sh` (first setup), `check.sh`, `setup-secrets.sh`, `deploy.sh`, `drift.sh`, `setup-backup.sh`, `setup-kodi.sh` (optional TV-box mode) |
| `monitoring/`, `host/`, `env/`, `systemd-user/`, `backup/` | Configs, dashboards, examples to adapt (placeholders, never real identifiers), secret templates, timers, backup scripts |
| `docs/` | `RUNBOOK.md` (rebuild, update, rollback), `HARDWARE_ACCELERATION.md`, `KODI_APPLIANCE.md` (TV-box mode, with screenshots) |
| `AGENTS.md` | Rules for an AI agent that helps build or run the server |

**Build it with an AI agent.** Open this repo in Claude Code, Cursor or Codex and point it at [`AGENTS.md`](AGENTS.md); try *"Read AGENTS.md and README.md. Check whether my server is ready for step 3. Only run read-only commands."* Keep your hands on the human parts (the installer, your router, passwords) and on anything that deletes data.

*A hobby project written down as I learned it, with no warranty. Back up before you trust it with anything you care about.*
