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

> ⚠️ **Honest status (3 December 2026).** The services run on my server today. I followed this guide **from a clean
> Ubuntu Server install on a fresh VM**, which found and fixed seven bugs, then had **an agent that had only this README and
> `AGENTS.md`** do it again on another fresh VM, which found sixteen more, all fixed (both listed
> [below](#-what-a-clean-install-test-found)). The fixed units **run on my own server**. Monitoring now covers the whole machine,
> including the Intel GPU, in one Grafana page. It is **still not finished**: there is **no backup running** (the irreplaceable files are
> copies of originals kept on another machine), **nothing alerts you** when a number turns red, the fixes from the second run have **not
> been re-run from scratch**, Jellyfin's weekly auto-update is **not enabled or tested**, and power loss on real hardware is untested.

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
| 🔁 | **Rebuild or roll back** from git | this repo, <img src="https://cdn.simpleicons.org/podman" width="22" height="22" alt="podman"> Podman Quadlet | ✅ tested on a clean VM and applied to my own server |
| 🛟 | **Survive a dead disk** | n/a | ❌ no backup yet |

**At a glance:** 13 containers · 6 services · 1 SSD (48% free of 437 GB) · metrics, a logs search and a Task-Manager-style
dashboard · security updates install themselves.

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
| Updates | Add a tool such as Watchtower | `AutoUpdate=registry`, meant to roll back an unhealthy image (configured, not yet tested) |
| In git | One big file | One file per service, small diffs, and a drift check |
| Runs on Mac or Windows | Yes | No: Linux with systemd only |

**The honest trade-off:** Compose is easier to start with and works everywhere, and most apps ship a
Compose file, so I translated Immich and Nextcloud by hand. One unit, the SMART exporter, runs as root
because reading disk health needs raw device access. The full reasoning, a Compose-to-Quadlet cheat sheet
and when you should pick Compose instead are on the
[wiki page](https://github.com/stingrayzboy/homeserver/wiki/Why-Podman-and-Quadlet).

## 🗺️ Contents

[What you need](#-what-you-need) · [Step by step](#-step-by-step) · [Hardware acceleration](#-hardware-acceleration-the-easily-missed-part) · [Keeping it running](#-keeping-it-running) · [Host networking](#-which-containers-share-the-hosts-network-and-why) · [Clean-install test](#-what-a-clean-install-test-found) · [Backups](#-backups-do-this-before-you-trust-it) · [What I would do differently](#-what-i-would-do-differently) · [Repo layout](#-repo-layout) · [Troubleshooting](#-troubleshooting) · [Build it with an AI agent](#-build-it-with-an-ai-agent) · [Why Podman and Quadlet](#-why-podman-and-quadlet-not-docker-compose) · [Wiki](https://github.com/stingrayzboy/homeserver/wiki)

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
- **A GPU, if you want hardware video transcoding in Jellyfin.** Optional, but easy to get wrong: the cheapest reliable choice is a machine
  with an **Intel CPU that has integrated graphics** (that is what is verified here). AMD and NVIDIA work too, with more setup, and a virtual
  machine has none. See [Hardware acceleration](#-hardware-acceleration-the-easily-missed-part).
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
4. **Storage: don't accept the default layout without checking it.** The guided LVM install leaves **about half of the disk unallocated**:
   on two fresh 60 GB installs the root volume got 30.47 GB of a 60.95 GB volume group, and the other half sat unused. (On my HP the
   root volume ended up using the whole disk.) Avoid it **in the installer**: on the *Storage configuration* screen, find the
   `ubuntu-lv` logical volume, choose **Edit**, set **Size** to the maximum it offers, then **Save**. I can't automate that screen, so
   check the result afterwards (below). If you missed it, fix it later, while everything is running:
   `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`. I tested that fix: 30 GB to 60 GB with no downtime.
5. Reboot, remove the stick, and log in from your other computer: `ssh <user>@<server-ip>`.

In your router, give the server a **DHCP reservation** so its address never changes.

> ✅ **You should see:** `lsb_release -d` says Ubuntu 26.04 LTS. `sudo vgs` shows `VFree` as `0` or a few MB. If it shows tens of GB
> free, the root volume was left small: run the `lvextend` line above, and `df -h /` will then show close to your whole disk.

### 2. 🔧 Basic setup

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y unattended-upgrades podman samba smbclient smartmontools rsync ffmpeg vainfo
sudo loginctl enable-linger <user>                  # user services start at boot
```

**Graphics driver (only if you want hardware transcoding; pick the line that matches your machine).** Not sure what you have?
Run `lspci -nn | grep -i -E 'vga|3d|display'` and read [Hardware acceleration](#-hardware-acceleration-the-easily-missed-part).

```bash
sudo apt install -y intel-media-va-driver intel-gpu-tools    # Intel integrated graphics (5th gen Core and newer)
sudo apt install -y mesa-va-drivers                          # AMD GPU or APU            (untested here)
# NVIDIA: driver + NVIDIA Container Toolkit + a CDI spec. See docs/HARDWARE_ACCELERATION.md (untested here)
# No GPU, or a virtual machine: install nothing.
```

Security updates (`unattended-upgrades`) are already switched on by a default Ubuntu Server install.

Put your SSH key on the server so you never type a password (run this on your own computer):
`ssh-copy-id <user>@<server-ip>`. Then, if you like, turn off password logins by adding
`PasswordAuthentication no` to `/etc/ssh/sshd_config.d/10-keys-only.conf` and running
`sudo systemctl restart ssh`.

Install Tailscale from [tailscale.com/download](https://tailscale.com/download/linux), then
`sudo tailscale up`, and install the Tailscale app on your phone and laptop.

> ✅ **You should see:** `podman --version` prints 5.x. `loginctl show-user $USER | grep Linger` prints `Linger=yes`.
> `systemctl is-enabled unattended-upgrades` prints `enabled`. `ls /dev/dri` shows `renderD128` on a machine with a supported GPU,
> and **no** `renderD*` in a virtual machine.

### 3. 📥 Get this repo and make the folders

```bash
git clone https://github.com/<your-account>/homeserver.git ~/homeserver-config
mkdir -p ~/homeserver/{data/photos,data/nextcloud,media/{movies,tv,music,homevideos},shared} \
         ~/homeserver/appdata/{immich/postgres,immich/model-cache,nextcloud/postgres,nextcloud/html,grafana} \
         ~/homeserver/jellyfin/{config,cache} \
         ~/homelab/monitoring/{grafana,prometheus/data,textfile,loki,alloy-data}

# Prometheus and Grafana run as their own users inside their containers (65534 and 472). A folder you
# just created belongs to "container root", so they can't write to it: Prometheus crashes at start
# ("Unable to create mmap-ed active query log"). Give each folder to the user its container uses:
podman unshare chown -R 65534:65534 ~/homelab/monitoring/prometheus/data
podman unshare chown -R 472:0 ~/homelab/monitoring/grafana
podman unshare chown -R 10001:10001 ~/homelab/monitoring/loki      # Loki runs as user 10001
```

> ✅ **You should see:** `ls ~/homeserver` prints `appdata data jellyfin media shared`, and
> `podman unshare ls -ldn ~/homelab/monitoring/prometheus/data` shows the owner `65534`.

### 4. 🔐 Create your secrets

Each service reads a private env file (database and admin passwords) that is **never** committed. One script creates them all:

```bash
cd ~/homeserver-config && scripts/setup-secrets.sh
```

For each secret it asks you to **type your own** (12 or more characters; nothing you type is shown, and you confirm it) or to **press Enter**, which
generates a strong random password and **shows it to you once**, so copy it into a password manager. It also asks for the address you use to reach
Nextcloud (it suggests this machine's). Everything is saved in private files (mode 600) on the server, and the two files that must agree (each database
password, in the service's env file and in its database's) are kept identical.

Safe by design: it **never overwrites** an existing env file (a database password is fixed when the database is first created, so changing it later
locks the service out), it refuses a half-finished set instead of guessing, and passwords are typed or generated on the server, never in a command line.
Using `scripts/deploy.sh` from another computer? It offers the same thing automatically when these files are missing. With no person at a terminal (an AI
agent, a script) it generates quietly and does **not** print the passwords: it tells you how to read them. Add `--print` to override.

<details>
<summary>Prefer to do it by hand? The same thing without the script</summary>

Copy each template and fill it in. `CHANGE_ME` marks what you must set. Generate passwords with `openssl rand -base64 24`.

| Template in `env/` | Copy it to |
| --- | --- |
| `immich-server.env.example` | `~/homeserver/appdata/immich/server.env` |
| `immich-postgres.env.example` | `~/homeserver/appdata/immich/postgres.env` |
| `nextcloud-server.env.example` | `~/homeserver/appdata/nextcloud/server.env` |
| `nextcloud-postgres.env.example` | `~/homeserver/appdata/nextcloud/postgres.env` |
| `grafana.env.example` | `~/homeserver/appdata/grafana/grafana.env` |

Rules that matter: the database password in `immich-server.env` must equal the one in
`immich-postgres.env` (same for Nextcloud), and `NEXTCLOUD_TRUSTED_DOMAINS` must be your server's
address. This block does all of it: it copies the templates with mode 600, makes a random password for each
database and for the admin logins, and keeps each pair identical (replace `<server-ip>` first). It was run on a clean VM.

```bash
cd ~/homeserver-config/env; A=~/homeserver/appdata
install -m 600 immich-server.env.example      $A/immich/server.env
install -m 600 immich-postgres.env.example    $A/immich/postgres.env
install -m 600 nextcloud-server.env.example   $A/nextcloud/server.env
install -m 600 nextcloud-postgres.env.example $A/nextcloud/postgres.env
install -m 600 grafana.env.example            $A/grafana/grafana.env
PW_IMMICH=$(openssl rand -hex 24); PW_NC=$(openssl rand -hex 24)
sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=$PW_IMMICH|" $A/immich/server.env
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$PW_IMMICH|" $A/immich/postgres.env
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$PW_NC|" $A/nextcloud/server.env $A/nextcloud/postgres.env
sed -i "s|^NEXTCLOUD_ADMIN_PASSWORD=.*|NEXTCLOUD_ADMIN_PASSWORD=$(openssl rand -hex 24)|; s|^NEXTCLOUD_TRUSTED_DOMAINS=.*|NEXTCLOUD_TRUSTED_DOMAINS=<server-ip>|" $A/nextcloud/server.env
sed -i "s|^GF_SECURITY_ADMIN_PASSWORD=.*|GF_SECURITY_ADMIN_PASSWORD=$(openssl rand -hex 24)|" $A/grafana/grafana.env
unset PW_IMMICH PW_NC
```

Your logins are now in those files (for example `grep ADMIN_PASSWORD $A/nextcloud/server.env`): note them in a password manager.
For `POSTGRES_INITDB_ARGS`, check Immich's current documentation.


</details>

> ✅ **You should see:** `grep -l CHANGE_ME ~/homeserver/appdata/*/*.env` prints **nothing**, and
> `stat -c '%a' ~/homeserver/appdata/*/*.env` prints `600` for every file.

### 5. 🚀 Start the services

The `quadlet/` folder holds one file per service. Podman's Quadlet turns each into a systemd
service that restarts on failure and starts at boot.

```bash
mkdir -p ~/.config/containers/systemd
cp ~/homeserver-config/quadlet/* ~/.config/containers/systemd/
cp ~/homeserver-config/monitoring/prometheus.yml ~/homelab/monitoring/prometheus/
cp ~/homeserver-config/monitoring/{loki-config.yml,alloy.alloy} ~/homelab/monitoring/
systemctl --user daemon-reload
systemctl --user start jellyfin immich-server immich-machine-learning nextcloud prometheus grafana loki alloy
```

The first start downloads about 7 GB of images, so the time depends on your connection: about three minutes on a fast one, about
13 on a slow one. To watch the download instead of waiting blind, pull the images first:
`grep -h '^Image=' ~/.config/containers/systemd/*.container | sed 's/^Image=//' | sort -u | xargs -n1 podman pull`. Starting `immich-server` also starts its database and cache, but **not**
`immich-machine-learning` (the search and face-recognition container), so it is in the list above. After a reboot
every unit starts by itself. Then check them:

```bash
podman ps                      # every container should say (healthy) after a minute or two
journalctl --user -u immich-server -n 50      # logs for one service
```

**Machine-specific settings go in a drop-in, not in the unit.** Jellyfin needs your server's address, and (only for hardware
transcoding) one GPU file that matches your graphics. Read [Hardware acceleration](#-hardware-acceleration-the-easily-missed-part)
first. You can do this before the first start or after: Jellyfin just restarts.

```bash
mkdir -p ~/.config/containers/systemd
cp -r ~/homeserver-config/host/quadlet-overrides.example/jellyfin.container.d ~/.config/containers/systemd/
cd ~/.config/containers/systemd/jellyfin.container.d
nano 10-local.conf          # replace SERVER_IP with your server's address; keep the :8096 after it
ls /dev/dri                 # a renderD128 here means you can use a GPU file. Copy exactly ONE, or none:
cp 20-gpu-intel-or-amd.conf.example 20-gpu.conf   # Intel or AMD   (skip this line with no GPU, or in a VM)
# cp 20-gpu-nvidia.conf.example 20-gpu.conf       # NVIDIA: needs the extra setup in docs/HARDWARE_ACCELERATION.md first
systemctl --user daemon-reload && systemctl --user restart jellyfin
```

Drop-ins **add to** list settings, so never repeat a line that is already in `quadlet/jellyfin.container`: Podman
refuses to start the container. `scripts/deploy.sh` never touches `*.d` folders, so your settings survive updates.
**A GPU file on a machine with no `renderD128` stops Jellyfin from starting**, so copy it only when the device exists.
Then switch hardware transcoding on **inside Jellyfin** (it is off by default) and prove it works: steps 3 to 5 of the
[hardware guide](docs/HARDWARE_ACCELERATION.md).

**GPU load and CPU heat-throttling in Grafana (optional).** A small script reads the kernel's own counters (no root, no extra container) and
node-exporter passes them on. The GPU part is Intel-only; the throttling part works on any Intel or AMD x86 machine. It was verified on real hardware: about 0% busy at idle and 99.7% during a hardware encode.

```bash
install -m 755 ~/homeserver-config/monitoring/gpu-metrics.sh ~/homelab/monitoring/gpu-metrics.sh
cp ~/homeserver-config/systemd-user/gpu-metrics.{service,timer} ~/.config/systemd/user/
systemctl --user daemon-reload && systemctl --user enable --now gpu-metrics.timer
```

Grafana loads its two data sources and the Performance and Logs dashboards from files, so there is nothing to click: run
`HOMESERVER=<user>@<server-ip> scripts/install-grafana-provisioning.sh` once (it copies them to `~/homelab/monitoring/grafana-provisioning`), then start Grafana.
The Performance dashboard is the whole-server, Task-Manager-style page (CPU, memory, GPU, disk, network, temperatures, SSD health). It is generated by
`python3 monitoring/grafana/make_performance_dashboard.py`: edit the script, not the JSON. For deep dives also import dashboard **1860**
(Node Exporter Full), as above. Pick the Performance dashboard as your home page under Administration, Default preferences. On AMD or NVIDIA the GPU script writes
nothing and the GPU panels stay empty: see [`docs/HARDWARE_ACCELERATION.md`](docs/HARDWARE_ACCELERATION.md).

Then open:

- Jellyfin: `http://<server-ip>:8096` (the `:8096` matters, also in the drop-in below; finish the setup wizard, add your media folders)
- Immich: `http://<server-ip>:2283` (create the admin, then add the Immich app on your phone and
  turn on backup)
- Nextcloud: `http://<server-ip>:8081`
- Grafana: `http://<server-ip>:3000`. The Prometheus and Loki data sources and the Performance and Logs dashboards are already there (provisioned from files; Prometheus is at
  `http://host.containers.internal:9090`, **not** `localhost`, because Grafana is not on the host network). Only dashboard **1860**, "Node Exporter Full", is imported by hand
  (Dashboards, New, Import). Provisioned dashboards cannot be saved from the browser: change the generator and copy the files again.

> ✅ **You should see:** within about three minutes `podman ps` lists **13** containers: 11 `(healthy)`, plus `loki` and `alloy`, which are image-minimal and have no healthcheck (Prometheus watches them instead; Loki says "not ready" for about 90 seconds on a fresh start). A SMART exporter joins them if you do step 7: it runs as root, so it is not in this list, and every line of this prints `200`
> (use `127.0.0.1`, not `localhost`: see the [host networking](#-which-containers-share-the-hosts-network-and-why) note):
>
> ```bash
> for t in 8096:/health 2283:/api/server/ping 8081:/status.php 3000:/api/health 9090:/-/ready; do
>   echo "port ${t%%:*} -> $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:${t%%:*}${t#*:})"; done
> ```
>
> If a container stays `unhealthy` or missing: `journalctl --user -u <name> -n 50`, and see [Troubleshooting](#-troubleshooting).

### 6. 📁 Network shares

Copy `host/smb.conf.example` over `/etc/samba/smb.conf`, put your user name in place of `YOUR_USER`, then:

```bash
sudo cp ~/homeserver-config/host/smb.conf.example /etc/samba/smb.conf
sudo sed -i "s/YOUR_USER/$USER/g" /etc/samba/smb.conf
sudo smbpasswd -a <user>        # a Samba password, separate from your login password
sudo systemctl restart smbd
```

On a Mac, Finder, Go, Connect to Server, `smb://<server-ip>`. On Windows, `\\<server-ip>`.

> ✅ **You should see:** `smbclient -L //localhost -U <user>` lists `Movies`, `TV`, `Music`, `Shared` and `Home Videos`, and from another
> computer you can open `smb://<server-ip>` and create a file in `Shared`.

### 7. 💽 Disk health

```bash
ls -l /dev/disk/by-id/ | grep -v -- -part     # your disk's PERMANENT name, e.g. ata-CT480BX500SSD1_2221E634094B
DISK=ata-CT480BX500SSD1_2221E634094B  # <- change to yours. Not sda: the letters swap when you plug in a USB drive (I learned this the hard way)
sudo cp ~/homeserver-config/host/smartd.conf.example /etc/smartd.conf
sudo cp ~/homeserver-config/host/system/smartctl-exporter.container /etc/containers/systemd/
sudo sed -i "s/YOUR_DISK/$DISK/g" /etc/smartd.conf /etc/containers/systemd/smartctl-exporter.container   # 2 places
sudo systemctl enable --now smartmontools
sudo systemctl daemon-reload && sudo systemctl start smartctl-exporter
```

The sample config runs a short disk test daily at 02:00 and a long one on Saturdays at 03:00.
Prometheus already scrapes the exporter. Skip this step and the `smartctl` target in Prometheus stays red: that is expected, not a fault. Note that `smartd` only mails `root`, which goes nowhere
unless you set up mail, so **nothing alerts you yet**.

> ✅ **You should see (real hardware):** `sudo smartctl -H /dev/<disk>` says `PASSED` or `OK`, and the `smartctl` target in Prometheus is up.
> **In a virtual machine**, `smartd` refuses to run (`ConditionVirtualization`), and the disk has no real SMART data (`smartctl -H` may still print OK, which means nothing): skip this step.

## 🎞️ Hardware acceleration: the easily missed part

Hardware transcoding is the feature most likely to look finished while doing nothing: Jellyfin **silently falls back to the CPU**. It needs
four separate things, and missing any one of them looks the same from the outside.

| # | Needed | How to check |
| :-: | --- | --- |
| 1 | A GPU the machine can see | `lspci -nn \| grep -i -E 'vga\|3d\|display'` (an iGPU can be disabled in the BIOS) |
| 2 | A host driver | `vainfo` lists your GPU (Intel, AMD), or `nvidia-smi` (NVIDIA) |
| 3 | The device handed to the container | `podman exec jellyfin ls -l /dev/dri` shows `renderD128` |
| 4 | Switched on **inside Jellyfin** (off by default) | Dashboard, Playback, Transcoding; then the transcode log says `h264_vaapi` or `h264_nvenc`, **not** `libx264` |

| You have | Use | Status here |
| --- | --- | --- |
| **Intel integrated graphics** | VAAPI or QSV, with `intel-media-va-driver` | **Verified** on my server |
| **AMD GPU or APU** | VAAPI, with `mesa-va-drivers` | Untested |
| **NVIDIA GPU** | NVENC, with the driver, the NVIDIA Container Toolkit and a CDI spec | Untested |
| **No GPU, or a virtual machine** | CPU transcoding. Copy no GPU file | Verified: Jellyfin runs |

Be aware that "has a GPU" is not "can use it": the Windows PC I used to host my test VM has an NVIDIA RTX 3060 Ti, but Hyper-V cannot pass it to a Linux VM.

The full guide, with driver packages, the per-vendor drop-ins, the proof steps and a checklist of what people miss, is in
[`docs/HARDWARE_ACCELERATION.md`](docs/HARDWARE_ACCELERATION.md).

## 🔄 Keeping it running

> 📌 The healthchecks, exact version pins and `RestartSec` described here **run on a clean VM and on my own server**
> (deployed 3 December). **The weekly Jellyfin auto-update and its rollback have not been run anywhere**: the label is
> in the unit, but the timer is not enabled.

- **Health:** every unit except `loki` and `alloy` has a healthcheck, so `podman ps` shows `(healthy)` or `(unhealthy)`. Those two have no shell in their images, so Prometheus scrapes them instead (`up{job="loki"}`), and the Performance dashboard's Sources panel shows them.
- **Security updates** install themselves (`unattended-upgrades`).
- **Image updates are deliberate.** Immich and Nextcloud are pinned to exact versions because they
  change their databases when they upgrade: read the release notes, back up, then change the tag.
  Only Jellyfin updates itself, weekly on Sundays, and rolls back if the new image is not healthy.
- **Drift:** `scripts/drift.sh` (read-only) tells you if the server no longer matches this repo, in seven groups (the last one is whether the backup is actually working): the container units; the config files,
  scripts and timers you copied by hand; whether each container runs the image its unit pins and was restarted after its unit changed; the secret files
  (present, mode 600, filled in: their contents are never read); the root-level SMART unit; and the Grafana dashboards and data sources. It masks secret-looking
  values in any diff and exits 1 on drift. `scripts/deploy.sh` pushes changes from your computer (a dry run unless you pass
  `--apply`). Both need `export HOMESERVER=<user>@<server-ip>` first.
- **Rolling back a deploy:** `deploy.sh --apply` first saves the old units to `~/.config/containers/systemd.bak-<time>`.
  Copying them back is **not enough on its own**: `rsync -a --delete --exclude='*.d' ~/.config/containers/systemd.bak-<time>/ ~/.config/containers/systemd/`,
  then `systemctl --user daemon-reload`, then restart the units that changed. Details in the runbook.
- **Rebuilding, updating and rolling back:** see [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

## 🖥️ A web console for the server (optional)

[Cockpit](https://cockpit-project.org) is a browser console for Ubuntu servers: live CPU, memory, disk and network graphs, logs, services, storage and SMART health, pending updates, a terminal, and your Podman containers. Sign in with your normal user name and password.
Its default port, 9090, is Prometheus's here, so it is moved to **9091** (install the drop-in **before** the package, so Cockpit can never grab 9090 at boot ahead of Prometheus).

```bash
sudo install -d /etc/systemd/system/cockpit.socket.d /etc/cockpit
sudo install -m 644 host/system/cockpit.socket.d/listen.conf /etc/systemd/system/cockpit.socket.d/listen.conf
sudo install -m 644 host/system/cockpit.conf /etc/cockpit/cockpit.conf          # signs you out after 15 idle minutes
sudo apt-get install -y cockpit cockpit-podman cockpit-storaged cockpit-packagekit
sudo systemctl daemon-reload && sudo systemctl enable --now cockpit.socket
sudo ufw allow from 192.168.1.0/24 to any port 9091 proto tcp comment cockpit   # your LAN only: use your own range
sudo ufw allow in on tailscale0 to any port 9091 proto tcp comment cockpit      # and Tailscale, if you use it
systemctl --user enable --now podman.socket                                      # lets the Podman page see your rootless containers
```

Open `https://<server-ip>:9091` (a self-signed certificate: accept the browser warning once). **Treat it like SSH:** it can run commands as root for a user with sudo, so keep the port on your LAN and Tailscale (never forward it on the router) and use a strong password.
Your services are Quadlet units that restart themselves: stop or start them from Cockpit's **Services** page (switch to "User" services), not from the Podman page, or systemd will start them again.

## 🖱️ A desktop in your browser (optional)

A full Linux desktop (XFCE, with a web browser, a terminal and a file manager) that you use from any browser with mouse and keyboard, much like a remote-desktop app. It is **a separate desktop running in a container** (linuxserver's Webtop), not the server's own screen: the server stays a headless server with no desktop installed, and this one can be removed with one command.
It is **off by default**. Switch it on for your installation:

```bash
echo webtop >> optional/enabled        # a local file, not committed: it lists the optional services you want
HOMESERVER=<user>@<server-ip> scripts/deploy.sh --apply
```

`deploy.sh` then asks for the desktop's password (type one, or press Enter and a strong random one is generated and shown once), pulls the image (about 3 GB the first time) and starts it. Open the firewall for your LAN and Tailscale only, then browse to `https://<server-ip>:3010` (self-signed certificate: accept the warning once) and sign in as `admin`:

```bash
sudo ufw allow from 192.168.1.0/24 to any port 3010 proto tcp comment webtop     # use your own LAN range
sudo ufw allow in on tailscale0 to any port 3010 proto tcp comment webtop
```

**Good to know:**
- **You are `abc`, not your server login.** The desktop is a sandboxed account inside the container (its home is the desktop's own `config` folder). It is deliberately not `faraz`, and it cannot be renamed: 14 of the image's start-up scripts name `abc`. For your real shell, open the terminal in the desktop and run `ssh <user>@<server-ip>`.
- **The screen is fixed at 1600x900, 96 DPI, 30 fps to start (max 60).** By default the desktop is sized to your browser's full pixel count (2944x1600 on a Retina Mac): tiny text and a heavy software-encoding load on a small CPU. Change `SELKIES_MANUAL_WIDTH`, `SELKIES_MANUAL_HEIGHT`, `SELKIES_SCALING_DPI` (96, 120, 144, ...) and `SELKIES_FRAMERATE` in `optional/webtop.container`, then `deploy.sh --apply`. The server locks the resolution, so the picker in the page's sidebar cannot override it.
- **A sign-in prompt in the browser is normal.** User `admin`, the password from `deploy.sh` (or read it from `~/homeserver/appdata/webtop/webtop.env`).

It sees your media and `shared` folders **read-only** (open `/media` or `/shared` in the file manager). The container is limited to 2 cores and 2 GB, so a runaway browser tab cannot take the server with it. **It has internet and LAN access and anyone who gets in can use it:** a strong password, and never forward 3010 on your router. To remove it: delete the line from `optional/enabled`, run `deploy.sh --apply`, and `rm -r ~/homeserver/appdata/webtop`.

## 🛟 Backups: do this before you trust it

> **Status on my own server: removed again (4 December).** The first backup shut the machine down twice (its hardware thermal protection cut the power: the small CPU was allowed to burst far above what the case can cool). Everything below is **tested on a VM, including a full rebuild**, and stays here for you; I will try again after fixing the cooling. I chose not to cap the CPU on my server; if yours is a small mini PC and you want a safety margin, `host/system/homeserver-cpu-cap.service` does it (turbo off, lower power limits).

> **Optional, and nothing else depends on it.** The server installs, runs, updates (`deploy.sh`) and passes `drift.sh` without a backup: skip this section, and the dashboard's Backup panels simply say "Not set up". It is here because one SSD holding everything is a real risk, and the day your photos matter, you will want it.

An external USB drive and one script give you a **nightly, encrypted, tested backup**. Plug the drive in, then run this **on the server, at the keyboard**
(it asks for your sudo password, shows you what is on the drive, and **erases it only after you type the confirmation**):

```bash
ssh -t <user>@<server-ip> 'cd ~/homeserver-config && scripts/setup-backup.sh'      # one disk? it finds the USB drive; otherwise add --device /dev/sdX
```

It makes one ext4 partition (mounted at `/mnt/backup` by UUID with `nofail`, so a missing drive never blocks boot), installs restic, makes the backup's
encryption password (type your own or let it generate one, shown once: **save it in a password manager, because without it the backup cannot be read**),
and installs three scripts and two timers:

| What | When | What it does |
| --- | --- | --- |
| `backup/backup.sh` | every night, 03:30 | Dumps both databases and checks the dumps, then `restic backup` under `podman unshare`, keeps 7 daily, 4 weekly and 12 monthly snapshots, and writes metrics. **It refuses to run if the right drive is not mounted**, so a missing drive can never fill the SSD. A restic warning (unreadable files) counts as a failed backup, not a success |
| `backup/verify.sh` | Sundays, 05:30 | Proves it can be restored: `restic check` (a random tenth of the data, all of it on the first Sunday of the month), restores the database dumps, then restores 20 random files and compares them byte for byte with the live copies |
| `backup/host-snapshot.sh` | every night, 03:15, **as root** | Packs `/etc`, the Samba passwords, the Tailscale identity and package lists into `~/backup-host` (mode 700) so the 03:30 backup can include what only root can read. Installed root-owned in `/usr/local/sbin` (a file you can edit must never run as root) |
| `backup/restore.sh` | when you need it | `list`, `ls`, `get <snapshot> <empty-folder>` (never writes over live data), `db immich` or `db nextcloud` (fetches the dump; `--load` replaces the live database after you type a confirmation) |
| `backup/restore-server.sh` | after a disaster, or to make a copy | **Rebuilds a whole server from the backup** (below) |

**What is backed up: the whole server, so you can rebuild it.** Everything under `~/homeserver` (photos, Nextcloud files and app, **movies, TV, music, home videos, `shared`**, Jellyfin settings, the env files) and `~/homelab` (monitoring configs, Grafana, Prometheus and Loki history, these scripts), the two databases (dumped, with their **users**), your unit files and SSH keys, and a **nightly root-level snapshot of `/etc`** (Samba and its password database, SMART, SSH, network, the Tailscale identity) plus package, disk and network lists. Left out on purpose: the live Postgres folders (the dumps replace them), caches that rebuild themselves (Jellyfin's cache, Immich's model cache) and container images (pinned by digest, pulled again). About 200 GB on my server (22% of the 1 TB drive). To change the list, edit `backup/backup.sh`.

The Performance dashboard has a **Backup** section: age of the last good backup, last result, restore-test result and age, whether the drive is connected, space left.
`scripts/drift.sh` fails if a timer is stopped, the drive is missing, the last backup is more than 36 hours old or the last restore test failed.

Look inside or restore (all on the server):

```bash
~/homelab/backup/restore.sh list
~/homelab/backup/restore.sh get latest ~/restore-test ~/homeserver/data/photos/library      # into a NEW folder; copy back what you need
~/homelab/backup/restore.sh db immich                                                       # fetch and check the dump; add --load to replace the live database
```

> ⚠️ **Why `podman unshare`.** Files that Nextcloud and the databases own show up on the host under IDs your own user can't read. Run as a normal user, restic prints one warning and
> **silently leaves them out**: I watched it skip the whole Nextcloud data folder, and `du` reported my Nextcloud data as 4 KB when it is actually 67 MB. The scripts handle it.

### 🏗️ Rebuild the whole server (dead SSD) or make a copy

On a **fresh Ubuntu LTS install with the same user name**, with the backup drive attached, and the backup password (from your password manager) saved as `~/homeserver/appdata/backup/restic-password`, mode 600
(the copy that was on the lost SSD is gone, which is why the password lives in a password manager). Copy `backup/restore-server.sh` and `backup/restore.sh` from this repo to the machine, then:

```bash
./restore-server.sh --mode disaster            # shows the plan and changes nothing
./restore-server.sh --mode disaster --apply    # asks you to type REBUILD, then does it
```

It installs the packages, restores the data and unit files, restores the machine settings (`/etc` subset), starts the databases empty and loads them from the dumps (roles first), creates the folders the units mount, starts everything, and hands the backup drive back to the nightly backup.
**`--mode clone`** is for an *additional* server: the same software, settings and data, but a **new machine identity**. It leaves out the SSH host keys, hostname, Tailscale identity and machine-id, so the copy cannot collide with the original (give it its own name, run `sudo tailscale up`, give it its own address).
Neither mode touches `/etc/fstab`, the network config or the user database: the new install's own are right for the new disk, and the old ones are copied to `~/restore-host-reference` for you to read. It refuses to run over a server that already has data (`--force` overrides).

**Scaling out: be clear about what a clone is.** A clone is an independent **copy**, not a second node of the same server. Two copies do not share photos, accounts, watch history or databases, so putting a load balancer in front of them would show different people different data.
To really scale out, the *state* has to move out of the box first: the Postgres databases onto a shared database server, the photo and file folders onto shared storage (NFS or object storage), Immich and Nextcloud configured for several app servers (shared sessions and cache), and Jellyfin kept as one instance (it keeps its library and watch state locally and is not built to run in parallel). Stateless helpers such as `immich-machine-learning` can already be run on another machine. `restore-server.sh --mode clone` is the way to stamp out those new app machines with the right software and settings, once the shared pieces exist. Today it is also a way to run a **test copy** or a **warm spare**.

**Tested on a VM** against a fake USB drive, **including a full disaster drill**: I recorded a checksum, owner and mode for all 28,848 files plus a marker row in both databases, moved the entire server state aside (a dead SSD), and rebuilt it from the backup and the password alone. All 13 containers came back healthy; every photo, video, Nextcloud file (owner `33:33` kept) and env file was byte-identical (only Immich's own marker files and Jellyfin's logs and task state differ, because the apps ran again), both markers and all 86 and 140 tables were back, and `scripts/drift.sh` reported no drift. Clone mode left out all machine identity. The drill found four bugs a normal backup test would never have caught (restic cannot set the owner of `/home` itself; Nextcloud's dump needs a database role that dumps leave out; the units mount cache folders the backup skips; and my first list of `/etc` files to restore was far too broad). Earlier tests: the first backup in 10 s and a second in 6 s, a restore with matching checksums and the original owners (`33:33`), the Immich database replaced from a dump
(a table added after the snapshot disappeared; Immich healthy in 46 s), and every failure planted on purpose was caught: drive unplugged (backup refuses, nothing written to the SSD),
a live file changed behind the backup's back, a stored pack damaged, a stopped timer and a stale backup.

**The first backup is the heaviest thing this small server does, so the scripts are gentle.** They use at most two cores and 3 GB of memory at the lowest priority, **wait if a package upgrade is running** (apt, dpkg or the daily `apt-daily-upgrade`), clear the stale lock a crashed run leaves behind, and **pause restic if the CPU reaches 88 °C and resume at 80 °C** (`BACKUP_PAUSE_AT` / `BACKUP_RESUME_AT`). Start the first run when the room is cool, with the USB drive in a rear port, and watch it (`journalctl --user -u homeserver-backup -f`). My first attempt ended with the whole server frozen (below), so I would not leave a first run unattended.

**This is one copy, in the same building.** The 3-2-1 rule still needs a copy offsite (Backblaze B2, or a machine on your Tailscale network). Not built yet.

## 🔒 Which containers share the host's network, and why

By default a container gets its own network and you publish only the ports it needs. `Network=host` removes that wall:
the container shares the machine's whole network. This repo audited every container that used it (3 December 2026) and
moved the two that didn't need it:

| Container | Network | Why |
| --- | --- | --- |
| node-exporter | **host** | **Needed.** It reports the host's own network, disk and CPU. In its own network it would report the container's. |
| Prometheus | **host** | **Needed, for now.** It scrapes the SMART exporter, which listens only on the host's loopback (`127.0.0.1:9633`). A container on its own network can't reach a host loopback address. |
| Grafana | own network, port 3000 | Moved off the host. One web port. Reaches Prometheus at `http://host.containers.internal:9090`. |
| Jellyfin | own network, ports 8096 and UDP 7359 | Moved off the host. It was there for DLNA and discovery, but DLNA and UPnP are unused. UDP 7359, which lets Jellyfin apps find the server, **answered a real LAN broadcast** in testing, and Jellyfin still sees each client's real address. |
| Everything else | own networks | Already that way |

Each `Network=host` that remains has a comment in its unit saying why. To audit your own:
`podman inspect --format '{{.Name}} {{.HostConfig.NetworkMode}}' $(podman ps -q)` and
`grep -l '^Network=host' quadlet/*.container`.

**If you already run Grafana on the host network** (as my server did), the data source still says `localhost:9090` and goes red
after the move. Change it once, keeping its identity, so your dashboards carry on working:

```bash
curl -u admin:<password> -H 'Content-Type: application/json' -X PUT \
  http://localhost:3000/api/datasources/uid/<datasource-uid> \
  -d '{"name":"prometheus","type":"prometheus","uid":"<datasource-uid>","url":"http://host.containers.internal:9090","access":"proxy","isDefault":true}'
```

(Find the uid with `curl -u admin:<password> http://localhost:3000/api/datasources`.) I tested this on the VM and then ran it on my own server: the uid stayed the same, the data source reported OK
(after a few seconds, while Grafana dropped its cached copy of the old settings), both dashboards were still listed, and a query
through Grafana returned all three Prometheus targets.

**One quirk of moving Jellyfin off the host network:** on the server itself, `curl localhost:8096` now fails while `127.0.0.1:8096`
and the LAN address work. `localhost` tries IPv6 first; Podman 5.7's pasta forwards it to Jellyfin, whose own IPv6 setting is off,
so the connection is reset and `curl` doesn't fall back. Devices on your network are unaffected. If you need `localhost`, set
`EnableIPv6` to `true` in Jellyfin's network settings (tested on the VM) or use `127.0.0.1`. Pinning the port to `0.0.0.0:` does **not** help.

## 🧪 What a clean-install test found

On 3 December 2026 I followed this guide from a **fresh Ubuntu Server 26.04.1 LTS install on a Hyper-V VM** (8 vCPUs, 7.3 GB RAM,
60 GB disk, same OS, kernel and Podman 5.7.0 as my server), with a second computer driving it over SSH. It found seven problems,
all now fixed in the repo and the docs:

| # | Problem | Effect | Fix |
| :-: | --- | --- | --- |
| 1 | Prometheus and Grafana data folders weren't owned by the users their containers run as | Prometheus crashed at start, Grafana went down with it | `podman unshare chown` step in section 3 |
| 2 | The start command left out `immich-machine-learning` | Immich ran with no search or face recognition, and no error | Added to the start command |
| 3 | The machine-learning healthcheck used nested quotes that Quadlet mangled | Container read "unhealthy" forever. `podman exec` and the dry run both missed it | Uses the image's own `/usr/src/healthcheck.py` |
| 4 | No `RestartSec=` on any unit | A crash loop hit systemd's start limit in seconds and the unit **gave up permanently** | `RestartSec=5` everywhere. Retested: it retried for over a minute and recovered by itself in 5 s once the cause was fixed |
| 5 | Per-machine settings (GPU device, public URL) lived in the tracked Jellyfin unit | `deploy.sh` would overwrite them, and Jellyfin won't start without a GPU device | Drop-in example, and `deploy.sh` never touches `*.d` folders |
| 6 | restic run as a normal user can't read Nextcloud's data | The backup **silently skips it** | Run restic under `podman unshare` (see [Backups](#-backups-do-this-before-you-trust-it); the backup scripts do it for you) |
| 7 | Two doc errors: the LVM tip, and a `dpkg-reconfigure` line that needs a terminal and does nothing | Wrong advice | Corrected |

**Measured on the VM** (empty databases, so treat the times as a floor, not a promise for a large library):

| Event | Result |
| --- | --- |
| First start of everything, images already pulled | All healthy within about 3 minutes |
| Clean reboot, nothing started by hand | SSH back in 41 s, 10 of 11 healthy at 52 s (the 11th was bug 3) |
| **Hard reset in the middle of database writes** | Back to 11 healthy in 166 s. Postgres logged `not properly shut down; automatic recovery in progress`. Of 204 acknowledged commits, **none were lost** and there were no gaps |
| Restarting one service group | Immich about 5 s down, Nextcloud about 2 s, Jellyfin about 3 s (the command waits about 31 s for "healthy"), the ML container none |
| Restarting only `immich-database` | `immich-server` stopped too, because it `Requires=` the database |
| Restarting only `node-exporter` | Prometheus (about 1 s) and Grafana (about 2 s) dropped too, for the same reason |
| Rollback to the previous units | 33 s. Forward again with `deploy.sh`: 32 s |
| Backup, then restore elsewhere | 107 of 107 files matched their checksums, owners preserved, `restic check` clean, database dump restored 205 of 205 rows |

### Second run: a fresh agent, only this README and `AGENTS.md`

I repeated it on a new VM with an agent that had never seen the project. It passed on services, restarts, recovery, hardware paths and
wording, and was **partial** on three things: time to first start (13 minutes on a slow link, and the machine-learning container timed out
at 300 s), secrets handling (the drift check's masking was narrower than documented, and the rollback wording was wrong), and backups (no
passphrase step, no in-place restore). Sixteen findings, all fixed: a 900 s start timeout, a copy-paste block for the env files, the
`sed` steps for Samba and SMART, the restic passphrase, tested in-place restores of a file and of the Immich database, a real rollback
procedure, a wider secret mask, and `:8096` in the Jellyfin address. **Not yet re-run from scratch with those fixes.**

**What a VM cannot tell you:** hardware transcoding (a VM has no Intel GPU), real SMART data (`smartd` refuses to run
on a virtual machine), and how a real consumer SSD behaves when power is cut. The hard-reset result is for a virtual disk.
I also did not log in to Immich or Nextcloud, upload anything, or play a video: "the service answers" is not "the feature works".

## 🔭 What I would do differently

My own review of this setup found:

- **One consumer SSD holds everything.** A second disk (and a backup) comes first.
- **No UPS.** Add one, plus NUT for a clean shutdown.
- **Monitoring ports** (3000, 9090, 9100) listen on every network interface, and the web apps use
  plain HTTP. Fine on a trusted home network; use `tailscale serve` for HTTPS if you reach them
  remotely.
- **SSH still accepts passwords** by default. Use keys.
- **Alerts:** SMART, GPU, temperature and disk data are all collected and shown in one dashboard, but nothing tells you when
  a disk is failing or a service stops.
- **Containers are invisible to monitoring.** There is no per-container CPU or memory, and no check that Jellyfin, Immich and Nextcloud
  answer web requests.
- **Dashboards live in Grafana's database**, not in files that load at start (the JSON and its generator are in the repo).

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
| `systemd-user/` | Weekly auto-update timer for Jellyfin, the 15-second GPU-metrics timer, and the nightly backup and weekly restore-test timers |
| `backup/` | `backup.sh` (nightly), `verify.sh` (weekly restore test) and `restore.sh` (get things back) |
| `monitoring/` | Prometheus scrape config, Loki and Alloy config (logs), the Intel GPU metrics script, and `grafana/` (the Performance and Logs dashboard JSON, their generator, and a retired SSD dashboard kept as a backup) |
| `host/` | Samba, smartd, the SMART exporter, an `fstab` example and Jellyfin drop-ins, all as examples to adapt (placeholders, never your real identifiers) |
| `env/` | Secret templates. Real `*.env` files are git-ignored. |
| `scripts/` | `deploy.sh`, `drift.sh`, `setup-secrets.sh` (creates the password files), `setup-backup.sh` (the USB backup drive) and `install-grafana-provisioning.sh` |
| `docs/RUNBOOK.md` | Rebuild, update and rollback procedures |
| `docs/HARDWARE_ACCELERATION.md` | Intel, AMD, NVIDIA and no-GPU setups for Jellyfin, and what people miss |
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
