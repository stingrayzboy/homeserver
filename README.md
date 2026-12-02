# homeserver

Config for the home server (HP EliteDesk, Ubuntu LTS, rootless Podman via Quadlet). This repo is
the source of truth for the containers; the server is meant to be rebuildable from it.

| Path | What |
| --- | --- |
| `quadlet/` | One `.container` per service, plus the `immich` and `nextcloud` networks |
| `systemd-user/` | Weekly auto-update timer drop-in |
| `monitoring/prometheus.yml` | Prometheus scrape config |
| `host/` | `smb.conf.sanitized` and `fstab`, for reference when rebuilding |
| `env/*.env.example` | Names of the secrets each service needs. Real `*.env` files are never committed. |
| `scripts/deploy.sh` | Push `quadlet/` to the server (dry run unless `--apply`) |
| `scripts/drift.sh` | Does the server still match git? |
| `docs/RUNBOOK.md` | Rebuild from a bare machine, update, roll back |

```bash
scripts/drift.sh            # anyone edit the server by hand?
scripts/deploy.sh           # what would change
scripts/deploy.sh --apply   # do it
```
