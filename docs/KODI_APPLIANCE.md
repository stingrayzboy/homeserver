# Kodi TV box (work in progress)

> **Status: works on the real mini PC** (HP EliteDesk 800 G4 Mini, a 1080p monitor, keyboard and mouse); first built and tested on a VM. The real-hardware evidence is in [`KODI_HARDWARE_CHECKS.md`](KODI_HARDWARE_CHECKS.md). **Not tested yet:** 4K, HEVC and HDR, the sound level on a TV, and a real USB remote. Where this page says "on the VM", that is what the VM showed; the hardware file has what the real PC did.

**The idea:** plug the mini PC into a TV or monitor and it comes up in **Kodi**, full screen, as a launcher for your Jellyfin library. It is meant to be used with only HDMI plugged in (no Ethernet or Wi-Fi), so it has no network dependency: Kodi talks to the Jellyfin container on `127.0.0.1`, and the library is synced into Kodi's own database. Jellyfin is not touched.

## Use it
```bash
scripts/setup-kodi.sh                 # installs everything; Kodi starts now and at every boot
scripts/setup-kodi.sh --no-autostart  # install only; start by hand with: sudo systemctl start kodi-appliance
scripts/setup-kodi.sh --undo          # remove the service (Jellyfin and the kodi user's settings stay)
```
On a test VM with no screen add `--vm`. Then do the one-time Jellyfin connection inside Kodi (screenshots below). It needs internet once, to download the Jellyfin add-on.

## No monitor attached (at home) and plugging one in later
The service is built for a box that is sometimes headless. Its launcher (`host/kodi/run-kodi`) first waits, quietly, until a screen is connected (a cheap check every 3 seconds), then waits for Jellyfin, then starts X and Kodi. With no monitor it just sits there: no X server, no Kodi, no failure, no restart loop. Plug a TV in at any time and Kodi appears within a few seconds. Unplugging while Kodi runs leaves it running.

Tested on the VM by pointing the check at a stand-in folder whose connector I switched: no screen at start (0 restarts, nothing started), screen plugged in later (Kodi up 2 s after), screen unplugged while running (Kodi stays up), and a normal cold reboot. **Not yet tested with a real monitor being plugged and unplugged.**

