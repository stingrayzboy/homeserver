# Wizard plan: build your own home server by answering questions

**Status:** proposal, for review. Nothing here is built. **Goal:** one command, typed on the server itself, that asks what the person wants the server to
do, installs exactly that and nothing more, checks the hardware to get the most out of it, asks for the passwords itself, and then walks them through the
few things that can only be done in a web browser. It is for people who are not comfortable in a terminal and who may own one computer only.

This builds on the settings system (`docs/PLATFORM_PLAN.md`, phases 1 to 3, pull requests #10 to #12): the wizard is a **front end**. It decides, writes the
answers as ordinary settings, and runs the same engine (`preflight.sh`, `bootstrap.sh`, `render-units.sh`, the `setup-*` scripts) that already exists and is
tested. It does not become a second installer.

## 1. Principles

1. **Modular.** A service is a module with a manifest. Nothing is installed that was not chosen. Today `bootstrap.sh` installs every unit in `quadlet/`; that
   changes first (phase W0).
2. **On the server, alone.** No SSH, no second computer needed to start. It runs from the server's own keyboard, or any terminal the person already has. It
   reads its answers from the terminal (`/dev/tty`), so the "download and run" one-liner works.
3. **The person types the passwords.** Nothing is generated behind their back and nothing is printed back. Every prompt says what the password is for.
4. **No pretending.** Some things can only be done in the service's own web page (Jellyfin's first-run wizard, creating the Immich admin). The wizard says
   so, shows the exact address and the exact clicks, and checks whether it was done. It never leaves anyone thinking "it is taken care of".
5. **Look after the beginner.** Colour, boxes, plain words, a reason for every question, an "I do not know" path that picks a safe default and says what it
   picked. No jargon without a one-line explanation.
6. **Use the hardware it finds.** Detect, decide, and tell the person what it decided and why (the way the HuC check decided that Jellyfin should use
   low-power encoding). Always allow an override.
7. **Safe to re-run.** Run it again to add or change something. It never stops a running service, never deletes data, and shows a plan before it changes
   anything (`--dry-run` shows only the plan).
8. **Honest and tested.** Every phase is tested on a fresh VM. The wizard's screens are tested by driving a pseudo-terminal, as `setup-secrets.sh` already is.

## 2. What the person sees

The screens, in order. (Boxes and colours are drawn with ANSI and Unicode; the sketches show the layout, not the colours.)

```text
╭──────────────────────────────────────────────────────────────────────────────╮
│  🏠  Home Server Wizard                                          step 1 of 7 │
│                                                                              │
│  I will ask what you want your server to do, then set it up for you.        │
│  Nothing is installed until you say so at the end.                          │
│                                                                              │
│  I looked at this computer:                                                  │
│     ✔ Intel Core i5-8500T, 6 cores          ✔ 16 GB memory                  │
│     ✔ 238 GB disk (49 GB free after setup)  ✔ wired network, 192.168.1.50   │
│     ✔ Intel graphics (good for video)       · no USB drive attached          │
│                                                                              │
│                            [ Enter ] continue    [ q ] quit                  │
╰──────────────────────────────────────────────────────────────────────────────╯
```

```text
 What should your server do for you?          (↑ ↓ move   space tick   enter done   ? help)

  [x] 🎬 Stream my movies and music          Jellyfin: your own Netflix. Phones, tablets, TVs and
                                             browsers play what you put in the Movies/TV/Music folders.
  [ ] 📺 Be the box under my TV              Kodi on this machine, started automatically on the TV, with
                                             a remote. Needs a monitor on this machine. Works with the above.
  [x] 📸 Back up my family's photos          Immich: your own Google Photos. The phone app uploads photos
                                             as they are taken. Needs about 2 GB of memory.
  [ ] ☁️  Replace Google Drive                Nextcloud: files, calendar and contacts that sync to your
                                             devices. Needs about 1 GB of memory.
  [x] 📁 Share folders on my network (NAS)   Windows and Mac see the server as a drive. Disk health
                                             warnings are set up for you.
  [ ] 🌍 Reach it when I am away from home   Tailscale: a private, free way to open your server from
                                             anywhere without opening your router.
```

