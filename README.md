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

# 🏠 Dominara: your own server, in your own home

Your **movies, photos and files on a used mini PC you own**, reachable from any device, **set up and managed by one command**: `dominara`. It asks what you want, looks at your computer, shows you the plan, installs it, and later adds, repairs or **cleanly removes** any of it, keeping your data unless you say otherwise. Jellyfin (media), Immich (photos), Nextcloud (files), Samba (shared folders), Grafana and Prometheus (health), a Cockpit web console, a Kodi TV-box mode and Tailscale remote access, as rootless Podman containers and plain Ubuntu packages, all described by the files in this repo.

> ⭐ **If this saves you an afternoon, please [star the repo](https://github.com/stingrayzboy/homeserver)**: it is how other people find it. 🤝 **It is community-run and open source only, and it gets better when more people try it.** Hardware we have not tried, a bug, a clearer sentence, a new module: see [**Contributing**](#-help-make-it-better) below.

## ⚡ Install in one line

On a fresh **Ubuntu Server 26.04 LTS** (x86 mini PC, 8 GB of RAM or more, wired Ethernet), as your normal user:

```bash
wget -O- https://raw.githubusercontent.com/stingrayzboy/homeserver/main/install.sh | bash
```

It downloads the **latest release** from the [Releases page](https://github.com/stingrayzboy/homeserver/releases), prints its checksum (and checks it against the release's `SHA256SUMS` when the release has one), never touches a folder it did not make, puts the `dominara` command on your PATH and starts the guided setup, which **changes nothing until you say yes at the end**. Prefer to read it first? `wget -O install.sh https://raw.githubusercontent.com/stingrayzboy/homeserver/main/install.sh`, `less install.sh`, then `bash install.sh`. To pin a release: `bash install.sh --version v2.0`.

**Time:** about 15 minutes after Ubuntu is installed, plus about 7 GB of downloads. **Status:** running on my own mini PC; installed from a blank Ubuntu on fresh VMs many times. **Honest limits:** [read them](#-honest-limits) before you trust it with anything you care about.

## 🚀 Install

**1. Install Ubuntu Server 26.04 LTS** on a used mini PC (x86, 8 GB of RAM or more, an SSD of 256 GB or more, wired Ethernet). Write the ISO to a USB stick (balenaEtcher), boot from it, choose the minimal install, tick **Install OpenSSH server**, and **on the storage screen set `ubuntu-lv` to the maximum size** (the default leaves half the disk unused; `dominara` checks this and tells you how to fix it). Give the server a **DHCP reservation** on your router, then `ssh <user>@<server-ip>`.

**2. Get the tools and start the wizard** (on the server). If you did not use the one-line install above:

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/stingrayzboy/homeserver.git ~/homeserver-config && cd ~/homeserver-config
scripts/install-command.sh && ~/.local/bin/dominara
```


**3. Answer the questions.** The wizard looks at your computer (memory, disk, graphics, network, ports) and says what that means in plain words, asks what you want the server to do (movies, photos, files, shared folders, TV box, charts, web console, backups, remote access), shows **the plan** (what will be installed, where, how much memory, and the administrator steps), and **does nothing until you say yes**. Then it installs, and ends with **"Your turn"**: the few things only you can do in a browser or on a phone, with a tick that turns green when the server sees you did them.

## 🛠️ Managing your server

After the first run the command is on your PATH. **Everything you do later is one of these:**

| Command | What it does |
| --- | --- |
| `dominara` | the guided setup on a new server; **your server today** on one that is already set up |
| `dominara status` | what is installed and running, where it came from, and the address of each service |
| `dominara next` | **what is left for you to do**, with live ticks; also saved as `~/SERVER-NEXT-STEPS.txt`, with a QR code for your phone if `qrencode` is installed |
| `dominara add [module]` | add something later (a list to tick when you name none) |
| `dominara remove [module]` | take something off: **keeps your data by default**; deleting it needs you to type the module's name, and can copy it somewhere first |
| `dominara repair` | start what is installed but not running |
| `dominara db immich\|nextcloud shell\|dump\|reset-password` | the way into the databases (their passwords are generated; **you never type them**) |
| `dominara probe` | what this computer is, and what the server should do about it |
| `dominara module ...` | the engine underneath, with every option (`--dry-run`, `--yes`, `--all` ...) |
| `dominara help` | the same list, on the server |

Every screen takes `--plain` (no colour or boxes: for screen readers and slow connections), `--dry-run` (show the plan and change nothing) and `--yes` (do not ask to confirm). The modules are `media` (Jellyfin), `photos` (Immich), `files` (Nextcloud), `monitoring`, `settop` (the Kodi TV box), `nas` (shared folders), `console` (Cockpit), `remote` (Tailscale) and `backup`.

**What removal promises:** it shows every step first (`--dry-run` stops there); stops and removes the containers, their unit files, images and old image layers (an image another module uses is kept) and networks; **keeps your data unless you ask for it to go**; **never follows a link or crosses a mounted drive**; refuses to remove something another installed module needs; removes **only packages this project installed** (a server built before receipts asks for `--remove-packages`); and **never touches the backup drive, its repository or the encryption password file**. If it is interrupted, run it again and it finishes.

**Remote access** (`dominara add remote`) explains itself on a screen of its own and defaults to no. It signs in **with your phone** (a link and a QR code): no key or password is ever typed or stored, and public sharing (Funnel), exit nodes and subnet routing stay off. Removing it signs the computer out first, hands services back to your home network, and tells you the one step that is yours: delete the machine from your Tailscale admin page. *The newest part, and the one most in need of testing on a real phone: see the honest limits.*

**The databases.** Immich's and Nextcloud's database passwords are generated, kept in private files (mode 600) and never shown, because nobody should invent or remember them. If you ever need in, `dominara db <name> shell` opens a database prompt, `dump` writes a private copy, and `reset-password` changes the password everywhere it lives (for Nextcloud that includes the copy in its own `config.php`) and proves it works. Never change one by editing a file.

<details>
<summary>Prefer to do it all by hand? The original step-by-step.</summary>

Everything the wizard does is a script you can run yourself. The packages, the storage check, `bootstrap.sh`, the shared folders and the addresses:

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

</details>

## ⚙️ Settings

The numbers the scripts use (where the backup drive is mounted, how many snapshots to keep, how much free space the install needs, the server's address) are **settings**, each with a default equal to what the scripts always did, so you change nothing unless you want to.

```bash
scripts/config.sh show      # every setting, its value, and where the value came from
scripts/config.sh check     # find a typo or a wrong value: names the file and the line
```

To change one, put a line in `~/.config/homeserver/<file>.conf` (this machine) or `config/local/<file>.conf` (this checkout, not committed), for example `RETAIN_DAILY=14` in `backup.conf`, `SVC_IMMICH_SERVER_MEMORY_MAX=3g` (a memory limit) or `SERVICES_ENABLED="jellyfin nextcloud"` (which services run) in `services.conf`; then run `scripts/bootstrap.sh`, which writes the small drop-in files (`PORT_GRAFANA=3300` in `network.conf` moves a web page to another port and every place that used the number follows it; `EXPOSE_GRAFANA=localhost` keeps a page off your network; `BACKUP_SCHEDULE="*-*-* 02:00:00"` in `backup.conf` moves the backup; `PROM_RETENTION=90d` in `monitoring.conf` keeps metrics longer) and tells you which service to restart (it never restarts or stops anything itself); or set the variable for one run (`RETAIN_DAILY=14 backup/backup.sh`). The allowed settings and their defaults are in `config/*.example.conf`. A file is read, never run, and a mistake stops the script before it changes anything. **Passwords never go in these files**: names that look like secrets are refused. Design and roadmap: [`docs/PLATFORM_PLAN.md`](docs/PLATFORM_PLAN.md).

## ➕ Extras

On the wiki's **[Extras page](https://github.com/stingrayzboy/homeserver/wiki/Extras)**: hardware transcoding, **disk health (SMART)**, **GPU and heat graphs**. **Backups** have their own [page](https://github.com/stingrayzboy/homeserver/wiki/Backups): `dominara add backup` (or `scripts/setup-backup.sh`) makes a nightly, encrypted, restore-tested backup to a USB drive. It stopped my own small server twice from heat, so do the first run in a cool room.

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

## 🤝 Help make it better

This is a **community-run, open-source** project, and it is only as good as the number of different machines and people it has met. **You do not need to write code to help:**

- ⭐ **Star the repo** so others can find it, and tell one person who wants their own server.
- 🧪 **Try it on your hardware** and tell us what happened, good or bad: an AMD or NVIDIA machine, a Raspberry Pi or other ARM board, an old PC, a Wi-Fi-only laptop. The hardware step has fixtures for eleven kinds of machine; **a twelfth is a very welcome contribution** (see [`tests/fixtures/machines`](tests/fixtures/machines)).
- 🐛 **Report a bug** or a confusing sentence: [open an issue](https://github.com/stingrayzboy/homeserver/issues). Say what you ran, what you expected and what happened; never paste a password.
- 📝 **Improve the words.** The wizard speaks to people who have never used a terminal. If anything is unclear to you, it is unclear to them.
- 🧩 **Add a module.** A module is a folder (`modules/<name>/module.conf` and `next-steps.txt`) and a test: no wizard code to edit. See [`CONTRIBUTING.md`](CONTRIBUTING.md).
- 🔒 **Review the safety rules** (removal, passwords, the installer). The ones that matter most are written down in [`docs/PROJECT_CONTEXT.md`](docs/PROJECT_CONTEXT.md).

[`CONTRIBUTING.md`](CONTRIBUTING.md) explains how to run the tests (on a Linux VM, never on your own computer), the few rules that never bend, and how a change goes from idea to merged.

## ⚠️ Honest limits

- **One copy of your data on a USB drive in the same room is not a backup strategy.** The backup tooling is tested on VMs and **paused on my own server** (the first run overheated it). It only counts once the weekly restore test has passed.
- Tested on **Intel** machines and VMs. AMD, NVIDIA and ARM paths are untested on real hardware.
- **Remote access** is fully tested with stand-ins and up to the phone sign-in on a real machine; **the approval on a real phone and the sign-out against a real account are not yet verified.** Treat sign-out as unproven until someone has done it end to end.
- The Kodi TV box is verified at 1080p H.264; 4K, HEVC, HDR, a real USB remote and HDMI-CEC are not.
- It is a hobby project written down as I learned it, **with no warranty.** Back up before you trust it with anything you care about.

## 📚 More

[Wiki](https://github.com/stingrayzboy/homeserver/wiki): [Why Podman and Quadlet](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet) · [Hardware and buying guide](https://github.com/stingrayzboy/homeserver/wiki/Hardware-and-Buying-Guide) · [Monitoring](https://github.com/stingrayzboy/homeserver/wiki/Monitoring) · [Settings](https://github.com/stingrayzboy/homeserver/wiki/Settings) · [Troubleshooting](https://github.com/stingrayzboy/homeserver/wiki/Troubleshooting) · [Roadmap](https://github.com/stingrayzboy/homeserver/wiki/Roadmap)

| Path | What |
| --- | --- |
| `scripts/dominara`, `scripts/wizard.sh`, `lib/wizard.sh` | the command and the wizard's screens (`brand.conf` names the product and command) |
| `scripts/module.sh`, `lib/lifecycle.sh`, `modules/` | the engine: what each module is, and install, repair and remove |
| `scripts/probe.sh`, `lib/probe.sh` | the hardware step and its rules |
| `scripts/db.sh` | the way into the databases |
| `lib/tui.sh` | the terminal library (boxes, lists, prompts) with fallbacks for any terminal |
| `install.sh`, `scripts/make-release.sh` | the one-line installer and release tooling |
| `quadlet/` | One `.container` per service (plus the networks) |
| `scripts/` | also `bootstrap.sh` (installs the chosen containers), `check.sh`, `setup-*.sh`, `deploy.sh`, `drift.sh` |
| `monitoring/`, `host/`, `env/`, `systemd-user/`, `backup/` | Configs, dashboards, examples to adapt (placeholders, never real identifiers), secret templates, timers, backup scripts |
| `docs/` | `PROJECT_CONTEXT.md` (everything we know and why), `WIZARD_PLAN.md`, `PLATFORM_PLAN.md`, `RUNBOOK.md`, `HARDWARE_ACCELERATION.md`, `KODI_APPLIANCE.md` |
| `AGENTS.md` | Rules for an AI agent that helps build or run the server |

**Build it with an AI agent.** Open this repo in Claude Code, Cursor or Codex and point it at [`AGENTS.md`](AGENTS.md); try *"Read AGENTS.md and README.md. Check whether my server is ready. Only run read-only commands."* Keep your hands on the human parts (the installer, your router, passwords) and on anything that deletes.

*Thank you for trying it. If it works for you, a ⭐ helps the next person find it.*