## Devices
| Device | What it does | Tested |
|---|---|---|
| **USB remote** (2.4 GHz receiver that looks like a keyboard) | Arrows, OK, Back, Home, Play/Pause, Stop, Previous/Next, Rewind/Fast-forward (skip), Volume. Works with Kodi's default keymap plus two overrides (`host/kodi/appliance-remote.xml`). | A virtual USB remote only. **Your real remote's key codes still need checking** (`evtest`). |
| **USB keyboard** | Works in every Kodi screen, and is how you type the server address and password once. `Ctrl+Alt+T` opens the debug terminal. | Virtual keyboard: typing in Kodi and on the text console. |
| **USB mouse** (or the remote's air-mouse mode) | A pointer appears when the mouse moves and clicks work. The D-pad keeps working afterwards, so the mouse is never required. | Virtual mouse: pointer and D-pad checked. A real air-mouse not yet. |

Receivers, keyboards and mice are plug-and-play (standard USB HID). Nothing needs pairing.

## Debug mode (no other device needed)
Plug in a USB keyboard and press **`Ctrl+Alt+T`** while Kodi is on screen. The screen switches to the normal text console with a **login prompt**: log in with your own user and password and you have a terminal (`podman ps`, `journalctl`, `systemctl restart kodi-appliance`, ...). Press **`Ctrl+Alt+F7`** to go back to Kodi. SSH is also still there if you have another device; `Ctrl+Alt+F1` to `F6` give more text consoles.

Tested on the VM: `Ctrl+Alt+T` showed `homeserver login:`, logged in from the keyboard, ran `whoami`, `hostname` and `podman ps` (all 13 containers up), then `Ctrl+Alt+F7` returned to Kodi. How it works: a Kodi keymap runs a 3-line script that may run one sudo command, `chvt 2`, and nothing else (`/etc/sudoers.d/kodi-debug`).

## What was verified on the VM
- Kodi 21.3 and Xorg run as an unprivileged `kodi` user from a systemd service (no root X server). Kodi restarts itself if it crashes (seen once).
- The virtual remote's keys reach Kodi; only Rewind/Fast-forward needed a keymap (default is "play at 2x", the plan wants "skip").
- Jellyfin for Kodi 2.2.0 installs from the official repository, connects to `127.0.0.1:8096` in Add-on mode, Movies and TV sync with artwork, in the `kodi` user's own profile.
- Jellyfin reports `DirectStream` with no transcode. Pause/resume, skip and SRT subtitles work. H.264 and HEVC Main10 decode in software on the VM.
- **Reboot:** after `sudo reboot` on the VM, Kodi started by itself within about a minute, showed the synced library, and all 13 containers were up. Nothing was touched.
- Kodi's WS-Discovery and Zeroconf are switched off (`host/kodi/guisettings-appliance.xml`).

## Findings worth knowing
- Kodi's first run asks to enable "Kodi Jellyfin Addons" (answer **Yes**: Left, then OK) and "Spectrum" (answer **No**: OK). The prompt starts on **No**; Left moves to Yes; Left/Right wrap around. Kodi doesn't ask again after a No.
- After enabling the repository, wait about a minute before it shows under "Install from repository".
- The repository offers **Jellyfin** (the official add-on) and **JellyCon**. Pick **Jellyfin**.
- Use **Manually add server** with `127.0.0.1:8096`. Auto-discovery lists any other Jellyfin server it hears on the network.
- Right after connecting, Jellyfin for Kodi shows two "OK" notices (about the optional Kodi Sync Queue plugin). Press OK.
- The Jellyfin library must already be scanned before Kodi's first sync, otherwise TV shows are missed until the next sync. Restarting Kodi re-syncs.
- Jellyfin 12 needs the `Authorization` header (not `X-Emby-Authorization`) for scripted logins.
- **No network:** Jellyfin's Quadlet has `After=network-online.target`, which in the rootless user manager is satisfied at once, so it should not wait. The system-wide `systemd-networkd-wait-online` can still add up to about 2 minutes to boot with the cable out; if you see that, `sudo systemctl disable systemd-networkd-wait-online` removes it. **Not tested** (the VM had to stay online).
- The clock is not set without a network. Kodi doesn't mind; file dates and "recently added" may look off until it is online once.
- **Seeing it in a VM:** my first VM runs used a virtual monitor, so nothing showed in the VM window (a black screen after Ctrl+Alt+F7, and nothing at boot). `--vm` now uses the VM's own display adapter (Hyper-V `hyperv_drm`, 1024x768), so Kodi appears in the VM window like on real hardware; the virtual monitor is only a fallback for a machine with no display device. The launcher also switches to VT7 before starting X (see the next item).
- **X must start from the active screen (found on the real PC).** If someone is logged in on the console (tty1) when X starts, the system hands X the graphics card "paused"; X then falls back to the generic `fbdev` driver, which gives a **dim, flickering screen**, and crashes, and the service restarts it in a loop. `run-kodi` therefore switches to VT7 first, through one allowed sudo command (`chvt 7`). On the VM this had needed a workaround; on the real box it was the whole problem. (My first guess, the old Intel display driver, was wrong: the log showed `modesetting` was chosen.)
- I did not add a firewall step: with no Ethernet or Wi-Fi there is nothing to defend. If you do connect it to a network, everything on the host (SSH, Samba, Jellyfin, Immich, ...) answers on that network, as at home.

## Not tested yet (needs the real mini PC)
- VA-API hardware decoding (`vainfo`, Kodi Process Info should say VAAPI), `intel_gpu_top`.
- HDMI audio and the DisplayPort-to-HDMI adapter, 4K, HDR.
- The real remote's key codes, and its air-mouse mode.
- A boot with no network at all, and a reboot on the real hardware.
- `kodi-gbm` (X-less session) as an alternative to Xorg.

## Screenshots (test VM, virtual display, driven only by the virtual remote)
The screens come from the proof-of-concept sessions; the first-run prompt is from the real `kodi-appliance` service. The VM has no GPU, so decoding is software.

| | |
|---|---|
| 1. First run: enable the Jellyfin repository (**Yes**), decline Spectrum (**No**) | ![](images/kodi/01-first-run-prompt.png) |
| 2. Add-on browser | ![](images/kodi/02-addon-browser.png) |
| 3. Install from repository: "Kodi Jellyfin Addons" | ![](images/kodi/03-install-from-repository.png) |
| 4. Jellyfin 2.2.0 add-on page, Install | ![](images/kodi/04-jellyfin-addon-page.png) |
| 5. Server list (use *Manually add server*) | ![](images/kodi/05-select-server.png) |
| 6. Host `127.0.0.1:8096` | ![](images/kodi/06-manual-host.png) |
| 7. Sign-in method | ![](images/kodi/07-sign-in-method.png) |
| 8. Playback mode: Add-on (default) | ![](images/kodi/08-playback-mode.png) |
| 9. Libraries to sync | ![](images/kodi/09-select-libraries.png) |
| 10. Library with artwork on the home screen | ![](images/kodi/10-library-on-home.png) |
| 11. Movies, Titles | ![](images/kodi/11-titles-list.png) |
| 12. Playing Sintel from Jellyfin | ![](images/kodi/12-playing-sintel.png) |
| 13. Player Process Info: `ff-h264 (SW)`; on the real box this must say VAAPI | ![](images/kodi/13-process-info-h264.png) |
| 14. Default Fast-forward is "2x speed", hence the keymap | ![](images/kodi/14-fast-forward-default.png) |
| 15. SRT subtitle rendering | ![](images/kodi/15-srt-subtitle.png) |
| 16. The `kodi` user's own profile after setup, library synced | ![](images/kodi/16-library-kodi-user.png) |
| 17. Mouse pointer appears, D-pad keeps working (left to right: hover, click, D-pad after) | ![](images/kodi/17-mouse-pointer-and-dpad.png) |
