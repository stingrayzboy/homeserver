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
</p>

# 🏠 Build your own home server

Your **movies, photos and files on a used mini PC you own**, reachable from any device. Jellyfin (media), Immich (photos), Nextcloud (files), Samba (shared folders)
and Grafana + Prometheus (health), all rootless Podman containers described by the files in this repo.

**Time:** about 1 to 2 hours, plus about 7 GB of downloads. **Status:** running on my own mini PC; built from a clean install on two fresh VMs (the second by an agent that had only this README).
**Not included:** alerts, and backups (optional tooling, tested on a VM, paused on mine). [Details and history](https://github.com/stingrayzboy/homeserver/wiki).

## 🧰 What you need

- A **used mini PC**: x86, **8 GB RAM or more**, an SSD of 256 GB or more, wired Ethernet. Mine is an HP EliteDesk 800 G4 Mini (i5-8500T); Dell OptiPlex Micro and Lenovo Tiny should work (untested).
  An Intel CPU with integrated graphics also gives you hardware video transcoding.
- A **USB stick** (8 GB) and **another computer** to install from and to log in over SSH.
- Comfort copying commands into a terminal. Nice to have: a small UPS, a free [Tailscale](https://tailscale.com) account for remote access.

## 🪜 Quick start

Replace `<user>` and `<server-ip>` with your user name and the server's address (on your router's device list).

### 1. Install Ubuntu Server 26.04 LTS

Write the Ubuntu Server ISO to the stick (balenaEtcher), boot from it (HP: **F9** boot menu, **F10** BIOS), choose the minimal install, tick **Install OpenSSH server**, set a hostname and user.
**On the storage screen, edit `ubuntu-lv` and set its size to the maximum**: the default leaves half the disk unused (fixable later with
`sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`). Reboot, remove the stick, then `ssh <user>@<server-ip>`. Give the server a **DHCP reservation** on your router so its address never changes.

> ✅ `df -h /` shows close to your whole disk.

### 2. Install packages and get this repo (on the server)

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y podman git rsync ffmpeg vainfo samba smbclient smartmontools unattended-upgrades
sudo apt install -y intel-media-va-driver     # Intel graphics. AMD: mesa-va-drivers instead. No GPU, or a VM: skip this line
sudo loginctl enable-linger $USER             # lets your services start at boot
git clone https://github.com/stingrayzboy/homeserver.git ~/homeserver-config && cd ~/homeserver-config
```

Three folders, once: `~/homeserver-config` is this repo, `~/homeserver` holds your data, `~/homelab` holds monitoring data.

### 3. Run the setup script

```bash
scripts/bootstrap.sh
```

It creates the folders and owners, copies the configs, dashboards and service files, **asks for your passwords** (type your own, or press **Enter** to generate a strong one that is shown **once**: save it in a password manager),
downloads the images and starts everything. About 5 to 15 minutes. Safe to run again: it never overwrites passwords. Then:

```bash
scripts/check.sh        # expect "All good": 13 containers, every web page answers
```

If something is not up yet, wait a minute and run it again. If one stays down: `journalctl --user -u <name> -n 50` ([Troubleshooting](https://github.com/stingrayzboy/homeserver/wiki/Troubleshooting)).

### 4. Open it

| What | Address | First time |
| --- | --- | --- |
| Jellyfin (media) | `http://<server-ip>:8096` | Setup wizard; add your media folders (they are under `/media`) |
| Immich (photos) | `http://<server-ip>:2283` | Create the admin, then add the Immich phone app and turn on backup |
| Nextcloud (files) | `http://<server-ip>:8081` | User `admin`; password: `grep ADMIN_PASSWORD ~/homeserver/appdata/nextcloud/server.env` |
| Grafana (health) | `http://<server-ip>:3000` | User `admin`; password: `grep PASSWORD ~/homeserver/appdata/grafana/grafana.env`. The data sources and the Performance and Logs dashboards are already loaded |

That is a working server. Everything below is optional.

### 5. Shared folders for your Mac or PC

```bash
cd ~/homeserver-config
sudo cp host/smb.conf.example /etc/samba/smb.conf && sudo sed -i "s/YOUR_USER/$USER/g" /etc/samba/smb.conf
sudo smbpasswd -a $USER          # a Samba password, separate from your login password
sudo systemctl restart smbd
```

Mac: Finder, Go, Connect to Server, `smb://<server-ip>`. Windows: `\\<server-ip>`.

## ➕ Extras (each optional; run from `~/homeserver-config`)

**Hardware transcoding.** `bootstrap.sh` already lets Jellyfin use an Intel or AMD GPU it finds. Switch it on **inside Jellyfin** (Dashboard, Playback, Transcoding, VAAPI) and prove it works with [`docs/HARDWARE_ACCELERATION.md`](docs/HARDWARE_ACCELERATION.md). NVIDIA needs extra setup there.

**Disk health (SMART).** Real hardware only (skip in a VM). Use the disk's permanent name, never `sda`: the letters swap when you plug in a USB drive.

```bash
ls -l /dev/disk/by-id/ | grep -v -- -part        # find your disk, for example ata-CT480BX500SSD1_2221E634094B
DISK=<paste-your-disk-name-here>
sudo install -m 644 host/smartd.conf.example /etc/smartd.conf
sudo install -D -m 644 host/system/smartctl-exporter.container /etc/containers/systemd/smartctl-exporter.container
sudo sed -i "s/YOUR_DISK/$DISK/g" /etc/smartd.conf /etc/containers/systemd/smartctl-exporter.container
sudo systemctl enable --now smartmontools && sudo systemctl daemon-reload && sudo systemctl start smartctl-exporter
```

**GPU and heat graphs in Grafana** (Intel graphics; the heat part works on any Intel or AMD machine):

```bash
mkdir -p ~/.config/systemd/user
install -m 755 monitoring/gpu-metrics.sh ~/homelab/monitoring/gpu-metrics.sh
cp systemd-user/gpu-metrics.{service,timer} ~/.config/systemd/user/
systemctl --user daemon-reload && systemctl --user enable --now gpu-metrics.timer
```

**A web console (Cockpit)** on port **9091** (9090 is Prometheus's): graphs, logs, services, storage health, updates, a terminal and your containers. The port setting goes in **before** the package.
Open `https://<server-ip>:9091` and sign in with your server user. It can run commands as root, so keep it on your LAN and Tailscale and never forward it on your router.

```bash
sudo install -d /etc/systemd/system/cockpit.socket.d /etc/cockpit
sudo install -m 644 host/system/cockpit.socket.d/listen.conf /etc/systemd/system/cockpit.socket.d/listen.conf
sudo install -m 644 host/system/cockpit.conf /etc/cockpit/cockpit.conf
sudo apt-get install -y cockpit cockpit-podman cockpit-storaged cockpit-packagekit
sudo systemctl daemon-reload && sudo systemctl enable --now cockpit.socket
sudo ufw allow from 192.168.1.0/24 to any port 9091 proto tcp     # your own LAN range; add: sudo ufw allow in on tailscale0 to any port 9091 proto tcp
systemctl --user enable --now podman.socket
```

**Remote access.** Install Tailscale from [tailscale.com/download](https://tailscale.com/download/linux), then `sudo tailscale up`, and put the app on your phone and laptop.
**SSH keys only.** On your own computer: `ssh-copy-id <user>@<server-ip>`; then on the server `echo 'PasswordAuthentication no' | sudo tee /etc/ssh/sshd_config.d/10-keys-only.conf && sudo systemctl restart ssh`.
**Backups.** `scripts/setup-backup.sh` (a nightly, encrypted, restore-tested backup to a USB drive): read the [Backups page](https://github.com/stingrayzboy/homeserver/wiki/Backups) first. It stopped my own small server twice from heat, so do the first run in a cool room.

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

## 📚 More

[Wiki](https://github.com/stingrayzboy/homeserver/wiki): [Why Podman and Quadlet](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet) · [Hardware and buying guide](https://github.com/stingrayzboy/homeserver/wiki/Hardware-and-Buying-Guide) · [Monitoring](https://github.com/stingrayzboy/homeserver/wiki/Monitoring) · [Backups](https://github.com/stingrayzboy/homeserver/wiki/Backups) · [Network audit](https://github.com/stingrayzboy/homeserver/wiki/Network-Audit) · [Clean-install test report](https://github.com/stingrayzboy/homeserver/wiki/Clean-Install-Test-Report) · [Roadmap](https://github.com/stingrayzboy/homeserver/wiki/Roadmap).

| Path | What |
| --- | --- |
| `quadlet/` | One `.container` per service (plus the networks) |
| `scripts/` | `bootstrap.sh` (first setup), `check.sh`, `setup-secrets.sh`, `deploy.sh`, `drift.sh`, `setup-backup.sh` |
| `monitoring/`, `host/`, `env/`, `systemd-user/`, `backup/` | Configs, dashboards, examples to adapt (placeholders, never real identifiers), secret templates, timers, backup scripts |
| `docs/` | `RUNBOOK.md` (rebuild, update, rollback), `HARDWARE_ACCELERATION.md` |
| `AGENTS.md` | Rules for an AI agent that helps build or run the server |

**Build it with an AI agent.** Open this repo in Claude Code, Cursor or Codex and point it at [`AGENTS.md`](AGENTS.md); try *"Read AGENTS.md and README.md. Check whether my server is ready for step 3. Only run read-only commands."* Keep your hands on the human parts (the installer, your router, passwords) and on anything that deletes data.

*A hobby project written down as I learned it, with no warranty. Back up before you trust it with anything you care about.*
