# Kodi TV box: checks on the real mini PC

The VM work is in [`KODI_APPLIANCE.md`](KODI_APPLIANCE.md). This file records what the **real hardware** showed, one step at a time, with the evidence. Nothing here is a guess: a row stays "not yet" until it has been run.

Hardware: HP EliteDesk 800 G4 Mini, i5-8500T (Intel UHD 630), 8 GB RAM, Ubuntu Server 26.04.1, kernel 7.0.0-44. Connected: a 1080p monitor on HDMI, a USB keyboard and a USB mouse. **No USB remote yet.**

## Step 0: read-only look (done)
| Check | Result |
|---|---|
| Containers after a reboot | All 13 running; 11 healthy (loki and alloy have no health check, as expected) |
| Jellyfin | `/health` answers 200; image `ghcr.io/jellyfin/jellyfin:12.4`; mounts `/config`, `/cache`, `/media` |
| Memory | 7.2 GB total, 2.3 GB used, **4.9 GB available** before Kodi (Kodi needs about 0.5 GB) |
| Disk | 437 GB, 64% used, 151 GB free |
| Temperatures at idle, 2 minutes after boot | 30, 40, 45 and 60 degrees C (four thermal zones); baseline for the playback checks |
| Display | One output connected, HDMI-A-2, modes include 1920x1080 |
| Graphics | Intel UHD 630, `iHD` VA-API driver; decode entries present for H.264 High, HEVC Main, **HEVC Main10** and VP9 Profile 2 |
| HDMI audio | Sound card `PCH` present with an HDMI/DP device (not played yet) |
| Boot | `graphical.target` is the default, but no display manager and no X or Wayland session is installed |
| Login | The console (tty1) is logged in; Kodi will use tty7, so Ctrl+Alt+F1 returns to that session |
| Input | A USB keyboard and a USB mouse are attached |
| Already installed | No Kodi, no `kodi` user, no repo clone on the server |
| Network | Many services answer on the LAN (home setup, unchanged by this work); Tailscale and Cockpit are present |
| Backup | Jellyfin Quadlet files, image digest and config (487 MB) saved in `~/kodi-backup-<date>` on the server |

**Gate:** nothing blocks Step 1. One thing to watch: the kernel logs an ACPI firmware error at boot (`_SB._OSC`), which is unrelated to this work.

## Step 1: install without autostart, start by hand (mostly done)
**Install: done.** Kodi 21.3, Xorg, the `kodi` user, the service (disabled, inactive) and the scripts were installed; all 13 containers stayed healthy and Jellyfin kept answering.

**First start: failed, and the cause was found.** Starting the service made the screen **dim and flicker**. The service had restarted 8 times: Xorg crashed within about 3 seconds each time.

| What the X log showed | Meaning |
|---|---|
| `systemd-logind returned paused fd for drm node` | X started while the console (tty1) was the active screen, so the graphics card was handed over paused |
| `open /dev/dri/card0: No such file`, then `Falling back to old probe`, then `Screen 0 deleted` | `modesetting` could not use the card |
| `FBDEV(0): FBIOPUTCMAP: Invalid argument` (many times) | X fell back to the generic `fbdev` driver; the failed colour-palette calls are the dim screen |
| `dixRegisterPrivateKey: Assertion ... failed` | the crash, which the service then retried in a loop |

My first theory (the old `xserver-xorg-video-intel` driver) was **wrong**: the log shows `modesetting` was the driver chosen.

**Fix (not yet verified on the real PC, and the test VM was offline):** `run-kodi` switches to VT7 before starting X, through one allowed sudo command (`chvt 7`). It is the same step a VM test needed, which I had wrongly assumed real hardware would not.

**After the fix: Kodi starts and stays up.** 0 restarts, Xorg and Kodi running on screen 7, all 13 containers healthy. Kodi was then connected to Jellyfin by hand with the keyboard and mouse.

