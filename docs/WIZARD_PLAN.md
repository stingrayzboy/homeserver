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
7. **Safe to re-run, and able to undo.** Run it again to add, change or **remove** something (section 8). It never stops a service or deletes data except when the
   person asks for exactly that, it shows a plan first (`--dry-run` shows only the plan), and it only ever removes what it can prove it created.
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
| Back up my family's photos ("Image Backups") | `photos` | Immich, its database, cache and (if the memory allows) machine learning | about 2 to 3 GB | create the admin; install the phone app |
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
the installer prints the checksum it verified. The installer also places the `homeserver` command (section 8.6) so that adding and removing later does not need the one-liner. The wizard never asks to be run as root; it asks for the person's `sudo` password at the moment of each
privileged step (packages, lingering, Cockpit, the optional firmware setting) and lists those steps on the review screen.

## 6. Passwords

There are two kinds, and the wizard treats them differently:

| Kind | Examples | What the wizard does |
| --- | --- | --- |
| **Passwords a person uses** | the Nextcloud and Grafana administrator logins, the Samba password, Cockpit (the server's own login) | **the person types them**: hidden input from `/dev/tty`, typed twice, the existing 12-character rule shown, never echoed, never in a command line, a log or the saved answers. Each prompt says what the password is for ("you will type this to sign in at http://192.168.1.50:8081 as `admin`"). They go straight into the mode-600 env files the services already read. |
| **Internal passwords nobody ever types** | the Immich and Nextcloud database passwords | **generated by the wizard** (strong, random), stored mode 600 in the same env files, **never printed**. The databases are only on a private Podman network and publish no port, so the password is never a thing a person enters, remembers or can lose by forgetting it. |

- **Where a service sets its own admin in the browser** (Jellyfin, Immich), the wizard does not ask for a password at all and says it will be chosen there.
- **The way in, should it ever be needed (decided).** A generated password nobody knows must not become a lock nobody can open, so the wizard keeps a supported
  door. `homeserver db <immich|nextcloud> shell | dump | reset-password` runs inside the database container with `podman exec` (the same way the backup already
  takes its dumps: the official database image trusts connections from inside its own container, so it needs no password and exposes nothing on the network). The door is
  open only to the user that owns the rootless Podman, which is exactly who can already read the password file, so it adds no new access. `reset-password` changes the password
  **in the database and in both env files together** (a database keeps the password it was created with, which is why editing one file alone breaks a service), and it is on
  the plan screen like any other change. If a password file is ever lost, this is the recovery path, and it is tested (scenario 12 in section 11).
- **A password is never changed later by editing a file.** The wizard says so, and "change my server" mode only offers `reset-password`, never "type a new one".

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
nothing else", it says plainly that these services are used through a web browser and offers the on-box option from open question 4 instead of leaving
them stuck.

## 8. Add, change and remove (the lifecycle)

The wizard is not only for a clean machine. It has three starting points, and the first thing it does, every time, is **take an inventory**.

| The machine is... | What the wizard does |
| --- | --- |
| **clean** (nothing of ours) | the install flow of sections 2 to 7, module by module; only the core and the chosen modules are installed |
| **partly set up** (some modules, by the wizard or by hand) | shows "Your server today", and offers **Add**, **Change** or **Remove** |
| **fully set up the README way** (like the test VM) | the same, after *adopting* what is there (below) |

```text
 Your server today                                   (192.168.1.50, 16 GB memory, 49 GB free)

   ✔ 🎬 Jellyfin        running   http://192.168.1.50:8096     data: 312 GB       installed by this wizard
   ✔ 📸 Immich          running   http://192.168.1.50:2283     data: 41 GB        found, set up by hand
   ⚠ ☁️  Nextcloud       stopped   (its database is not running)                    needs repair
   · 📁 Shared folders  not installed
   ✔ 📈 Monitoring      running   http://192.168.1.50:3000
   · 🌍 Tailscale       not installed

   What would you like to do?   ( ) Add something   ( ) Change something   ( ) Repair   ( ) Remove something
```

### 8.1 Receipts: how the wizard knows what is its own

When a module is installed, the wizard writes a **receipt** (`~/.config/<brand>/receipts/<module>.receipt`, the same flat `KEY=value` format, no secrets): the
units and drop-ins it made, the folders it created, where the data is and whether another module shares it, every image it pulled, the Podman networks and
volumes, the packages it added, the system files it changed (with the path of the saved original), the system user or group it created, and the settings it
owns. It also records **what was already there before** (a package the person had installed earlier is recorded as "pre-existing" and is never removed).
**Removal only ever touches what a receipt says the wizard created.** That one rule is what makes "clean" safe.

### 8.2 Adopting a server that was set up the README way

There are no receipts on such a machine, so the wizard builds them from reality: the units in `~/.config/containers/systemd` map to modules through each
module's `UNITS=`, the data folders under `~/homeserver` and `~/homelab` map to their module, and the system pieces (Samba, Cockpit, the Tailscale package, the
Kodi user, the smartd and backup timers) are recognised by their known paths. The receipt is marked `SOURCE=inferred`. For the things the wizard **cannot prove it
created** (for example a Samba package that may have been installed by the owner) it **asks** before it will ever remove them. Adoption writes nothing but
receipts, and the person can look at them first.

### 8.3 Add

