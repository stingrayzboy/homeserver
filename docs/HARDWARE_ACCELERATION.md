# Hardware acceleration (the part that is easy to miss)

Jellyfin can hand video transcoding to a GPU instead of the CPU. Done right, one stream takes a few percent of a CPU core instead
of most of it. Done wrong, it **silently falls back to the CPU**, and nothing tells you. It is the part of this build most likely to
look finished while not working.

> **What is verified, and what is not.** Verified on my server (Intel integrated graphics in an HP EliteDesk 800 G4 Mini): the
> device is inside the Jellyfin container, `vainfo` lists the Intel driver, and a real hardware H.264 encode ran at about 21x real
> time. **Not verified:** a transcode started from a real Jellyfin client, and every AMD and NVIDIA path below, which comes from
> the upstream projects' documentation. I have no AMD or NVIDIA GPU on a Linux machine to test with.

## 1. Find out what you have

```bash
lspci -nn | grep -i -E 'vga|3d|display'      # every GPU the machine can see
ls -l /dev/dri                               # Intel and AMD: want card* and renderD128 (or renderD129...)
id                                           # your user should be in the "render" group (and "video")
vainfo                                       # (apt install vainfo) lists codecs the GPU can encode and decode
nvidia-smi                                   # NVIDIA only: must list the card, or the driver is missing
```

If `lspci` shows a GPU but `/dev/dri` has no `renderD*`, the driver isn't loaded. If `lspci` shows no GPU, you are in a virtual
machine, or the integrated GPU is disabled in the BIOS (see the checklist below).

## Watching the GPU in Grafana

| GPU | How | Status |
| --- | --- | --- |
| **Intel** | `monitoring/gpu-metrics.sh` plus a 15-second timer: reads `rc6_residency_ms` (time the GPU slept) and the clock from `/sys/class/drm`, no root. Busy % = `100 * (1 - rate(homeserver_gpu_rc6_seconds_total[1m]))`, clamped to 0 to 100 because `rate()` can overshoot slightly | **Verified**: about 0% idle, 99.7% during a 1080p hardware encode, clock 350 to 1100 MHz |
| Intel, per engine (render, video, blitter) | `intel_gpu_top` needs `CAP_PERFMON`: `sudo setcap cap_perfmon=ep $(which intel_gpu_top)`, then feed its JSON to the same textfile folder | Not built |
| **AMD** | node-exporter's amdgpu hwmon and `drm` collectors | Untested |
| **NVIDIA** | NVIDIA's `dcgm-exporter` container as a new Prometheus target | Untested |

The sleep counter shows **that** the GPU is working, not **which** engine: a transcode and a screen redraw look alike. With a stream
playing and busy near 0%, Jellyfin is using the CPU: hardware transcoding is not switched on.

**What a machine with no GPU looks like (all of this is expected, not a fault):** `lspci` prints nothing for a VGA or 3D device, `ls /dev/dri`
shows only `by-path` and `card1` (no `renderD128`), `vainfo` prints X11 or libva errors, and `podman exec jellyfin ls /dev/dri` fails.
Copy no GPU file and stop here.

## 2. Pick your path

| You have | Use | Host packages | Container access | Status here |
| --- | --- | --- | --- | --- |
| **Intel CPU with integrated graphics** (most "Core" chips; mini PCs like the EliteDesk) | VAAPI (or Intel QSV) | `intel-media-va-driver` for 5th gen (Broadwell) and newer; `i965-va-driver` only for older chips | `20-gpu-intel-or-amd.conf.example` | **Verified** |
| **AMD GPU or APU** (Radeon, Ryzen with graphics) | VAAPI | `mesa-va-drivers` | `20-gpu-intel-or-amd.conf.example` (same file) | Untested. Encode support varies by generation: check `vainfo` for `VAEntrypointEncSlice` |
| **NVIDIA GPU** | NVENC / NVDEC | NVIDIA driver + NVIDIA Container Toolkit + a CDI spec | `20-gpu-nvidia.conf.example` | Untested. Consumer cards cap simultaneous NVENC streams: check NVIDIA's table |
| **Intel Arc** | VAAPI through the iHD driver | `intel-media-va-driver`, and a recent kernel | `20-gpu-intel-or-amd.conf.example` | Untested |
| **Raspberry Pi, Rockchip and other ARM boards** | V4L2 / RKMPP, different containers | n/a | Not covered here | Not covered |
| **No GPU** (including any virtual machine) | CPU ("software") transcoding | `ffmpeg` is already in the Jellyfin image | **Copy no GPU file** | Verified: Jellyfin runs and answers |

**Machines used in this project:**

| Machine | Graphics | Result |
| --- | --- | --- |
| HP EliteDesk 800 G4 Mini, Intel Core i5-8500T (the real server) | Intel integrated graphics (Intel lists UHD 630 for this chip) | VAAPI works inside the container |
| Hyper-V virtual machine (the test bed) | None. A synthetic display only (`/dev/dri/card1`, no `renderD128`) | Software path. Jellyfin runs, no GPU lines |
| The Windows PC hosting that VM (AMD Ryzen 7 5800X, NVIDIA RTX 3060 Ti) | Has a GPU, **but Hyper-V on client Windows cannot pass a GPU to a Linux VM** | Unusable for this: a good example of "has a GPU" not meaning "the VM can use it" |

If you plan to pick hardware for this server, the cheapest reliable choice is a machine with an **Intel CPU that has integrated graphics**:
no extra card, little power, and the path that is verified here. (The Ryzen 5800X above is an example of a good CPU with *no* integrated graphics.)

## 3. The steps, in order

