# Build your own home server

A media server, photo backup, file sync and network shares on a used mini PC, run with rootless
Podman. This is how I built mine, written so you can build yours.

> **Status: it runs, but it is not finished.** The services below are up and healthy on my server.
> There is **no backup yet**, so nothing here is safe to rely on for photos you can't lose until you
> add one (see [Backups](#backups-do-this-before-you-trust-it)). I have not rebuilt the server from
> this repo onto a clean machine, so treat the steps as a guide I have checked against my own
> running setup, not a tested installer.

## What you get

| Service | What it does | Port |
| --- | --- | --- |
| [Jellyfin](https://jellyfin.org) | Movies, TV and music streaming | 8096 |
| [Immich](https://immich.app) | Photo and video backup from your phone | 2283 |
| [Nextcloud](https://nextcloud.com) | File sync and sharing | 8081 |
| Samba | Network shares you can mount on a Mac or Windows PC | 445 |
| Prometheus, Grafana, node-exporter | Graphs of CPU, memory, disk and temperature | 9090, 3000, 9100 |
| smartd and smartctl-exporter | Disk health tests and SMART metrics for Prometheus | 9633 (local) |
| [Tailscale](https://tailscale.com) | Reach the server from anywhere without opening router ports | n/a |

```
 phone / laptop ──(home Wi-Fi, or Tailscale away from home)──▶  server
                                                                 │
        ┌────────────────────────────────────────────────────────┤
        ▼             ▼              ▼             ▼              ▼
    Jellyfin       Immich        Nextcloud       Samba      Prometheus ─▶ Grafana
    (media)     (+ Postgres,     (+ Postgres,   (shares)    (node + SMART metrics)
                 Valkey, ML)      Valkey)
        └──── all on one SSD under /home/<user>/homeserver ────┘
```

## What you need

**Hardware**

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

## Step by step

Replace `<user>` with your username and `<server-ip>` with the server's address on your network.

### 1. Install Ubuntu Server

1. Download the Ubuntu Server LTS ISO and write it to the USB stick with a tool such as balenaEtcher.
2. Plug the stick into the mini PC and power it on. Open the one-time boot menu (on HP machines
   this is usually **F9**; the BIOS setup is usually **F10**) and boot from the stick.
3. In the installer: choose the minimal Ubuntu Server install, tick **Install OpenSSH server**, and
   set the hostname (mine is `homeserver`) and your user.
4. Storage: the default (LVM) works. **Tip:** the default gives the whole disk to the root volume, which leaves no room for LVM
   snapshots later. If you want snapshots, make the root volume smaller than the disk.
5. Reboot, remove the stick, and log in from your other computer: `ssh <user>@<server-ip>`.

In your router, give the server a **DHCP reservation** so its address never changes.

### 2. Basic setup

```bash
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y unattended-upgrades podman samba smartmontools rsync ffmpeg \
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

### 3. Get this repo and make the folders

```bash
git clone https://github.com/<your-account>/homeserver.git ~/homeserver-config
mkdir -p ~/homeserver/{data/photos,data/nextcloud,media/{movies,tv,music,homevideos},shared} \
         ~/homeserver/appdata/{immich/postgres,immich/model-cache,nextcloud/postgres,nextcloud/html,grafana} \
         ~/homeserver/jellyfin/{config,cache} \
         ~/homelab/monitoring/{grafana,prometheus/data}
```

### 4. Create your secrets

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

### 5. Start the services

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

### 6. Network shares

Copy `host/smb.conf.example` over `/etc/samba/smb.conf` (replace `YOUR_USER`), then:

```bash
sudo smbpasswd -a <user>        # a Samba password, separate from your login password
sudo systemctl restart smbd
```

On a Mac, Finder, Go, Connect to Server, `smb://<server-ip>`. On Windows, `\\<server-ip>`.

### 7. Disk health

```bash
sudo cp ~/homeserver-config/host/smartd.conf.example /etc/smartd.conf   # set your disk name
sudo systemctl enable --now smartmontools
sudo cp ~/homeserver-config/host/system/smartctl-exporter.container /etc/containers/systemd/
sudo systemctl daemon-reload && sudo systemctl start smartctl-exporter
```

The sample config runs a short disk test daily at 02:00 and a long one on Saturdays at 03:00.
Prometheus already scrapes the exporter. Note that `smartd` only mails `root`, which goes nowhere
unless you set up mail, so **nothing alerts you yet**.

## Keeping it running

- **Health:** every unit has a healthcheck, so `podman ps` shows `(healthy)` or `(unhealthy)`.
- **Security updates** install themselves (`unattended-upgrades`).
- **Image updates are deliberate.** Immich and Nextcloud are pinned to exact versions because they
  change their databases when they upgrade: read the release notes, back up, then change the tag.
  Only Jellyfin updates itself, weekly on Sundays, and rolls back if the new image is not healthy.
- **Drift:** `scripts/drift.sh` tells you if the server was edited by hand and no longer matches
  this repo. `scripts/deploy.sh` pushes changes from your computer (a dry run unless you pass
  `--apply`). Both need `export HOMESERVER=<user>@<server-ip>` first.
- **Rebuilding, updating and rolling back:** see [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

## Backups: do this before you trust it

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

## What I would do differently

My own review of this setup found:

- **One consumer SSD holds everything.** A second disk (and a backup) comes first.
- **No UPS.** Add one, plus NUT for a clean shutdown.
- **Monitoring ports** (3000, 9090, 9100) listen on every network interface, and the web apps use
  plain HTTP. Fine on a trusted home network; use `tailscale serve` for HTTPS if you reach them
  remotely.
- **SSH still accepts passwords** by default. Use keys.
- **Alerts:** SMART data is collected but nothing tells you when a disk is failing.

## Repo layout

| Path | What |
| --- | --- |
| `quadlet/` | One `.container` per service, plus the `immich` and `nextcloud` networks |
| `systemd-user/` | Weekly auto-update timer for Jellyfin |
| `monitoring/prometheus.yml` | Prometheus scrape config |
| `host/` | Samba, smartd and the SMART exporter, as examples to adapt |
| `env/` | Secret templates. Real `*.env` files are git-ignored. |
| `scripts/` | `deploy.sh` and `drift.sh` |
| `docs/RUNBOOK.md` | Rebuild, update and rollback procedures |

## Troubleshooting

- **A container is `unhealthy` or keeps restarting:** `journalctl --user -u <name> -n 100`, then
  `podman logs <name>`.
- **Nothing starts after a reboot:** `loginctl show-user <user> | grep Linger` must say `yes`.
- **Immich or Nextcloud can't reach their database:** the passwords in the two env files must match.
- **A share asks for a password and refuses it:** you need `smbpasswd -a <user>`, and it is separate
  from your login password.

## Disclaimer

This is a hobby project written down as I learned it. It comes with no warranty. Back up before you
trust it with anything you care about.