- Adds only the new modules; **never touches an existing module's data, passwords or settings** (the password files already are never overwritten).
- Checks the new modules against what is already running: total memory, ports in use (a clash is refused before anything is changed), and whether a module it
  depends on is installed (it offers to install it).
- Prompts for passwords only for the new modules, and shows the plan before it does anything, as in a first install.
- Prints the restart lines for anything it cannot apply without a restart; **it does not restart the services that are running**.

### 8.4 Remove

The menu starts with the question you asked for: **"Remove everything the wizard manages, or choose modules?"**

1. **Choose what to remove** (checkboxes with each module's state, data size and location, and what depends on it), or **remove everything**.
2. **For each module: "Remove it, keep my data" or "Remove it and delete its data too"** (full removal with or without data). The default is keep. Deleting data needs the person to **type the module's name**, shows the size and the exact folders first, and **offers to copy the data to a disk of their choice before deleting it**. If two modules share a data folder (the media folders are shared by Jellyfin and the shared folders), the folder is kept until the last module that uses it is removed, and the screen says so.
3. **The plan.** Every action in order, grouped by module, with `--dry-run` showing only this. Nothing happens until the person confirms.
4. **Execution**, dependents first (the TV box before Jellyfin, which it needs), each module as a unit of work that can be repeated safely if it is interrupted.
5. **Verification and a report.** The wizard checks that nothing is left (no unit, container, image, open port, timer or drop-in of the module) and prints what was removed, what was kept and where the kept data is. Anything it could not remove is listed with the command to do it by hand.
6. **"Remove everything"** ends with one more question: also remove the wizard's own receipts, its settings layer and the `homeserver` command, to return the machine to how it was before the wizard.

#### What "clean" means for a Podman service

Most modules are Podman containers, so removal is mostly container hygiene. For each module, in this order:

| Step | What | The safety rule |
| --- | --- | --- |
| 1 | `systemctl --user disable --now` the unit, and its timers | only units in the receipt |
| 2 | remove the **generated** drop-ins (`50-config.conf`, `zz-config.conf`); ask about a drop-in the person wrote (`10-local.conf`, `20-gpu.conf`) | the "generated" marker is already how the renderer tells them apart |
| 3 | remove the unit file, `daemon-reload`, `reset-failed` | |
| 4 | `podman rm -f` the container (and its anonymous volumes) | |
| 5 | **purge the image and its history**: `podman image rm` the module's images, then prune the untagged and dangling layers left behind | **an image shared by another installed module is kept** (Valkey is used by two services); the wizard counts users of each image |
| 6 | remove the module's Podman **network** and named volumes | only if no other module uses them |
| 7 | remove the module's settings keys from the wizard's own settings layer (below) | the person's own edits in their settings files are never touched, and any that mention the module are listed |
| 8 | with "delete my data": remove the data folders and the password files in the receipt | typed name; never follows a symlink or crosses a mount point |

**On "history":** the image's layer history, stopped containers, volumes, networks and the unit's failed state are all removed. What Podman cannot do is delete one
unit's lines from the journal (the system journal is shared and is trimmed by age or size, for all services at once), so the wizard offers, **only in "remove
everything"**, an optional "also clear old logs" step that trims the journal for the whole machine and says so.

#### Packages and system files

`bootstrap.sh` needs no root, but Samba, Cockpit, Tailscale and the TV box do. For those the receipt lists the packages the wizard added; on removal it runs
`apt remove` for **only those** (never for a package that was already there, and not `purge` unless the person chose to delete the module's data), restores the
saved original of any system file it changed (`/etc/samba/smb.conf`), and removes its Cockpit socket setting and the `kodi` user and service. It lists every
`sudo` action on the plan screen before asking for the password.

#### Tailscale: a first-class lifecycle (this decides whether people trust the wizard)

Remote access that cannot be turned off cleanly would be worse than none, so Tailscale gets its own tested install **and** removal:

- **Install:** add the package source, `tailscale up`, show the sign-in link for the **person's phone**, wait until `tailscale status` says signed in, read back the server's Tailscale address and name for the next-steps checklist.
- **Remove:** in this order, because the order matters: (1) warn if the person is connected *through* Tailscale right now (an SSH session from a `100.x` address), because removing it would cut that connection; (2) `tailscale logout` so this machine's key stops working, then `tailscale down`; (3) put every service that was set to `EXPOSE_*=tailscale` back to a reachable setting the person chooses (otherwise the next bootstrap would stop with "no Tailscale address"); (4) remove the package and the package source the wizard added; (5) **tell the person to delete the machine from their Tailscale admin page** (the wizard shows the machine's name and the address, because logging out stops access but the entry stays in their account until it is deleted there), and check `tailscale status` reports it logged out.
- **Testing needs the owner (decided: a phone sign-in):** the wizard shows the sign-in link, the owner opens it on their phone and approves the machine, and the test then continues. No key is ever handed over or stored. After the removal test the owner checks that the admin page no longer lists the machine, which is also the proof that the "delete it on your admin page" instruction is clear.

#### What removal never does

It never touches a file that is not in a receipt; never removes a package that was already installed; never deletes a symlink's target or anything under a mount point; never deletes the backup drive's contents or a backup repository (the `backup` module's removal removes the timers and scripts and keeps the repository, with the same keep-or-delete choice for the data on the machine itself); never edits the person's own settings files; and never stops or removes anything that is not part of what they selected.

### 8.5 Where the wizard keeps its answers: a settings layer of its own

If the wizard wrote into `~/.config/homeserver/services.conf`, it would collide with the person's own edits, and removing a module would mean editing a file the person owns. So the settings loader gets **one more layer**, between the defaults and the machine files: `~/.config/<brand>/wizard/<group>.conf`. The wizard owns those files completely (it writes and deletes them); the person's files still win, as today. `scripts/config.sh show` labels the source `wizard`. The change to the loader is small and tested like the rest of it.

> **Decided (12 December 2026): the product is called *dominara*, and the permanent command is `dominara`** (`dominara status`, `dominara add`, `dominara remove`, `dominara repair`, `dominara db`, `dominara wizard`). Everywhere this plan writes `homeserver <something>` as a command, read `dominara <something>`. It is still one setting in `brand.conf` (W5), so nothing is hard-coded. Names that already exist on machines (`~/.config/homeserver`, the `homeserver-backup.*` units, `~/homeserver`, the repository URL) are **not** renamed by this decision: that stays the separate, optional migration described below, and `scripts/module.sh` keeps working as the engine underneath.

### 8.6 The command that makes this possible, and its name

Adding and removing later, without the download one-liner, needs a permanent command. The installer places a small command on the PATH (today `homeserver`):

```text
homeserver status          the "Your server today" screen, read-only
homeserver add             the Add flow
homeserver remove [module] the Remove flow (module name optional)
homeserver repair          fix what status shows as broken
homeserver db <name> ...   the way into a database (shell, dump, reset-password): section 6
homeserver wizard          the whole wizard again
```

**The name is a setting, not a word scattered through the code.** You may rename the product (for example to *dominara*), so the plan treats the brand as one file
(`brand.conf`: the product name, the command name, the folder under `~/.config` and the text shown) that the installer, the wizard screens and the docs read.
No new code hardcodes "homeserver". The existing names that carry the old word (`~/.config/homeserver`, the `homeserver-backup.*` units, the repository URL) are
**not** renamed by this plan: renaming them is a separate, optional migration (the settings folder is already a variable, `HS_CFG_MACHINE_DIR`), and the installer
would leave the old command as an alias during any transition.

### 8.7 What this changes in the engine

- **`drift.sh` and `check.sh` must follow the installed modules.** `check.sh` already follows `SERVICES_ENABLED`; `drift.sh` currently expects every unit in git to exist, so a media-only server would show drift. Both read the receipts (or `SERVICES_ENABLED`) to know what should exist.
- **The lifecycle is built as an engine first** (`scripts/module.sh status|install|remove|adopt|repair`, all with `--dry-run`), tested on the VM through every scenario below, and the terminal screens come after. The riskiest code is therefore proven before anything pretty depends on it.

## 9. The terminal experience

- **Pure Bash plus ANSI**, no packages needed before the wizard starts: a banner, Unicode boxes, 8 and 256-colour palettes (and plain text when `NO_COLOR`
  is set, `TERM=dumb`, or the terminal cannot show it), emoji with an ASCII fallback, a progress bar and spinner, and widths that follow the window.
- **Checkboxes** with arrow keys and space, and the same screen with number keys (type 1, 3, 4) when raw key reading is not available. `?` explains the
  highlighted item; `b` goes back one step; `q` quits safely; Ctrl-C is handled and says nothing was changed.
- A `--plain` mode (no colour, no boxes, line by line) for screen readers and slow links, and `--dry-run` to see the plan only.
- Tone: second person, short sentences, every error says what happened, what is safe, and what to do next.

## 10. Phases (each its own pull request, each tested on a fresh VM)

The order changed with the lifecycle requirements: **the engine that adds and removes comes before any screen**, because removal is the riskiest part and must be proven first.

| Phase | What is delivered | Done when |
| --- | --- | --- |
| **W0 modules and inventory** | `modules/*/module.conf` for today's services; **receipts** and **adoption** (read-only: `module.sh status` and `adopt` write nothing but receipts); the wizard settings layer in the loader; `drift.sh` and `check.sh` follow the installed modules; `bootstrap.sh` installs only the chosen modules' units, folders and secrets; `--answers FILE` | with no selection everything behaves as today (all 458 tests pass unchanged); `status` on the README-built VM reports every module correctly; each module installs alone on a fresh VM; a smaller selection leaves the rest absent and drift stays clean |
| **W1 lifecycle engine** | `scripts/module.sh install\|remove\|repair` with `--dry-run`: the Podman cleanup of section 8.4 (units, drop-ins, container, image and layer history, networks, volumes), shared-resource counting, keep-data and delete-data, the typed confirmation, the verification and the report, packages and system files from receipts | every scenario in section 11 passes on the VM, including interrupting a removal half-way and running it again; removing then re-adding a module with kept data picks the data up |
| **W2 Tailscale lifecycle** | the `remote` module's install and its ordered removal (section 8.4); the `EXPOSE_*=tailscale` hand-back; the admin-page instructions | install and remove tested with the owner's help (a real sign-in or an ephemeral key); `tailscale status` logged out afterwards; no service left bound to a Tailscale address |
| **W3 terminal library** | `lib/tui.sh`: banner, boxes, colours and fallbacks, checkbox list, yes/no, hidden password prompt, progress, spinner | pseudo-terminal tests for every widget (keys, fallback, `NO_COLOR`, narrow window); looks right on the VM console |
| **W4 hardware probe and rules** | `lib/probe.sh`, `scripts/probe.sh`, the rule set, fixtures of real machines | every rule has a fixture test; the HuC decision reproduces the documented one |
| **W5 the wizard and the command** | `wizard.sh` and the `homeserver` command (`status`, `add`, `remove`, `repair`, `wizard`) on top of W0 to W4; `brand.conf` | a scripted run per profile and per lifecycle path (below) produces the expected result on a fresh VM |
| **W6 guided next steps** | per-module `next-steps.txt`, live checks, `~/SERVER-NEXT-STEPS.txt`, the QR code | each checklist verified by doing it by hand on the VM |
| **W7 distribution and matrix** | `install.sh`, the release and checksum process, the docs and wiki, the fresh-VM matrix, the wording pass | the one-liner works on a fresh VM from a real release; a person who has never used a terminal completes it (a real trial) |

## 10b. W0, as built

W0 (modules and inventory) is in this repository. What it does, and where it differs from the plan above:

- **Nine manifests** (`modules/*/module.conf`: media, photos, files, monitoring are `container`; settop, nas, console, remote, backup are `system`), read by `lib/modules.sh` in the same flat, never-run format as the settings. A test asserts every unit belongs to exactly one module and that the default install is exactly the files in `quadlet/`.
- **`scripts/module.sh`** with `list`, `status` (every starting state), `adopt`, `receipt` and `select`. **It installs and removes nothing**; it records receipts and writes the wizard's one answer, `SERVICES_ENABLED`, in the new **wizard settings layer** (`~/.config/homeserver/wizard/<group>.conf`, between the defaults and the person's own files).
- **`bootstrap.sh` installs only the chosen modules**: units and the networks they need, folders, owners, monitoring configs, the Jellyfin and GPU files, and password files (`setup-secrets.sh --only`). Choosing fewer never removes what is installed. With the default choice it does what it always did.
- **`drift.sh`** asks the server for its own `SERVICES_ENABLED` and expects those units (and files that belong to them) only; `check.sh` and `render-units.sh` already followed it.
- **Receipts** are written by `bootstrap.sh` (live runs only, `SOURCE=installer`) and by `module.sh adopt` (`SOURCE=inferred`, with `PACKAGES_UNPROVEN`, which removal will ask about). **Differences from the plan:** a receipt records what is there when it is written; it does not yet record which folders the installer itself created (that arrives with the install engine in W1, which is also where "what existed before" is captured properly). `--answers FILE` was not needed: the choice is the wizard settings layer, written by `module.sh select`.

## 10c. W1, as built

W1 (the lifecycle engine) is built for the **container modules** (media, photos, files, monitoring); the system modules (the TV box, shared folders, the web console, backup) and Tailscale follow in W1b and W2.

- `scripts/module.sh remove | install | repair`, over `lib/lifecycle.sh`. `remove` shows **the plan first, always**; keeps the data by default; `--delete-data` needs a typed confirmation (`--confirm-delete ID`, or typing the name at a terminal); `--copy-to DIR` copies the data first and stops if the copy is not complete; `--dry-run`; `--all` (dependents first); `--forget` (with `--all`, also forgets the receipts and the wizard's choice).
- **Removal is an ordered list of steps that are each safe to repeat:** stop, containers, generated drop-ins (one a person wrote is kept unless the data is being deleted too), unit files and the network files nothing else uses, images and the older layers left by updates, podman networks, the wizard's choice (so the next `bootstrap.sh` does not bring the module back), the configuration copies, the data (keep or delete), the receipt. It records what it knew in a marker first, so an interrupted removal is finished by running it again even after the unit files are gone.
- **Sharing is counted from the installed unit files**, comparing images by repository and tag (the two Valkey services spell the same image differently, one with a digest). A shared image is kept until its last user goes.
- **Safety rules, all tested:** only paths a manifest names, inside `~/homeserver` or `~/homelab`; a link or a mount point at or under a data folder is left alone; media folders are kept while the shared-folders module is installed; a module another installed module needs is refused; the person's own `SERVICES_ENABLED` is never overwritten (they are told). A static test requires every folder a module's units mount to appear in its manifest, so a mount added later cannot silently escape removal.
- **Manifests gained** `DATA_PATHS`, `CONFIG_PATHS` and `SHARED_WITH` (Jellyfin's config in `~/homeserver/jellyfin` and Alloy's data folder were missing from the inventory until this work).
- **Two defects only a real machine showed, both fixed and now tested:** (1) Podman keeps `repository:tag` and `repository@digest` as two images, so the last module to go left the other spelling behind (132 MB of Valkey); the engine now removes both once no installed unit uses them, and leaves a digest-only image alone while another unit still uses that repository. (2) A network's systemd service stays "active (exited)" after its network is removed, so after a remove and an install systemd never recreated the network and every container on it failed to start; the service is now stopped with its network file.
- **Differences from the plan:** `install` and `repair` are thin: they work out "what is installed plus these", store it in the wizard's layer and run `bootstrap.sh`, which is already the idempotent installer. An empty choice is a valid state (everything removed): `check.sh` says so and `bootstrap.sh` refuses to run with nothing chosen.

## 10d. W1b, as built

W1b adds the system modules (`nas`, `console`, `settop`, `backup`) to the engine; `remote` (Tailscale) stays W2 and is refused with a message.

- **Install:** `module.sh install <id>` runs the module's `scripts/setup-*.sh` (new `setup-nas.sh` and `setup-console.sh` turn the README's manual Samba and Cockpit steps into repeatable scripts; `setup-kodi.sh` and `setup-backup.sh` already existed). Before it runs, the engine writes `receipts/<id>.pre` listing which of the module's packages were already installed, so the receipt can say which packages the project **added**.
- **Remove:** stop and disable the module's units and timers, remove its user unit files and root-owned files, **remove only packages the receipt proves were added** (a server set up before receipts needs `--remove-packages`; `--autoremove` also clears what was installed only for them; a package another installed module lists is kept; `purge` when the data is deleted), keep root-owned settings and the Kodi account unless the data is deleted, put the original `smb.conf` back only when Samba itself stays, then the same data, receipt and verification steps as the container modules. Steps that need `sudo` say so in the plan, and `sudo` is asked once before anything changes.
- **Never touched:** the backup drive and repository, and the encryption password file (without it the backups cannot be opened); the manifest names it in `KEEP_PATHS`.
- **A removed module must not look installed:** a keep-mode removal leaves a note in `removed/<id>` so the settings it kept do not make detection report it installed; the note lets a later `--delete-data` finish the job, and an install clears it.
- **Safety, all tested:** root-owned paths must be specific files or folders under `/etc` or `/usr/local` (a static test checks every manifest); tests use a pretend root (`HS_LC_SYSROOT`) and stand-in installers (`HS_INSTALLERS`), so they never read the real `/etc` or run a real installer.
- **Defects the real machine showed, fixed with tests:** a plan printed before the first receipt gave different wording from the real run; a purge followed by "put the original back" left a stray `smb.conf`; deleting the data of an already-removed module was impossible; and a test that ran a real installer taught the suite to pin its pretend root.

## 10e. W3, as built

`lib/tui.sh` (the terminal library) and `scripts/tui-demo.sh` (a harmless tour that exercises every widget).

- **Widgets:** banner, boxes, colour and symbol helpers, wrapped text, checklist (arrow keys, space, enter, `?` explains the highlighted item, `b` back, `q` quit), one-answer list, yes/no with a default and `?` help, text and hidden password prompts (asked twice, checked by a rule function, never printed), progress bar, spinner, and a Ctrl-C guard that restores the cursor and says nothing was changed (exit 130).
- **It degrades instead of breaking:** colour only on a colour terminal (not for `NO_COLOR`, `TERM=dumb`, or a pipe); ASCII borders without a UTF-8 locale; no emoji on the Linux text console or in plain mode; the same lists with number keys when raw keys are unavailable; `--plain` for screen readers and slow links; the width follows the window (40 to 100).
- **Answers come back in variables** (`TUI_NAV`, `TUI_SELECTED`, `TUI_CHOICE`, `TUI_TEXT`, `TUI_SECRET`) and return codes 0, 10 (back) and 11 (quit), never through a sub-shell that could lose the screen or a key.
- **Tested through a real pseudo-terminal** (`tests/pty_run.py` can now send raw keys and set the window size): arrows, space, enter, back, quit, Ctrl-C, colours, a narrow window, a password that is not echoed.
- **Found by looking at it on a real terminal, not by a test:** a banner drew an empty box, and wrapping collapsed the spaces that line up columns inside a box. Both fixed, each with a test.
## 10f. W4, as built

`lib/probe.sh` (the probe and the rules), `scripts/probe.sh` (`--decide`, `--report`), and `tests/fixtures/machines/` (saved copies of eleven kinds of machine).

- **Facts:** architecture, CPU model, cores and Intel generation, memory, free disk, virtual machine or not, graphics vendors and whether the render device exists, the state of Intel's low-power encoder, wired or Wi-Fi, the hottest sensor, TCP ports already in use. Read-only and no root: what needs root (the encoder state) is `unknown`, never guessed.
- **Decisions:** `LEVEL|ID|TEXT|EFFECT`, with the reason in plain words and an effect the wizard applies: `set:KEY=value` (a setting), `drop:unit` (do not offer it), `offer:name` (ask the person). Rules cover architecture (ARM allowed with a warning, unknown refused), memory (under about 8 GB drops the photo module's machine learning and sets a ceiling; 16 GB or more sets none), disk (under 20 GB refused, under 50 GB warned), virtual machines, graphics (Intel set; AMD experimental; NVIDIA explained and left out; two chips asks), the low-power encoder (offered only for Intel generation 8 or newer when it is off), Wi-Fi only, a machine already hot, and port clashes.
- **Ports:** wanted ports come from the module manifests (the `PORT_` settings); a port held by an already-installed module is ours, not a clash.
- **Exit code 1** when any decision is `refuse`: the wizard stops there, before anything changes.
- **Testing is by fixture:** each rule is exercised against a saved machine that is not this one. A new rule needs a new fixture.
- **Found by running it on a real machine:** the first version refused to continue on the VM because its own containers held the ports (now recognised as ours); an exit code lost to `grep -q` closing a pipe under `pipefail` (decisions are now computed once into a variable); and a GNU-only `sed` pattern that read a different Intel generation on a Mac (now Bash's own regex).

## 10g. W5, as built

The command and the wizard: `brand.conf` + `lib/brand.sh`, `scripts/dominara` (dispatcher), `scripts/install-command.sh`, `scripts/wizard.sh` + `lib/wizard.sh` (the screens), `scripts/db.sh` (the way into the databases).

- **Name:** the product and its command are **dominara**, set in `brand.conf` only. `install-command.sh` links `~/.local/bin/<command>` (no root) and moves the link when the brand changes.
- **Commands:** `dominara` (the wizard on a new server, your server today on one that is set up), `status`, `add [MODULE]`, `remove [MODULE]` (data kept unless `--delete-data`; the typed-name confirmation is the engine's), `repair`, `db`, `probe`, `module ...` (the engine, every option), `help`, `version`. Screens take `--plain`, `--dry-run`, `--yes`.
- **The wizard flow:** look at this computer (the probe's decisions, in plain words; stop if one is a refusal) -> tick what the server should do -> the plan (what, where, how much memory, and what the hardware decided) -> yes or no (default no) -> the engine installs it with the terminal attached -> "Your turn" with the addresses. Hardware decisions become settings in the wizard's own layer, never the person's files. The screens never act themselves: every change goes through the tested engine.
- **Optional units:** a module may declare units the person can leave out (`OPTIONAL_UNITS`; today the photo recognition). A module without them is whole, not partial; a small machine's probe result drops it.
- **The way into the databases (`db.sh`):** `shell` (psql in the container), `dump` (a private file, an empty one is not kept), `reset-password`. A reset makes a new random password, changes the database (**and, for Nextcloud, its own `oc_admin` login**), writes **both** env files and **Nextcloud's own copy in `config.php`**, proves it over the container's network address (inside the container, loopback trusts any password, so it proves nothing), and restarts the service. The password is never printed and never on a command line (standard input and the environment only).
- **Not in this phase:** the Tailscale question and its lifecycle (W2: the wizard simply does not offer remote access yet), the full "Your turn" checklist with live ticks and the QR code (W6, the end screen lists addresses), the one-line installer (W7).
- **Database passwords are generated silently** (decided in section 6): the wizard sets `HS_INTERNAL_PASSWORDS=generated`, so `setup-secrets.sh` makes the Immich and Nextcloud database passwords without asking and without showing them (the summary says "generated, never shown"); only the passwords a person uses are asked. `dominara db` is the way in.
- **Found by running it for real, fixed with tests:** (1) resetting the Nextcloud password the obvious way **broke Nextcloud**: its real runtime login is a different database user whose password it also keeps in `config.php`, and `occ` cannot be used to change that after the database already has the new password; (2) a "verify" over the loopback accepts any password; (3) `remove NAME --yes` stopped to ask a question nobody could answer; (4) test doubles that invented a user made bootstrap fail silently.

## 10h. W6, as built

`modules/*/next-steps.txt` (eight modules), `lib/nextsteps.sh`, `dominara next`.

- **Per module** a small text file with `TITLE`, `URL`, `WHY` and numbered `STEP` lines; the address and `{PORT_...}` settings are filled in.
- **Live ticks** where the server can tell: Jellyfin (`StartupWizardCompleted`), Immich (`isInitialized`), Nextcloud (`installed`), Grafana (health), Cockpit (the login page answers). Where it cannot (shared folders, the TV box, backups) the line says "I cannot check this one: tick it yourself": **nothing is guessed**.
- **`dominara next`** shows only installed modules, with the ticks brought up to date, writes `~/SERVER-NEXT-STEPS.txt` (plain text, no colour codes, no secrets), and shows a **QR code** for the first open step when `qrencode` is installed (otherwise it says how to get it). The end of every install shows the same list. An empty server is told to start with the wizard.
- **Not done:** the Tailscale step (with W2); the "what will you use to finish setup" question and the on-box browser option from the plan; a built-in QR encoder (the plan allowed `qrencode` or a tiny encoder; only `qrencode` is used, and its absence is explained); Nextcloud's check says "installed", not "the admin login works" (that needs the password, which is never kept).
- **Run for real:** against the live VM the list matched reality (Nextcloud done; Jellyfin and Immich waiting); after completing both first-run setups through their APIs the ticks flipped to done; the QR code rendered after installing `qrencode`.

## 10i. W7, as built (the installer and the release tooling)

`install.sh`, `scripts/make-release.sh`, `VERSION`.

- **`install.sh`** says what it will do first, then: checks it is not root and the system is supported (it warns, it does not refuse, on other systems); **asks GitHub which release is the latest on the Releases page** (or takes `--version`) and downloads that one release, never the moving `main`: GitHub's own archive of the tagged files, or, when the release carries `homeserver-<version>.tar.gz` and `SHA256SUMS` (made by `make-release.sh`), those, which it checks; checks against `--sha256` too if the person copied the checksum from the release page; always prints the checksum; unpacks into `~/homeserver-config`; links the command (`install-command.sh`); and starts the wizard, **giving it the keyboard back** (`< /dev/tty`) when the script arrived on a pipe. It needs only `bash`, `tar` and `wget` or `curl`.
- **It never touches what it did not make:** a folder without its `.release-version` marker (a git checkout, a person's own folder) is refused; an earlier release is moved aside to `<dest>.before-<version>-<time>`, and settings and data are not in it (they live under `~/.config` and `~/homeserver`).
- **`make-release.sh`** builds `homeserver-<version>.tar.gz`, `SHA256SUMS` and an `install.sh` pinned to `VERSION`, from the files git tracks. **It publishes nothing**: publishing is `gh release create ...`, which a person runs (the command is printed).
- **The one-liner** is `wget -O- https://raw.githubusercontent.com/<owner>/<repo>/main/install.sh | bash` (the script from `main`, which installs the latest *release*, not `main`'s code; `-q` is left off so a failure is visible), and the safer form is to download, read, then run. **Publishing a release on the Releases page is all it takes for the installer to pick it up.**
- **Run for real:** a real release was built on the test VM and installed with the true `wget -qO- ... | bash` pipeline over local HTTP; a tampered copy was refused with nothing unpacked.
- **Found by running it:** sourcing `/etc/os-release` (which defines `VERSION`) overwrote the installer's own variable, so the download address contained "26.04.1 LTS (Resolute Raccoon)"; it is now read in a sub-shell and the variable renamed. `-r /dev/tty` is true with no terminal, so the installer now tries to open it.
- **Not done:** publishing a release, a fresh-machine matrix on every supported setup, and the real trial with a person who has never used a terminal.

## 10j. W2, as built (remote access)

`scripts/setup-tailscale.sh`, the `remote` module, `_lc_remote_before` and `_lc_remote_after` in `lib/lifecycle.sh`, the wizard's explanation screen.

- **Install:** adds Tailscale's own package source and signing key (in `/etc/apt`), installs the package, starts it and **signs in with the person's phone** (`tailscale up --qr`: a link and a QR code). No key or password is typed or stored. It never turns on Funnel (public sharing), an exit node or subnet routing, and says so. It waits up to five minutes for the approval, then prints this computer's Tailscale name and address.
- **The wizard** shows a screen of its own first (what Tailscale is, what you need, what to know, what it is not), and the answer defaults to no.
- **Removal, in this order:** (1) refuse to go on if you are connected through Tailscale right now (`--allow-disconnect` overrides, with a warning); (2) `tailscale logout`, then `tailscale down`, so this machine's key stops working; (3) any service set to `EXPOSE_*=tailscale` goes back to the home network if the wizard set it, and is **reported, never edited**, if it is in the person's own file; (4) the generic system steps: stop the service, remove the package source and key, remove only packages the receipt proves were added; (5) **the person is told to delete the machine from their Tailscale admin page** (with its name and address), because logging out does not remove its entry; (6) the final check. A Tailscale that was already on the machine is signed out but its package stays unless `--remove-packages`.
- **Live check** for `dominara next`: done when Tailscale reports it is running.
- **Run for real (on the test VM):** the real installer added Tailscale's repository and key, installed `tailscale 1.106.5`, started the daemon and produced a genuine sign-in link, then waited for a phone; the real removal then took the package, source, key and service away and left no command.
- **Not verified, because it needs the owner's phone and Tailscale account:** the actual sign-in approval, `logout` and `down` against a signed-in machine, the hand-back of a service bound to a real Tailscale address, and the machine's entry disappearing from the admin page after the instructed deletion. The plan's test for this (section 7, decided) is: run `dominara add remote`, approve the link on the phone, check `dominara next`, then `dominara remove remote`, delete the machine on the admin page, and confirm it is gone.

## 11. How it is tested (VM only, as agreed)

- **Pseudo-terminal tests** (`tests/pty_run.py`, already in the repo) drive the wizard with scripted keystrokes and assert on the screens with the colour codes stripped.
- **Fixture tests** for the probe and the rules; no real hardware needed to test a decision.
- **The engine is already tested** (458 tests); W0 and W1 add module-selection and lifecycle tests to it, with stand-ins for Podman and `apt` for the logic and **real runs on the VM for the effects**.
- **Lifecycle scenarios, each run on a fresh or restored VM and recorded in the pull request:**

| # | Scenario | Proves |
| --- | --- | --- |
| 1 | clean machine, install one module alone (each of the nine, in turn) | a module brings only its own prerequisites |
| 2 | clean machine, install a typical set (media, photos, monitoring) | the full flow |
| 3 | the README-built stack (the VM as it is today): `status`, then adopt | adoption names every module and invents nothing |
| 4 | partial server (media only), then **add** photos and the admin console | add leaves the existing module's data, passwords and running state alone |
| 5 | **remove one module, keep its data**, then re-add it | nothing of the module is left except the data; the data is picked up again |
| 6 | **remove one module and delete its data** | typed confirmation; sizes shown; the data and the password files are gone; shared data is kept |
| 7 | remove a module that another module needs, and a module whose image another module shares | the dependency question; the shared image survives |
| 8 | **remove everything**, with and without data, and "also remove the wizard" | the machine ends as it began (packages, units, images, networks, receipts); packages that pre-existed remain |
| 9 | interrupt a removal half-way (kill the process), run it again | resumable and idempotent |
| 10 | a machine with something else on a wizard port, or a hand-edited unit | the clash is refused; the edit is kept and reported |
| 11 | Tailscale install and removal, including a service set to `EXPOSE_*=tailscale` | the ordered removal of section 8.4; nothing left bound |
| 12 | the database way in: `db shell`, `db dump`, then `db reset-password` followed by a restart of the service | the way in works without a password and from nowhere else; after a reset both env files and the database agree and the service still works; the database port is never published |

- **Not testable on a VM, so flagged openly:** real GPU decisions (HuC, AMD, NVIDIA), the TV box on a real screen, and Tailscale without the owner's sign-in. They are validated on the mini PC by its owner before a release, and the fixtures keep the decisions from regressing.

## 12. Risks and how they are handled

| Risk | Handling |
| --- | --- |
| "curl | bash" trust | pinned release and checksum, the two-step form shown first, the installer is small and readable, no root, nothing installed before the review screen |
| A beginner is left half-way (power cut, lost network) | state is saved after each step; running the wizard again continues; every step is idempotent (the engine already is) |
| The wizard becomes a second installer | it only writes settings and calls the tested engine; no install logic in `wizard.sh` |
| Scope growth (more services) | a module is a folder; the wizard needs no change to list a new one |
| Weak hardware chosen for heavy modules | the memory rules warn, set limits, or leave a module out, and say why |
| Tailscale makes "all networks" mean "the whole tailnet" too | the explanation screen says so; the wizard lists what has no login; the engine's `EXPOSE_*` values can keep Loki and Alloy on this machine only (already the default); **Prometheus and node-exporter use host networking and cannot yet be limited, so a follow-up is proposed (question 6)** |
| Removal deletes something the person wanted | keep-data is the default; deleting data needs the typed module name, shows sizes and folders, offers a copy first; only receipt-listed paths, never symlink targets or mount points; a dry-run and a report every time |
| Removing something the wizard did not create (an adopted server) | adoption marks receipts `inferred`; for anything it cannot prove it created it **asks**; pre-existing packages are never removed |
| A half-finished removal | each module's removal is an ordered, repeatable list of steps; the receipt is updated step by step; running it again continues |
| Tailscale removal cuts the person off, or leaves a stale machine in their account | the order in section 8.4: warn if connected through it, log out first, hand the exposed services back, then tell them to delete the machine on their admin page |
| The product is renamed later | one `brand.conf`; no new code hardcodes the name; old names are migrated separately, if at all |
| Terminal differences | everything has a plain fallback; a `--plain` mode; tested through a pseudo-terminal at several widths |

## 13. Decisions made, and what is still open

**Decided** (your answers on the lifecycle, built into section 8):

| | Decision |
| --- | --- |
| Removal and data | removal is offered **with or without the data of the service**; keep is the default; deleting needs a typed confirmation |
| Existing installs | **yes**: the wizard adopts servers set up the README way, with inferred receipts |
| Podman clean-up | yes: container, image and layer history, networks and volumes are removed, sharing respected; packages the wizard added are removed with `apt remove` |
| Tailscale | yes, a first-class tested lifecycle: logout, the exposure hand-back, the admin-page instruction |
| The command | yes: a permanent command, **named from a single brand setting** so it can become `dominara` later without touching the code |
| Remove everything vs some | the Remove menu asks first: **everything, or choose modules** |
| Database passwords | **generated** (they sit on a private Podman network, never typed); a supported way in for the wizard (`homeserver db ...`) so they can never lock anyone out; passwords a person uses are still typed |
| Testing Tailscale | a **phone sign-in** by the owner during the test; no key is handed over |
| "Image Backups" | **Immich photo backup**, and the **Podman images are pruned on removal** (section 8.4); the optional `backup` module (restic to a USB drive) stays a separate extra |

**Still open** (each with a recommendation; where I hear nothing I will take the recommendation):

1. **Supported systems.** *Recommended:* Ubuntu Server 26.04 on x86-64 first, anything else refused with a clear message; Debian and ARM later.
2. **Where it lives.** A public release tag on `stingrayzboy/homeserver`, `install.sh` from `raw.githubusercontent.com`; a shorter address (a domain or a redirect, and the future *dominara* name) later. *Recommended: the GitHub address first.*
3. **Interface.** Pure Bash, or `whiptail`/`dialog`? *Recommended: pure Bash.*
4. **People with one computer and no phone or tablet.** Say so plainly (plus the QR path), or offer an optional on-box browser later? *Recommended: say so plainly now; the on-box browser only as an explicit later module.*
5. **Google Drive replacement scope.** Nextcloud files, calendar and contacts, without office editing (Collabora, OnlyOffice). Fine?
6. **Tailscale and the two services with no login** (Prometheus, node-exporter). Say so on the screen and let the person leave monitoring off remote access now, and add a way to keep those two off the Tailscale interface (and an exposure value meaning "this home network only") as a follow-up to the settings system? *Recommended: yes to both.*
7. **The wizard's own settings layer** (section 8.5): a new layer between the defaults and the person's files, owned by the wizard, so removal never edits their files. *Recommended: yes.*
8. **Interrupting a removal.** Resume automatically the next time the wizard or `homeserver` runs, or only when asked? *Recommended: offer to resume at the start of the next run.*
9. **Name and tone.** "Home Server Wizard" with a house emoji and a friendly voice for now, to be re-skinned through `brand.conf`? Say if you want it plainer or more playful.

## 14. What happens next

Nothing is built until you answer the open questions in section 13 and approve the phases. The first pull request would be **W0 (modules and inventory)**: it
changes how `bootstrap.sh` installs, adds the receipts and adoption (read-only), and makes `drift.sh` and `check.sh` follow what is installed. It is also the
lowest risk: with no selection, every existing behaviour and all 458 tests stay as they are. **W1, the lifecycle engine, follows immediately**, so that
adding and removing are proven before any screen depends on them.