Then, one question at a time, each with its reason:

- **Monitoring.** "Do you want charts of how your server is doing (heat, disk, memory) and a log viewer? (Grafana and Prometheus.) It uses about 1.5 GB of
  memory and a little disk." Yes installs the monitoring module; no installs none of it.
- **Admin console.** "Do you want a web page to manage the server itself (updates, disks, a terminal)? (Cockpit.) Handy if you do not like the command
  line." Yes installs and configures Cockpit on port 9091, with its documented port setting.
- **Reaching the server away from home (Tailscale).** A screen of its own that explains the choice before asking, because it changes who can reach the
  server (the sketch below). The answer is a plain yes or no, and "not now" is the default; the wizard can be run again later to add it.
- **Passwords.** One at a time, hidden, typed twice, with the rule shown ("12 or more letters, digits or . _ ~ @ % + : , = -") and what it is for. See
  section 6.
```text
 🌍  Reaching your server when you are away from home

  Tailscale makes a private, encrypted link between your own devices, so your phone can open your
  server from anywhere, as if it were at home. Nothing is opened on your router.

   ✔ Why people like it                          ⚠ What you should know
   ─ Free for personal use (check their terms)   ─ You need an account with Google, Microsoft, GitHub
   ─ No router settings, works behind any ISP      or Apple. Tailscale (a company) then knows which
   ─ Encrypted end to end between your devices     devices you have and when they connect. It cannot
   ─ Same web addresses, from your phone             read what they send.
                                                  ─ Every phone or laptop that should connect needs
   ✘ What it is not                                  the Tailscale app, signed in to the same account.
   ─ Not a public link: you cannot send a          ─ If someone takes over that account, they can
     friend an address (they would need an           reach your server. Use a strong password and
     invitation and the app)                         two-step sign-in on it.
   ─ Not a replacement for good passwords         ─ By default every device on your account can open
                                                    every service on the server. That includes ones
   Your choice                                      with no login at all (Prometheus, node-exporter).
   ( ) No, only at home (you can add it later)    ─ You will need to sign in again about every
   ( ) Yes, set up Tailscale                         6 months (the key expires) and keep it updated.
```

  If the answer is yes, the wizard shows a second, short screen, **"What will be reachable from outside"**: a table of every web address and whether it has a login
  (Jellyfin, Immich, Nextcloud, Grafana and Cockpit do; Prometheus and node-exporter do not), and lets the person leave services off remote access. It then
  runs the Tailscale sign-in, shows the link to open **on their phone**, waits until `tailscale status` says it is signed in, and prints the server's Tailscale
  address and name for the checklist. It never turns on Tailscale Funnel (public sharing), exit-node or subnet routing, and it says it will not.

- **Review.** A plain list of what will be installed, how much memory and disk it will use, which web addresses will exist, and what the wizard decided from
  the hardware ("Jellyfin will use your Intel graphics for video, in low-power mode"). `[ Install ]` or go back.
- **Install.** A progress screen with a bar and one friendly line per step ("Downloading Jellyfin... 2 of 7"), the log going to a file.
- **Your turn.** The most important screen: a personalised checklist for the things only the person can do in a browser (section 7).

## 3. Goals, modules and what each one installs

The questions are about goals; each goal switches on one or more **modules**. A module is the unit of modularity: it can be chosen, installed, described,
tested and removed on its own.