1. **Host driver.** Install the package for your path from the table above, then re-run `vainfo` (or `nvidia-smi`). Do this before touching containers.
2. **Give the container the device.** Copy the matching `20-gpu-*.conf.example` from `host/quadlet-overrides.example/jellyfin.container.d/`
   next to your `10-local.conf` in `~/.config/containers/systemd/jellyfin.container.d/`, renamed to `20-gpu.conf`. Pick **one**.
   Then `systemctl --user daemon-reload && systemctl --user restart jellyfin`.
3. **Check from inside the container, before trusting the UI.**
   - Intel / AMD: `podman exec jellyfin ls -l /dev/dri` shows `renderD128`, and
     `podman exec jellyfin /usr/lib/jellyfin-ffmpeg/vainfo --display drm --device /dev/dri/renderD128` lists your GPU's driver.
   - The real test, a hardware encode of a generated test clip. If this prints `frame=` lines and no error, the GPU works:
     ```bash
     podman exec jellyfin /usr/lib/jellyfin-ffmpeg/ffmpeg -hide_banner -init_hw_device vaapi=va:/dev/dri/renderD128 \
       -f lavfi -i testsrc=duration=1:size=320x240 -vf 'format=nv12,hwupload' -c:v h264_vaapi -f null -
     ```
   - NVIDIA: `podman exec jellyfin nvidia-smi` lists the card.
4. **Switch it on in Jellyfin. It is off by default.** Dashboard, Playback, Transcoding: choose **VAAPI** (Intel, AMD), **Intel QuickSync** (Intel), or
   **Nvidia NVENC**; set the VA-API device to `/dev/dri/renderD128`; tick the codecs your GPU supports for hardware decoding
   (`vainfo` shows them: H.264, HEVC, VP9, AV1 vary by generation); tick **Enable hardware encoding**. Save.
5. **Prove it with a real stream.** Play a file in a client with a quality limit (so it must transcode), then Dashboard, Activity or Playback:
   it should say the stream is transcoding. Check the log: Dashboard, Logs, newest `FFmpeg.Transcode-*.log` should mention `h264_vaapi` or
   `h264_nvenc`, **not** `libx264`. `libx264` means the CPU is doing the work.

## 4. The easily missed list

- [ ] **The integrated GPU is disabled in the BIOS.** Many desktop boards turn it off when a graphics card is installed. `lspci` then shows only the card.
- [ ] **No host driver.** The container can't use a GPU the host can't drive. Install the driver first, then verify with `vainfo`.
- [ ] **No device in the container.** The units do not map a GPU by default, on purpose: a missing device stops Jellyfin starting. You add it with a drop-in.
- [ ] **Rootless Podman and groups.** Rootless containers lose your user's groups unless `GroupAdd=keep-groups` is set. The device then exists but is unreadable.
- [ ] **Your user is not in the `render` group.** Check `id`.
- [ ] **It is switched off in Jellyfin.** Hardware transcoding is a setting you must enable, per server.
- [ ] **The wrong codec ticked.** Enabling a codec your GPU can't decode makes the stream fail, not fall back. Tick only what `vainfo` lists.
- [ ] **More than one GPU.** The render device may be `renderD129`, not `128`. Use the one `vainfo` agrees with.
- [ ] **A virtual machine.** No GPU unless you pass one through, and not every hypervisor can.
- [ ] **A drop-in not reloaded.** After editing: `systemctl --user daemon-reload`, then restart the unit.
- [ ] **Assuming.** "It started" is not "it transcodes with the GPU". Step 3 and step 5 above are the proof.

## 4b. Keep it cool: low-power encoding and a transcode throttle

On my i5-8500T a single 1080p HEVC 10-bit stream transcoded for an Xbox pushed the chip to **94 to 100 °C**. The CPU was only about 40% busy: the heat came from the integrated GPU, which shares the chip and heatsink. Two things fixed most of it. Check what you have first:

```bash
sudo sh -c 'cat /sys/kernel/debug/dri/*/gt0/uc/huc_info'      # "status: RUNNING" means HuC is loaded
```

If it says disabled (the default on this CPU generation), load Intel's HuC firmware (it is already in `linux-firmware`), rebuild, and reboot when the server is idle and cool:

```bash
echo "options i915 enable_guc=2" | sudo tee /etc/modprobe.d/i915.conf && sudo update-initramfs -u && sudo reboot
```

Undo it with `sudo rm /etc/modprobe.d/i915.conf && sudo update-initramfs -u`. Then in Jellyfin (Dashboard, Playback, Transcoding) turn on **Enable Intel low-power H.264 hardware encoder** and **Throttle transcodes**. Prove it: a running transcode's command line shows `-low_power 1`.

**My result:** the same stream peaked at about **86 °C** instead of 96 to 100 °C, in short bursts. Lower the player's bitrate cap too (a 12 Mbit/s request is high for 1080p), and prefer direct play: a client that plays the file as it is makes no heat at all. Not every chip supports this; if the video fails after switching it on, switch it off again.

## 5. Other apps that can use the GPU

- **Immich video transcoding:** Administration, Settings, Video Transcoding, Hardware acceleration (QSV, NVENC, VAAPI or RKMPP). The device must be
  mapped into the `immich-server` container the same way (a drop-in for that unit). Not enabled on my server.
- **Immich machine learning (search and faces):** accelerated through a *different image variant* (CUDA for NVIDIA, OpenVINO for Intel, ROCm for AMD, plus
  ARM variants), not a setting. My server runs the plain CPU image. See Immich's documentation before switching.

## 6. Without a GPU

Software transcoding works, and the machine will be busier during a transcode. The best fix is to avoid transcoding: have clients play the original
quality ("Direct Play"), and keep media in formats your devices support. I have not benchmarked CPU-only transcoding here.
