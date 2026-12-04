# Runbook

Data lives under `~/homeserver` (data, appdata, media, jellyfin) and `~/homelab/monitoring`.
Config lives in this repo. **The repo does not contain your data**: photos, Nextcloud files and
the databases are backed up by `scripts/setup-backup.sh` to a USB drive (step 10, optional); that is one copy in the same room, so see "Known gaps".

## Where things are

| What | Path on the server | Irreplaceable? |
| --- | --- | --- |
| Photos (Immich library, plus nightly DB dumps in `backups/`) | `~/homeserver/data/photos` | **yes** |
| Nextcloud files | `~/homeserver/data/nextcloud` | **yes** |
| Immich and Nextcloud databases | `~/homeserver/appdata/{immich,nextcloud}/postgres` | **yes** |
| Nextcloud app (`html`) | `~/homeserver/appdata/nextcloud/html` | config only |
| Media (movies, TV, music, home videos) | `~/homeserver/media` | replaceable, except home videos |
| Jellyfin config and cache | `~/homeserver/jellyfin` | rebuildable, slow |
| Grafana (dashboards live in `grafana.db`) | `~/homelab/monitoring/grafana` | nice to keep |
| Prometheus data (30 day retention) | `~/homelab/monitoring/prometheus/data` | no |
| Secrets | `~/homeserver/appdata/**/*.env` | **yes, keep a copy in a password manager** |
| Backup drive (restic repository, `/mnt/backup/restic`; the whole server, about 200 GB) and its password (`~/homeserver/appdata/backup/restic-password`) | the USB drive | **the password: keep a copy in a password manager. Without it the backup cannot be read** |

## Rebuild from a bare Ubuntu LTS install

1. **User and base packages.** Create user `<user>`, then
   `sudo apt install podman samba smbclient smartmontools rsync ffmpeg vainfo`. Check the disk: `sudo vgs` should show `VFree` near 0; if the
   installer left half the disk unallocated, run `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv`. For a GPU, add the driver for your hardware
   (Intel: `intel-media-va-driver`; AMD: `mesa-va-drivers`; NVIDIA: see `docs/HARDWARE_ACCELERATION.md`).
2. **Linger**, so user services run at boot: `sudo loginctl enable-linger <user>`.
3. **Tailscale.** Install it and run `sudo tailscale up`.
4. **Data.** With a backup: skip steps 5 to 9 and use `backup/restore-server.sh` (README, Backups: "Rebuild the whole server"). It does packages, data, settings, databases and services in one go and was drilled on a VM. Plug in the backup drive, save the backup password from your password manager as `~/homeserver/appdata/backup/restic-password` (mode 600), and run `restore-server.sh --mode disaster` (plan) then `--apply`. Without a backup: start empty and continue with step 5.
5. **Secrets.** Run `scripts/setup-secrets.sh` on the server (or let `scripts/deploy.sh --apply` offer it): it asks for each password or generates one and shows it once, writes the files below with mode 600, and never overwrites an existing one. Restoring from a backup? Restore the old env files instead: the databases keep the passwords they were created with. The files are:
   - `env/immich-server.env.example` -> `~/homeserver/appdata/immich/server.env`
   - `env/immich-postgres.env.example` -> `~/homeserver/appdata/immich/postgres.env`
   - `env/nextcloud-server.env.example` -> `~/homeserver/appdata/nextcloud/server.env`
   - `env/nextcloud-postgres.env.example` -> `~/homeserver/appdata/nextcloud/postgres.env`
   - `env/grafana.env.example` -> `~/homeserver/appdata/grafana/grafana.env`

   The database passwords must match the ones the restored databases were created with.
6. **Prometheus config:** copy `monitoring/prometheus.yml` to `~/homelab/monitoring/prometheus/`. Make sure `~/homelab/monitoring/textfile` exists, or node-exporter (and so Prometheus and Grafana) will not start. Logs: copy `monitoring/loki-config.yml` and `monitoring/alloy.alloy` to `~/homelab/monitoring/`, create `~/homelab/monitoring/{loki,alloy-data}`, and `podman unshare chown -R 10001:10001 ~/homelab/monitoring/loki`. Grafana's data sources and the two dashboards are provisioned from files: run `scripts/install-grafana-provisioning.sh` before starting Grafana.
7. **Deploy:** `scripts/deploy.sh --apply` (it refuses if an env file is missing).
8. **Samba:** copy `host/smb.conf.example` to `/etc/samba/smb.conf` and review it (passwords and
   some lines were stripped), then `sudo smbpasswd -a <user>` and `sudo systemctl restart smbd`.