| The person's goal | Module (id) | What is installed | Needs (guide) | Done in the browser |
| --- | --- | --- | --- | --- |
| Stream movies and music | `media` | Jellyfin; the media folders; Samba share for them if NAS is chosen | about 1 GB | first-run wizard; add libraries |
| Be the box under my TV | `settop` | Kodi appliance (`setup-kodi.sh`), Jellyfin add-on | a monitor; implies `media` | sign in to the add-on once |
| Back up my family's photos | `photos` | Immich, its database, cache and (if the memory allows) machine learning | about 2 to 3 GB | create the admin; install the phone app |
| Replace Google Drive | `files` | Nextcloud, its database and cache | about 1 GB | sign in; install the desktop and phone apps |
| Share folders on my network | `nas` | Samba, `smb.conf`, SMART disk monitoring | no containers | set the Samba password; connect from a Mac or PC |
| Charts and logs | `monitoring` | Prometheus, Grafana, Loki, Alloy, node-exporter | about 1.5 GB | sign in to Grafana |
| A web page to manage the server | `console` | Cockpit on 9091 | no containers | sign in with the server's own login |
| Reach it when away | `remote` | Tailscale (`sudo tailscale up`); the "what is reachable from outside" step; a note in the review | an account at Google, Microsoft, GitHub or Apple | sign in once on the phone (a link is shown), install the app on each device |
| (extra) Back up the server to a USB drive | `backup` | `setup-backup.sh` | a USB drive | none |

Choices that depend on each other are handled by the manifests, not by the wizard's code: `settop` requires `media`; `photos` warns on less than 8 GB;
choosing nothing is refused with an explanation.

### How a module is described

`modules/<id>/module.conf`, in the same flat `KEY=value` format the settings use (read by Bash, never run; no parser to install):

```text
TITLE="Stream my movies and music"
SUMMARY="Jellyfin: your own Netflix ..."          # the one-paragraph, plain-words explanation shown next to the checkbox
UNITS="jellyfin"                                  # quadlet units this module owns
REQUIRES=""                                       # other modules it cannot work without
RAM_MB=1024                                       # shown on the review screen, summed, checked against the machine
DISK_NOTE="your movies need space: about 1 GB per hour of video"
PORTS="PORT_JELLYFIN"                             # which settings hold its web ports
PASSWORDS=""                                      # which prompts it needs (ids), each with its own explanation file
```