| Check | Result |
|---|---|
| Kodi starts on the monitor | Yes, after the launcher fix (service stayed up, 0 restarts) |
| Keyboard and mouse | Navigated the menus, installed the add-on and typed the login |
| Jellyfin for Kodi 2.2.0 from the official repository | Installed; the repository list needed a short wait |
| Connect to `127.0.0.1:8096`, Add-on mode, sync | Done: libraries synced and a film played |
| **Hardware decoding (VA-API)** | **Confirmed.** Player Process Info says `ff-h264-vaapi` (reported from the screen) |
| CPU during H.264 playback | Kodi about 12% of one core, whole machine about 92% idle |
| **Temperature during playback** | Sampled every 20 s for 7.5 minutes while a 1080p H.264 film played (power limits left at 35 W / 92 W, turbo on, no cap): package temperature stayed **66 to 69 degrees C** (peak 69, about 5 above the idle baseline, about 30 below the chip's 100 degree limit). GPU clock stayed at its idle 350 MHz; Kodi used 2 to 33% of one core. One earlier reading of 77 on another zone was a brief spike. A longer run and the fan noise are still to be judged |
| Memory | about 300 MB more in use with Kodi playing; about 4.7 GB still available |
| **HDMI audio** | Works, but **not by default**: Kodi started on a device that gave no sound; the monitor's HDMI output had to be chosen in Settings, System, Audio |
| Audio level | The monitor (a VG27A) reports **2-channel stereo only** (LPCM, 32 to 48 kHz), so 5.1 is wrong for it: with 5.1 the sound was very faint because the centre channel (dialogue) had nowhere to go. With stereo, "maintain original volume on downmix" already on and stereo upmix off, **the level is still low at 0 dB**, so a boost was needed. The Kodi audio path is working (full-level stereo reaches the monitor); the likely limit is the small monitor speakers. **Recheck on a TV**, and avoid large amplification (60 dB can distort or damage speakers) |

Still to do in this step:
- [x] HDMI audio path (level limited by this monitor; recheck on a TV)
- [x] Subtitles display during playback
- [ ] HEVC / HEVC Main10 and 4K: **no HEVC content available yet**. The chip advertises HEVC Main10 decode (`vainfo`), but nothing was played. To be tested on the owner's 4K TV (HDR separately)
- [x] Heat during an 8-minute playback (peak 69 degrees C); fan noise not yet reported
- [x] Ctrl+Alt+T opens the login prompt on the real hardware and Kodi was usable again afterwards

## Step 2: screens coming and going (service-level test done)
Clean repeat: service stopped, HDMI unplugged at the box, service started, then the cable plugged back in.

| Time | Event (from the journal) |
|---|---|
| 15:09:29 | Service started with no screen: `no screen connected; waiting for one`. No X server, no Kodi, 0 restarts, no failure |
| 15:11:15 | `screen connected` (cable plugged in) |
| 15:11:16 | X server and Kodi running, **1 second later** (the launcher checks every 3 seconds) |

The "no signal" the owner saw before the picture appeared was the **monitor waking from standby**: it had to be woken with its own power button. The box was sending the picture. Expect the same with any monitor or TV that sleeps on no signal.

The first, sloppier attempt (cable pulled at the monitor end, plugged back in as the service started) also recovered by itself, with a burst of hotplug events from the graphics driver while the link negotiated.

- [x] No screen at start of the **service**: waits quietly, then starts Kodi within seconds of a screen appearing
- [ ] Boot (not just a service start) with no monitor attached, then plug in
- [ ] Does Kodi keep the HDMI audio device after a replug? (not yet checked)

## Step 3: autostart and a reboot (first reboot done)
Autostart was enabled (`scripts/setup-kodi.sh`), then the box was rebooted with the monitor plugged in and powered.

| Check | Result |
|---|---|
| Kodi appears without anyone touching anything | **Yes** (reported by the owner) |
| Service | enabled, active, **0 restarts**, on screen 7 |
| Boot timeline (seconds after power-on of the OS) | kodi-appliance service at 11.5; Jellyfin answering at 17.1 (the launcher waited about 5 s for it); X started at 17.2; Kodi's video decoder initialised with the Intel VA-API driver at 21.3. Whole machine boot: 29 s including 16 s of firmware and loader |
| The 13 containers | All up; Jellyfin `/health` 200 |
| Memory one minute after boot | 2.8 GB used, 4.4 GB available |
| Temperature one minute after boot | package 74 degrees C during the start-up burst (everything launching at once); idle level is about 65 |
| X message `xf86EnableIO: failed to enable I/O ports access` | Harmless: X runs without root, as intended |

- [x] **Reboot with the HDMI cable unplugged** (headless, the normal state at home): **pass**

  | Time | Event |
  |---|---|
  | boot, 15:18:06 | `no screen connected; waiting for one`; no X server, no Kodi, 0 restarts, the console stayed on tty1 |
  | during the wait | All 13 containers healthy; Jellyfin, Immich, Nextcloud, Grafana and Prometheus all answered |
  | 15:21:02 | `screen connected` (cable plugged in); X started the same second |
  | 15:21:06 | Kodi running (4 s later); the owner saw the picture after about 10 s in total |

  **Observation, not caused by Kodi:** while Kodi was *not* running, the package temperature peaked at **90 degrees C about 45 s after boot** (all 13 containers starting at once, turbo on, load 3.3), then settled to 69 degrees C by 2 minutes. It is the server's own start-up burst. Close to the 90 degree watch level, so worth remembering if the fan sounds loud at boot.
- [x] **Reboot with the Ethernet unplugged**, monitor connected (the travel case): **works, but slow**

  | Result | Detail |
  |---|---|
  | Kodi appeared | After **about 2 minutes** (127.8 s after boot), not 20 s |
  | Cause | `systemd-networkd-wait-online` took **2 min 0.3 s** and timed out. Kodi's service started the moment it ended |
  | Also delayed | **Jellyfin and the other containers**, which only started at 128 s: the user sessions that run them wait for the same step. This already affected the server whenever it booted without a cable |
  | Offline playback | Movies listed and a film played with no network at all |
  | Why it waits | The box has a Wi-Fi interface that stays "configuring" with no signal, so nothing counts as online without the cable. Only Samba, `smartctl-exporter` and a few others actually want the network |

  **First fix, applied and tested with the cable out:** a drop-in that replaced the wait command with `--timeout=15`. It worked for the no-cable case (Kodi's service at **22.9 s**, Jellyfin's user manager at 23.2 s, whole boot 40 s), but **reading the unit afterwards showed a flaw**: netplan's own drop-in (`10-netplan.conf`) had set the command to wait only for the real Ethernet port (`--any -i eno1`), and replacing the command threw that away. With the cable in, the wait would have run the full 15 s for the Wi-Fi interface that never comes up, where earlier boots finished it in 7.4 to 7.9 s.

  **Corrected fix:** `TimeoutStartSec=15` only, leaving the command alone (`host/kodi/networkd-wait-online.conf`).
- [x] With the corrected drop-in: a **normal boot with the cable in** is unchanged: the wait finished in **0.75 s** (at 7.9 s after power-on), whole boot 29.5 s (29.2 s before), Kodi's service at 11.8 s, Jellyfin up at 17.3 s, 13 containers healthy. The effective command still has netplan's `--any --dns -o routable -i eno1`, and `TimeoutStartUSec=15s`
- [x] With the corrected drop-in (timeout only), **boot with the cable out: 38 s to Kodi's service, instead of 128 s.** Better, but it should have been about 23 s. The log shows the limit fired at 22.9 s (`start operation timed out. Terminating`) and then **the wait program ignored the stop request**, so systemd waited its full 15 s stop timeout and killed it at 38.0 s. Kodi and Jellyfin's user manager started right after
- [x] With `KillSignal=SIGKILL` added: **no-cable boot, final result**

  | | Kodi's service starts | The wait takes |
  |---|---|---|
  | No cap | 127.8 s | 2 min 0.3 s |
  | `TimeoutStartSec=15` only | 38.0 s | 30.4 s (the program ignored the stop request) |
  | **`TimeoutStartSec=15` + `KillSignal=SIGKILL`** | **22.3 s** | **15.008 s** |

  Jellyfin answered at 27.8 s, X started at about 28 s and Kodi at about 30 s; all 13 containers healthy, 0 Kodi restarts. "Failed to start Wait for Network to be Online" in the log is the expected, harmless result of the cap. Whole boot 39.7 s including 16 s of firmware and loader.
- [ ] `scripts/check.sh` after a reboot (the repo's check script is not installed on this server)

## Step 4: USB remote (waiting for the remote)
- [ ] `evtest` key codes, keymap adjustments, air-mouse behaviour, reconnect after reboot