9. **SMART:** `sudo apt install smartmontools`, copy `host/smartd.conf.example` to `/etc/smartd.conf` (set your disk by its permanent name from `ls /dev/disk/by-id/`, never `sda`), `sudo systemctl enable --now smartmontools`, and put `host/system/smartctl-exporter.container` in `/etc/containers/systemd/`, then `sudo systemctl daemon-reload && sudo systemctl start smartctl-exporter`. Its image is pinned by tag and digest in the repo (v0.15.0). Replace `YOUR_DISK` in both `/etc/smartd.conf` and the exporter unit with `sed` (three places).
10. **Backup (optional, recommended):** skip it and nothing else changes. With a USB drive attached, run `scripts/setup-backup.sh` **yourself, at the keyboard** (it asks for sudo and erases the drive only after you type a confirmation). Then `systemctl --user start --no-block homeserver-backup.service` for the first run, and `scripts/drift.sh` should show section 7 green.
11. **CPU cap (optional; recommended on a small mini PC, declined on mine):** `sudo install -m 644 host/system/homeserver-cpu-cap.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable --now homeserver-cpu-cap`. It turns turbo off and lowers the power limits so the CPU cannot spike past what a small case can cool. Mine shut itself off twice under a backup until this was in place (see the wiki, Backups).
12. **Web console (optional):** Cockpit on port 9091 (not 9090: that is Prometheus). Follow "A web console for the server" in the README, and install the port drop-in before the package.
13. **Browser desktop (optional):** `echo webtop >> optional/enabled`, then `scripts/deploy.sh --apply` and the two `ufw` rules for port 3010 (README, "A desktop in your browser").
14. **Check:** `podman ps` shows every container `healthy`, Jellyfin loads on :8096, Immich on :2283,
   Nextcloud on :8081, Grafana on :3000.

## Updating an image

1. Change the tag in `quadlet/<service>.container`. Immich and Nextcloud: read their release
   notes first, and take a backup. Jump one Nextcloud major at a time.
2. `git commit`, then `scripts/deploy.sh` to preview and `--apply` to ship.
3. Watch `podman ps` until the unit is healthy. Jellyfin updates itself weekly (Sunday ~04:00).

## Rolling back

- A bad deploy, fastest: `deploy.sh --apply` saved the old units in `~/.config/containers/systemd.bak-<time>` on the server (the newest 5 are kept).
  `rsync -a --delete --exclude='*.d' ~/.config/containers/systemd.bak-<time>/ ~/.config/containers/systemd/`, then
  `systemctl --user daemon-reload`, then restart the units that changed (a copy plus `daemon-reload` alone does not restart anything;
  tested: about 33 seconds). Run `scripts/drift.sh` afterwards: it will show the server differs from git until you also revert there (and may list pending restarts for units whose files you just restored).
- A bad tag: `git revert <commit>`, then `scripts/deploy.sh --apply`. Databases that already
  migrated forward (Immich, Nextcloud) cannot go back: restore their backup.
- A bad Jellyfin auto-update: Podman rolls the unit back if it is not healthy after restart. To
  check: `journalctl --user -u podman-auto-update.service -n 50`.

## Rebuild test (do this once, then yearly)

Rebuild onto a spare disk or VM using only this repo and a backup, and note the time:
- [ ] All containers healthy
- [ ] A known photo opens in Immich, a known file opens in Nextcloud
- [ ] An SMB share mounts from the Mac
- [ ] Time to done: ______

## Known gaps

- **The backup is one copy, in the same room.** Nightly to a USB drive, tested by a weekly restore test, but a fire, theft or power surge takes both. An offsite copy (Backblaze B2, or a machine on Tailscale) is not built. The drive is a single 5400 rpm disk: watch it with SMART like the SSD.
- SMART is monitored (`smartd` plus `smartctl-exporter` into Prometheus), but nothing alerts you: `smartd` mails `root`, which goes nowhere without a mail setup, and I have not checked for Grafana alert rules.
- The server's SSH, SMB and system packages are set up by hand. This runbook is how to redo them.