plus `explain.txt` (the longer "what is this" text behind `?`), `next-steps.txt` (the browser checklist, with `{ADDRESS}` and `{PORT_JELLYFIN}`
placeholders) and an optional `detect.sh` (a module's own hardware questions). Adding a service later means adding a folder, not editing the wizard.

## 4. The hardware step

A **probe** reads the machine (no root needed for most of it) and produces a report of plain facts; a **rule set** turns facts into decisions; the review
screen shows each decision with its reason, and each can be overridden. Rules are small, declarative and tested against saved fixtures (copies of `/proc`,
`/sys` and `lspci` output from real machines), exactly as `gpu-metrics.sh` is tested against a pretend `/sys`.

| Fact | Where it comes from | Decision |
| --- | --- | --- |
| CPU model, cores, architecture | `/proc/cpuinfo`, `uname -m` | refuse an architecture the images do not support; sets `GOMAXPROCS`-style limits for the backup |
| Memory | `/proc/meminfo` | under 8 GB: do not offer `photos` machine learning, set `SVC_*_MEMORY_MAX` limits for the heavy services, say so; 16 GB or more: no limits |
| Disks and free space | `lsblk`, `df` (the existing `preflight.sh`) | the storage gate runs first, as today; picks the largest internal disk for data; offers a plugged-in USB disk for `backup` |
| Intel graphics | `lspci`, `/dev/dri`, `i915` | `HOST_GPU=intel`; installs the VA-API driver; adds the Jellyfin GPU drop-in |
| **HuC firmware** | `/sys/kernel/debug/dri/*/gt0/uc/huc_info`, `modinfo i915` | if HuC is not running and the CPU generation supports it, offers `i915.enable_guc=2` (the documented fix for heat), **at the end of the install with a reboot the person agrees to**, and puts "turn on Intel low-power H.264 encoder and throttle transcodes" at the top of the Jellyfin checklist |
| AMD or NVIDIA graphics | `lspci` | AMD: `HOST_GPU=amd`; NVIDIA: explain that it needs extra steps and leave it out (as today) |
| Running in a virtual machine | `systemd-detect-virt` | no GPU steps, a note that the TV-box needs a screen |
| Wired or wireless | `ip link` | warn on Wi-Fi only (streaming and backups prefer a cable) and explain how to reserve the address on the router |
| Addresses and ports in use | `ip addr`, `ss -ltn` | refuse a port clash before anything is installed (the settings loader already refuses clashes between its own ports) |
| Thermals | `/sys/class/thermal` | on a fanless or hot machine, enable the transcode throttle advice and the existing backup heat guard |
| An existing install | the settings, running units | switches to "change my server" mode: shows what is installed, offers to add or adjust |

The wizard writes the decisions as settings (`HOST_GPU`, `SERVICES_ENABLED`, `SVC_*`, `PORT_*`), so everything it did is visible with
`scripts/config.sh show` and checked by `scripts/drift.sh` afterwards.

## 5. How the person starts it (on the server)

```bash
wget -qO- https://raw.githubusercontent.com/stingrayzboy/homeserver/<release>/install.sh | bash
```

`install.sh` is deliberately small and does only this: print what it is about to do; check it is a supported system; download the **release tarball for a
pinned version** (not the moving `main`); verify its SHA-256 against the value in the one-liner's own page; unpack into `~/homeserver-config`; and `exec` the
wizard with the terminal re-attached (`exec ... < /dev/tty`), because the script itself arrives on standard input. It needs only what a fresh Ubuntu Server
already has (`bash`, `wget`, `tar`). It asks for `sudo` only when a step needs it and says why first.

Because running a script that arrives on a pipe asks people to trust it, the page shows the safer two-step form first (download, read it, then run it) and
the installer prints the checksum it verified. The wizard never asks to be run as root; it asks for the person's `sudo` password at the moment of each
privileged step (packages, lingering, Cockpit, the optional firmware setting) and lists those steps on the review screen.

## 6. Passwords

- **The person types every password the install needs.** Hidden input from `/dev/tty`, typed twice, the existing 12-character rule shown, never echoed,
  never in a command line, never in a log, never in the saved answers. They go straight into the mode-600 env files the services already read.
- **Each prompt says what it is.** "Your Nextcloud administrator password: you will type this to sign in at http://192.168.1.50:8081 as `admin`." For
  database passwords that no person ever types, the wizard asks once for a single "internal services password" and explains that it is only for the
  services to talk to their databases and must be kept (see open question 2).
- **Where a service sets its own admin in the browser** (Jellyfin, Immich), the wizard does not ask for a password at all and says it will be chosen there.
- **A password is never changed later by editing a file** (a database keeps the one it was created with). The wizard says so, and "change my server" mode
  does not offer to re-ask for them.

## 7. The part only the person can do

The wizard's last screen and a file, `~/SERVER-NEXT-STEPS.txt`, list what is left, in order, for the modules chosen. Each step has the address, what to click
and why. Where the server can tell whether it was done, the wizard checks and ticks it live:

| Module | A check the wizard can make |
| --- | --- |
| Jellyfin | `StartupWizardCompleted` from `/System/Info/Public` |
| Immich | whether an admin exists (`/api/server/config`) |
| Nextcloud | installed, and the admin login works |
| Grafana | the login answers; the data sources are healthy |
| Tailscale | `tailscale status` shows this machine signed in; its Tailscale address and name are read back |
| Cockpit | the login page answers on 9091 |

For people with one computer: the wizard asks "what will you use to finish setup (a phone, a tablet, another computer on the same Wi-Fi)?" It shows the
addresses large, and a **QR code in the terminal** for the phone (when `qrencode` is present, or from a tiny built-in encoder). If the answer is "I have
nothing else", it says plainly that these services are used through a web browser and offers the on-box option from open question 7 instead of leaving
them stuck.

## 8. The terminal experience

- **Pure Bash plus ANSI**, no packages needed before the wizard starts: a banner, Unicode boxes, 8 and 256-colour palettes (and plain text when `NO_COLOR`
  is set, `TERM=dumb`, or the terminal cannot show it), emoji with an ASCII fallback, a progress bar and spinner, and widths that follow the window.
- **Checkboxes** with arrow keys and space, and the same screen with number keys (type 1, 3, 4) when raw key reading is not available. `?` explains the
  highlighted item; `b` goes back one step; `q` quits safely; Ctrl-C is handled and says nothing was changed.
- A `--plain` mode (no colour, no boxes, line by line) for screen readers and slow links, and `--dry-run` to see the plan only.
- Tone: second person, short sentences, every error says what happened, what is safe, and what to do next.

## 9. Phases (each its own pull request, each tested on a fresh VM)

| Phase | What is delivered | Done when |
| --- | --- | --- |
| **W0 modules** | `modules/*/module.conf` for today's services; `bootstrap.sh` installs only the selected modules' units, folders and secrets; `--answers FILE` (non-interactive) so the engine is testable without a terminal | with no selection everything behaves as today (all 458 tests pass unchanged); each module installs alone on a fresh VM; a smaller selection leaves the rest absent |
| **W1 terminal library** | `lib/tui.sh`: banner, boxes, colours and fallbacks, checkbox list, yes/no, hidden password prompt, progress, spinner; a demo script | pseudo-terminal tests for every widget (keys, fallback, `NO_COLOR`, narrow window); looks right in a real terminal over the VM console |
| **W2 hardware probe and rules** | `lib/probe.sh`, `scripts/probe.sh` (prints the report), the rule set, fixtures of real machines | every rule has a fixture test; the report on the VM and on the mini PC is right; HuC decision reproduces the documented one |
| **W3 the wizard** | `wizard.sh`: the screens in section 2, wired to W0, W1 and W2; settings written as answers; review; install with progress; `--dry-run` | a scripted run per profile (media only, NAS only, photos only, everything) produces the expected settings and a working install on a fresh VM |
| **W4 guided next steps** | per-module `next-steps.txt`, live checks, `~/SERVER-NEXT-STEPS.txt`, the QR code | each checklist verified by doing it by hand on the VM; the live ticks flip when the step is done |
| **W5 distribution** | `install.sh`, the release and checksum process, "change my server" mode, the docs and wiki | the one-liner works on a fresh VM from a real release; re-running adds a module without touching the others |
| **W6 matrix and polish** | fresh-VM runs of every profile, hardware fixtures from more machines, the wording pass, the wiki | the matrix is green; a person who has never used a terminal completes it (a real trial) |

## 10. How it is tested (VM only, as agreed)

- **Pseudo-terminal tests** (`tests/pty_run.py`, already in the repo) drive the wizard with scripted keystrokes and assert on the screens with the colour codes
  stripped; golden screens for the main steps.
- **Fixture tests** for the probe and the rules; no real hardware needed to test a decision.
- **The engine is already tested** (458 tests); W0 adds module-selection tests to it.
- **Fresh-VM runs** per profile, recorded in each pull request as for the settings work (before and after state, timings, what was not covered).
- **Not testable on a VM, so flagged openly:** real GPU decisions (HuC, AMD, NVIDIA), the TV-box on a real screen, Tailscale. These are validated on the mini PC
  by its owner before a release, and the fixtures keep the decisions from regressing.

## 11. Risks and how they are handled

| Risk | Handling |
| --- | --- |
| "curl | bash" trust | pinned release and checksum, the two-step form shown first, the installer is small and readable, no root, nothing installed before the review screen |
| A beginner is left half-way (power cut, lost network) | state is saved after each step; running the wizard again continues; every step is idempotent (the engine already is) |
| The wizard becomes a second installer | it only writes settings and calls the tested engine; no install logic in `wizard.sh` |
| Scope growth (more services) | a module is a folder; the wizard needs no change to list a new one |
| Weak hardware chosen for heavy modules | the memory rules warn, set limits, or leave a module out, and say why |
| Tailscale makes "all networks" mean "the whole tailnet" too | the explanation screen says so; the wizard lists what has no login; the engine's `EXPOSE_*` values can keep Loki and Alloy on this machine only (already the default); **Prometheus and node-exporter use host networking and cannot yet be limited, so a follow-up is proposed (question 10)** |
| Terminal differences | everything has a plain fallback; a `--plain` mode; tested through a pseudo-terminal at several widths |

## 12. Questions for you

1. **"Image Backups".** I read it as **phone and family photo backup (Immich)**. Did you also mean backing up whole disks or the server itself? I have
   proposed that as a separate, optional `backup` module (restic to a USB drive) because it is a different goal. *Recommended: keep both, separate.*
2. **Passwords nobody types** (the databases). You asked that the wizard not generate passwords. For the internal database passwords, which no person will
   ever type, I propose **one prompt** ("internal services password: keep it, but you will never type it") used for all of them, with the explanation.
   *Alternative:* ask for each. *Recommended: one prompt.*
3. **Supported systems.** *Recommended:* Ubuntu Server 26.04 on x86-64 first (what is tested), refuse anything else with a clear message; Debian and ARM later.
4. **Where it lives.** A public release tag on `stingrayzboy/homeserver`, `install.sh` fetched from `raw.githubusercontent.com`. Do you want a shorter address
   (your own domain or a redirect)? *Recommended: start with the GitHub address, add a redirect later.*
5. **Cockpit and Samba from the wizard** need `sudo` and change system files outside the home folder (`/etc/samba`, the Cockpit socket). *Recommended:* the review
   screen lists every system change before it is made.
6. **Interface.** Pure Bash (no dependency) versus `whiptail`/`dialog` (plainer, preinstalled on some systems, fewer graphics). *Recommended: pure Bash.*
7. **People with one computer and no phone or tablet.** The services are used in a browser. Options: (a) say so plainly and stop, (b) offer an optional on-box
   browser (a minimal desktop and Firefox, heavy and a security surface on a server), (c) offer text-mode access for the few admin steps. *Recommended: (a) plus
   the QR/phone path, and (b) only as an explicit "I understand" module later.*
8. **Removing a module.** *Recommended:* "change my server" can stop and disable a module's units **only when the person asks**, and never deletes their data;
   it prints where the data is.
9. **Google Drive replacement scope.** Nextcloud covers files, calendar and contacts. Office editing (Collabora, OnlyOffice) is not part of this. Fine?
10. **Tailscale and services with no login.** Prometheus (9090) and node-exporter (9100) listen on every network and have no login, which today is fine on a
   home network but becomes "every device on your Tailscale account" once Tailscale is on. Options: (a) say so and let the person untick the monitoring module
   for remote use, (b) add a way to bind them to the home-network address or this machine only, so they are not on the Tailscale interface, (c) put a login in
   front. *Recommended: (a) now, (b) as a follow-up to the settings system.* A related need: an exposure value meaning "this home network only", which the
   current `lan` (all networks) does not express.
11. **Name and tone.** "Home Server Wizard"? The sketches use a house emoji and a friendly voice. Say if you want it plainer or more playful.

## 13. What happens next

Nothing is built until you answer section 12 and approve the phases. The first pull request would be **W0 (modules)**, because it changes how `bootstrap.sh`
installs and everything else depends on it. It is also the lowest risk: with no selection, every existing behaviour and all 458 tests stay as they are.
