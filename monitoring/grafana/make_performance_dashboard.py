#!/usr/bin/env python3
"""Builds dashboards/performance.json: one Task-Manager-style page for the whole home server.

    python3 monitoring/grafana/make_performance_dashboard.py

Layout: a row of resource tiles (CPU, memory, GPU, disk, network, temperature), a status strip,
then one section per resource with a big chart on the left and the details on the right.
Everything is plain PromQL over node-exporter, the SMART exporter and the GPU textfile.
"""
import json
import pathlib

# Fixed uids, set by provisioning/datasources/datasources.yml. A picker variable ("${ds}") would make an old bookmark or tab with a stale
# var-ds=<old id> in its URL turn every panel into "No data" (it happened when the data sources were recreated), and there is only one of each.
DS = {"type": "prometheus", "uid": "prometheus"}
_id = [0]


def nid():
    _id[0] += 1
    return _id[0]


def thr(*pairs):
    """thr((None,'green'),(60,'yellow'),(90,'red'))"""
    return {"mode": "absolute", "steps": [{"color": c, "value": v} for v, c in pairs]}


def tgt(expr, legend="", instant=False):
    return {"expr": expr, "legendFormat": legend, "instant": instant, "range": not instant, "datasource": DS}


def stable(expr):
    """The `instance` label of a scrape target can change (it did when prometheus.yml was replaced), which splits a metric's
    history in two and makes some queries fail with "many-to-one matching". Dropping `instance` makes the old and new series
    one. Totals over a range (increase, delta) are summed, everything else takes the max (the two overlap for ~5 minutes)."""
    agg = "sum" if expr.lstrip().startswith(("increase(", "delta(")) else "max"
    return f"{agg} without (instance) ({expr})"


def base(typ, title, x, y, w, h, targets, unit="short", desc="", defaults=None, options=None, overrides=None):
    if typ != "text" and targets and targets[0].get("datasource") == DS:
        targets = [dict(t, expr=stable(t["expr"])) for t in targets]
    d = {"unit": unit}
    d.update(defaults or {})
    return {
        "id": nid(), "type": typ, "title": title, "description": desc,
        "gridPos": {"x": x, "y": y, "w": w, "h": h}, "datasource": DS,
        "targets": [dict(t, refId=chr(65 + i)) for i, t in enumerate(targets)],
        "fieldConfig": {"defaults": d, "overrides": overrides or []},
        "options": options or {},
    }


def row(title, y):
    return {"id": nid(), "type": "row", "title": title, "collapsed": False, "gridPos": {"x": 0, "y": y, "w": 24, "h": 1}, "panels": []}


def color(c):
    return {"color": {"mode": "fixed", "fixedColor": c}}


def ts(title, x, y, w, h, targets, unit="short", desc="", c=None, stack=False, mn=0, mx=None, overrides=None, fill=18):
    custom = {"lineWidth": 1.5, "fillOpacity": fill, "gradientMode": "opacity", "showPoints": "never", "spanNulls": True,
              "stacking": {"mode": "normal" if stack else "none", "group": "A"}}
    defaults = {"custom": custom, "min": mn}
    if mx is not None:
        defaults["max"] = mx
    if c:
        defaults.update(color(c))
    opts = {"legend": {"displayMode": "list", "placement": "bottom", "showLegend": True},
            "tooltip": {"mode": "multi", "sort": "desc"}}
    return base("timeseries", title, x, y, w, h, targets, unit, desc, defaults, opts, overrides)


def stat(title, x, y, w, h, targets, unit="short", desc="", c=None, steps=None, spark=True, mx=None, mn=None, mode="value",
         bg=False, text="auto", decimals=None, overrides=None, name_mode="auto"):
    defaults = {}
    if c:
        defaults.update(color(c))
    if steps:
        defaults["thresholds"] = steps
        defaults["color"] = {"mode": "thresholds"}
    if mx is not None:
        defaults["max"] = mx
    if mn is not None:
        defaults["min"] = mn
    if decimals is not None:
        defaults["decimals"] = decimals
    opts = {"graphMode": "area" if spark else "none", "colorMode": "background" if bg else "value", "textMode": text,
            "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}, "justifyMode": "auto",
            "orientation": "auto", "wideLayout": True}
    return base("stat", title, x, y, w, h, targets, unit, desc, defaults, opts, overrides)


def gauge(title, x, y, w, h, targets, unit="percent", desc="", steps=None, mx=100):
    defaults = {"min": 0, "max": mx, "thresholds": steps or thr((None, "green"), (60, "yellow"), (90, "red")),
                "color": {"mode": "thresholds"}}
    opts = {"reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}, "showThresholdMarkers": True}
    return base("gauge", title, x, y, w, h, targets, unit, desc, defaults, opts)


def bars(title, x, y, w, h, targets, unit="percent", desc="", steps=None, mx=100):
    defaults = {"min": 0, "max": mx, "thresholds": steps or thr((None, "green"), (60, "yellow"), (90, "red")),
                "color": {"mode": "thresholds"}}
    opts = {"displayMode": "lcd", "orientation": "horizontal", "valueMode": "color", "showUnfilled": True,
            "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}}
    return base("bargauge", title, x, y, w, h, targets, unit, desc, defaults, opts)


def text(title, x, y, w, h, md):
    p = base("text", title, x, y, w, h, [], "short", "", None, {"mode": "markdown", "content": md})
    p.pop("targets")
    return p


# ---- queries -----------------------------------------------------------------------------------
R = "$__rate_interval"
CPU = f'100 * (1 - avg(rate(node_cpu_seconds_total{{mode="idle"}}[{R}])))'
MEM_USED = "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)"
GPU = "clamp(100 * (1 - rate(homeserver_gpu_rc6_seconds_total[1m])), 0, 100)"
DISK_BUSY = f'100 * rate(node_disk_io_time_seconds_total{{device="$disk"}}[{R}])'
NET_RX = f'rate(node_network_receive_bytes_total{{device="$nic"}}[{R}])'
NET_TX = f'rate(node_network_transmit_bytes_total{{device="$nic"}}[{R}])'
HOT = 'max(node_hwmon_temp_celsius{chip="platform_coretemp_0"})'
ROOT_AVAIL = 'node_filesystem_avail_bytes{mountpoint="/"}'
ROOT_SIZE = 'node_filesystem_size_bytes{mountpoint="/"}'
SMART = 'smartctl_device_attribute{attribute_value_type="raw",attribute_name="%s"}'

P = []
ok_steps = thr((None, "green"), (60, "yellow"), (85, "red"))
# Bands follow this CPU's own limits (high 94, critical 100) and its history: idle ~50, 95% of the time under 61.
temp_steps = thr((None, "green"), (70, "yellow"), (85, "orange"), (94, "red"))

# ---- 1. resource tiles (like the left column of Task Manager) -----------------------------------
y = 0
P += [
    stat("CPU", 0, y, 4, 5, [tgt(CPU)], "percent", "Busy share of all 6 logical cores.", "blue", ok_steps, mn=0, mx=100, decimals=0),
    stat("Memory", 4, y, 4, 5, [tgt(MEM_USED)], "percent", "Memory in use by programs. Cache is counted as free.", "purple", ok_steps, mn=0, mx=100, decimals=0),
    stat("GPU", 8, y, 4, 5, [tgt(GPU)], "percent", "Intel graphics busy time. Hardware transcoding shows here.", "green", ok_steps, mn=0, mx=100, decimals=0),
    stat("Disk", 12, y, 4, 5, [tgt(DISK_BUSY)], "percent", "How much of the time the disk was busy with requests.", "orange", ok_steps, mn=0, mx=100, decimals=0),
    stat("Network", 16, y, 4, 5, [tgt(NET_RX, "↓ in"), tgt(NET_TX, "↑ out")], "binBps", "Wired network traffic in and out.", "teal",
         text="value_and_name"),
    stat("Hottest core", 20, y, 4, 5, [tgt(HOT)], "celsius", "Hottest CPU core. This chip's own limits: high 94 °C, critical 100 °C.", None, temp_steps, mn=0, mx=100, decimals=0),
]

# ---- 2. status strip ---------------------------------------------------------------------------
y = 5
P += [
    stat("Uptime", 0, y, 4, 4, [tgt("node_time_seconds - node_boot_time_seconds")], "s", "Time since the last boot.", "text", spark=False, decimals=1),
    stat("Load per core", 4, y, 4, 4, [tgt('node_load1 / scalar(count(count by (cpu) (node_cpu_seconds_total)))')], "short",
         "Run queue per core. Under 1 is comfortable, over 1 means work is waiting.", None, thr((None, "green"), (0.7, "yellow"), (1, "red")), decimals=2),
    stat("Disk space free", 8, y, 4, 4, [tgt(f"100 * {ROOT_AVAIL} / {ROOT_SIZE}")], "percent", "Free space on the system disk.", None,
         thr((None, "red"), (15, "yellow"), (30, "green")), spark=False, decimals=0),
    stat("SSD health", 12, y, 4, 4, [tgt("smartctl_device_smart_status")], "none", "The drive's own pass/fail verdict.", None,
         thr((None, "red"), (1, "green")), spark=False, bg=True,
         overrides=[{"matcher": {"id": "byName", "options": "Value"}, "properties": [
             {"id": "mappings", "value": [{"type": "value", "options": {"1": {"text": "PASSED", "color": "green"}, "0": {"text": "FAILING", "color": "red"}}}]}]}]),
    stat("SSD life left", 16, y, 4, 4, [tgt(SMART.replace("raw", "value") % "Percent_Lifetime_Remain")], "percent",
         "The drive's wear gauge. It counts down as the flash is written.", None, thr((None, "red"), (20, "yellow"), (50, "green")), spark=False, decimals=0),
    stat("Targets up", 20, y, 4, 4, [tgt("sum(up) / count(up) * 100")], "percent", "Monitoring sources answering. Under 100% means an exporter is down.", None,
         thr((None, "red"), (100, "green")), spark=False, decimals=0),
]

# ---- 3. CPU ------------------------------------------------------------------------------------
y = 9
P.append(row("🧠 CPU", y))
P += [
    ts("CPU use by kind of work", 0, y + 1, 12, 9, [
        tgt(f'100 * avg by (mode) (rate(node_cpu_seconds_total{{mode=~"user|system|iowait|nice|irq|softirq|steal"}}[{R}]))', "{{mode}}")],
       "percent", "user = programs, system = the kernel, iowait = waiting on the disk.", stack=True, mx=100),
    bars("Each core", 12, y + 1, 6, 9, [tgt(f'100 * (1 - avg by (cpu) (rate(node_cpu_seconds_total{{mode="idle"}}[{R}])))', "core {{cpu}}")],
         desc="An uneven bar means one busy thread, not a busy machine. Same reading as the CPU tile, split by core."),
    stat("Load average", 18, y + 1, 6, 3, [tgt("node_load1", "1 min"), tgt("node_load5", "5 min"), tgt("node_load15", "15 min")], "short",
         "Run queue length. This CPU has 6 logical cores.", "blue", text="value_and_name", spark=False, decimals=2),
    stat("Clock speed", 18, y + 4, 6, 3, [tgt("avg(node_cpu_scaling_frequency_hertz)")], "hertz", "Average core clock right now.", "blue", spark=False, decimals=2),
    stat("Processes", 18, y + 7, 6, 3, [tgt("node_procs_running", "running"), tgt("node_procs_blocked", "blocked")], "short",
         "Runnable and blocked (waiting on I/O) processes.", "blue", text="value_and_name", spark=False),
]

# ---- 4. memory ---------------------------------------------------------------------------------
y = 20
P.append(row("🧮 Memory", y))
P += [
    ts("Memory breakdown", 0, y + 1, 12, 8, [
        tgt("node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes", "in use"),
        tgt("node_memory_MemAvailable_bytes - node_memory_MemFree_bytes", "cache (reclaimable)"),
        tgt("node_memory_MemFree_bytes", "free")],
       "bytes", "Cache is memory the system borrows for speed and gives back when programs need it.", stack=True, fill=35,
       overrides=[{"matcher": {"id": "byName", "options": n}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": c}}]}
                  for n, c in (("in use", "purple"), ("cache (reclaimable)", "blue"), ("free", "dark-green"))]),
    stat("Available", 12, y + 1, 6, 4, [tgt("node_memory_MemAvailable_bytes")], "bytes", "Memory a program could use right now.", "purple"),
    gauge("Swap used", 12, y + 5, 6, 4, [tgt("100 * (1 - node_memory_SwapFree_bytes / node_memory_SwapTotal_bytes)")], "percent",
          "Swap use above a few percent for long means the box is short of RAM.", thr((None, "green"), (10, "yellow"), (40, "red"))),
    ts("Stalls: time spent waiting", 18, y + 1, 6, 8, [
        tgt(f"100 * rate(node_pressure_cpu_waiting_seconds_total[{R}])", "cpu"),
        tgt(f"100 * rate(node_pressure_memory_waiting_seconds_total[{R}])", "memory"),
        tgt(f"100 * rate(node_pressure_io_waiting_seconds_total[{R}])", "disk")],
       "percent", "Share of time some work was stuck waiting for that resource (kernel pressure stall info). Early warning before things feel slow."),
]

# ---- 5. GPU ------------------------------------------------------------------------------------
y = 30
P.append(row("🎞️ GPU (Intel UHD 630)", y))
P += [
    ts("Who is doing the work?", 0, y + 1, 16, 8, [tgt(GPU, "GPU busy"), tgt(CPU, "CPU busy")], "percent",
       "During a transcode with hardware acceleration on, GPU busy rises and CPU stays low. If a stream plays and only the CPU climbs, hardware transcoding is off.",
       mx=100, overrides=[
           {"matcher": {"id": "byName", "options": "GPU busy"}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": "green"}}]},
           {"matcher": {"id": "byName", "options": "CPU busy"}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": "blue"}}]}]),
    ts("GPU clock", 16, y + 1, 8, 8, [tgt('homeserver_gpu_frequency_mhz{kind="actual"}', "actual"), tgt('homeserver_gpu_frequency_mhz{kind="max"}', "max")],
       "none", "MHz. Actual reads 0 while the GPU sleeps.", "green"),
]

# ---- 6. disk -----------------------------------------------------------------------------------
y = 40
P.append(row("💽 Disk", y))
P += [
    ts("Active time", 0, y + 1, 8, 8, [tgt(DISK_BUSY, "$disk busy")], "percent", "100% means the disk never had a free moment.", "orange", mx=100),
    ts("Throughput", 8, y + 1, 8, 8, [
        tgt(f'rate(node_disk_read_bytes_total{{device="$disk"}}[{R}])', "read"),
        tgt(f'rate(node_disk_written_bytes_total{{device="$disk"}}[{R}])', "write")], "binBps", "Bytes moved per second."),
    ts("Response time", 16, y + 1, 8, 8, [
        tgt(f'1000 * rate(node_disk_read_time_seconds_total{{device="$disk"}}[{R}]) / rate(node_disk_reads_completed_total{{device="$disk"}}[{R}])', "read"),
        tgt(f'1000 * rate(node_disk_write_time_seconds_total{{device="$disk"}}[{R}]) / rate(node_disk_writes_completed_total{{device="$disk"}}[{R}])', "write")],
       "ms", "Average time to complete one request. A healthy SSD stays under a few ms."),
    bars("Space used", 0, y + 9, 8, 6, [tgt(f'100 * (1 - node_filesystem_avail_bytes{{fstype=~"ext4|vfat"}} / node_filesystem_size_bytes{{fstype=~"ext4|vfat"}})', "{{mountpoint}}", True)],
         desc="Each real filesystem."),
    stat("Free space change", 8, y + 9, 4, 6, [tgt(f"delta({ROOT_AVAIL}[$__range])")], "bytes",
         "How much the free space on the system disk grew (+) or shrank (-) over the time range above. A straight-line forecast is not shown: one big copy would make it lie.",
         None, thr((None, "orange"), (-1, "text"), (0, "green")), spark=False),
    stat("SSD temperature", 12, y + 9, 4, 6, [tgt('smartctl_device_temperature{temperature_type="current"}')], "celsius", "From the drive.", None,
         thr((None, "green"), (50, "yellow"), (60, "red")), decimals=0),
    stat("Wear and error counters", 16, y + 9, 8, 6, [
        tgt(SMART % "Reallocate_NAND_Blk_Cnt", "bad blocks moved"),
        tgt(SMART % "Offline_Uncorrectable", "uncorrectable"),
        tgt(SMART % "UDMA_CRC_Error_Count", "cable errors"),
        tgt(SMART % "Reported_Uncorrect", "reported errors"),
        tgt(SMART % "Current_Pending_ECC_Cnt", "pending"),
        tgt(SMART % "Unexpect_Power_Loss_Ct", "power losses")], "short",
         "Lifetime counts since the drive was made. Red = a non-zero bad-block or uncorrectable count. Yellow = cable errors, which are old history unless the number grows. Blue = times the drive lost power without a clean shutdown.",
         None, thr((None, "green"), (1, "red")), spark=False, text="value_and_name", bg=True,
         overrides=[
             {"matcher": {"id": "byName", "options": "power losses"}, "properties": [
                 {"id": "thresholds", "value": thr((None, "green"), (1, "blue"))}]},
             {"matcher": {"id": "byName", "options": "cable errors"}, "properties": [
                 {"id": "thresholds", "value": thr((None, "green"), (1, "yellow"))}]}]),
]

# ---- 7. network --------------------------------------------------------------------------------
y = 56
P.append(row("🌐 Network", y))
P += [
    ts("Wired traffic ($nic)", 0, y + 1, 12, 8, [tgt(NET_RX, "↓ in"), tgt(NET_TX, "↑ out")], "binBps", "Download above the line, upload below.", "teal",
       overrides=[{"matcher": {"id": "byName", "options": "↑ out"}, "properties": [
           {"id": "custom.transform", "value": "negative-Y"}, {"id": "color", "value": {"mode": "fixed", "fixedColor": "orange"}}]}]),
    ts("Tailscale", 12, y + 1, 6, 8, [tgt(f'rate(node_network_receive_bytes_total{{device="tailscale0"}}[{R}])', "↓ in"),
                                      tgt(f'rate(node_network_transmit_bytes_total{{device="tailscale0"}}[{R}])', "↑ out")],
       "binBps", "Traffic through the private network (remote access).", "green",
       overrides=[{"matcher": {"id": "byName", "options": "↑ out"}, "properties": [{"id": "custom.transform", "value": "negative-Y"}]}]),
    stat("Moved in this period", 18, y + 1, 6, 4, [tgt(f'increase(node_network_receive_bytes_total{{device="$nic"}}[$__range])', "↓ in"),
                                                    tgt(f'increase(node_network_transmit_bytes_total{{device="$nic"}}[$__range])', "↑ out")],
         "bytes", "Total over the time range selected above.", "teal", spark=False, text="value_and_name"),
    stat("Errors and drops", 18, y + 5, 6, 4, [
        tgt(f'sum(rate(node_network_receive_errs_total{{device="$nic"}}[{R}]) + rate(node_network_receive_drop_total{{device="$nic"}}[{R}]) + rate(node_network_transmit_errs_total{{device="$nic"}}[{R}]) + rate(node_network_transmit_drop_total{{device="$nic"}}[{R}]))')],
         "pps", "Should sit at 0. Anything else points at the cable or the switch.", None, thr((None, "green"), (0.001, "red")), decimals=2),
]

# ---- 8. temperatures ---------------------------------------------------------------------------
y = 66
P.append(row("🌡️ Temperatures", y))
P += [
    ts("CPU cores", 0, y + 1, 14, 8, [tgt('node_hwmon_temp_celsius{chip="platform_coretemp_0"}', "{{sensor}}")], "celsius",
       "Each line is one core sensor. The chip throttles at 100 °C.", mn=20, mx=105, fill=0),
    ts("Case, board and SSD", 14, y + 1, 10, 8, [
        tgt('node_hwmon_temp_celsius{chip=~"thermal_thermal_zone0|pci0000:00_0000:00:1d.0_0000:03:00.0|platform_pch_cannonlake"}', "{{chip}}"),
        tgt('smartctl_device_temperature{temperature_type="current"}', "SSD")], "celsius", "Cooler parts, for comparison.", mn=20, fill=0),
]

P += [
    ts("CPU thermal throttling", 0, y + 9, 12, 6, [
        tgt(f'100 * rate(homeserver_cpu_throttle_seconds_total{{scope="package"}}[{R}])', "share of time slowed by heat")], "percent",
       "How much of the time the CPU slowed itself down because it was too hot (kernel counter, per package). Near 0 means heat is not costing speed.",
       "red", fill=25),
    stat("Slowed by heat in this period", 12, y + 9, 6, 6, [
        tgt('increase(homeserver_cpu_throttle_seconds_total{scope="package"}[$__range])', "time")], "s",
         "Total seconds the CPU spent throttled over the range above.", None, thr((None, "green"), (1, "yellow"), (60, "red")), spark=False, decimals=1),
    stat("Throttle events in this period", 18, y + 9, 6, 6, [
        tgt('increase(homeserver_cpu_throttle_events_total{scope="package"}[$__range])', "events")], "none",
         "How many separate times it happened. Many short events are normal for a small, hot case.", None, thr((None, "green"), (100, "yellow"), (5000, "red")), spark=False, decimals=0),
]

# ---- 8b. backup ------------------------------------------------------------------------------
# Written by backup/backup.sh and backup/verify.sh into node-exporter's textfile folder (see docs/RUNBOOK.md).
def mapped(panel, mapping):
    panel["fieldConfig"]["defaults"]["mappings"] = [{"type": "value", "options": {str(k): {"text": t, "color": c, "index": i}
                                                                                   for i, (k, (t, c)) in enumerate(mapping.items())}}]
    return panel


y = 82
P.append(row("💾 Backup (optional: shows \"Not set up\" until you run scripts/setup-backup.sh)", y))
P += [
    stat("Last good backup", 0, y + 1, 4, 5, [tgt("time() - homeserver_backup_last_success_timestamp_seconds", "age")], "s",
         "How long ago a backup finished with no problems. It runs nightly at 03:30: green under 26 hours, red after 2 days.", None,
         thr((None, "green"), (93600, "yellow"), (172800, "red")), spark=False, bg=True, decimals=0),
    mapped(stat("Last run", 4, y + 1, 4, 5, [tgt("homeserver_backup_last_run_status", "status", True)], "none",
                "How the most recent run ended. Warnings (unreadable files) count as a failed backup.", None,
                thr((None, "green"), (1, "red")), spark=False, bg=True, text="value"),
           {0: ("OK", "green"), 1: ("FAILED", "red"), 2: ("WARNINGS", "red")}),
    mapped(stat("Restore test", 8, y + 1, 4, 5, [tgt("homeserver_backup_verify_status", "status", True)], "none",
                "Weekly (Sunday 05:30): checks the stored data, restores the database dumps and a random sample of files, and compares them with the live copies.",
                None, thr((None, "green"), (1, "red")), spark=False, bg=True, text="value"),
           {0: ("PASSED", "green"), 1: ("FAILED", "red")}),
    stat("Restore test age", 12, y + 1, 4, 5, [tgt("time() - homeserver_backup_verify_timestamp_seconds", "age")], "s",
         "How long ago the restore test last ran. Should never pass 8 days.", None,
         thr((None, "green"), (691200, "yellow"), (1209600, "red")), spark=False, bg=True, decimals=0),
    mapped(stat("USB drive", 16, y + 1, 4, 5, [tgt("homeserver_backup_drive_mounted", "mounted", True)], "none",
                "Is the backup drive plugged in and mounted?", None, thr((None, "red"), (1, "green")), spark=False, bg=True, text="value"),
           {0: ("MISSING", "red"), 1: ("Connected", "green")}),
    stat("Free on the drive", 20, y + 1, 4, 5, [tgt("homeserver_backup_drive_free_bytes", "free")], "bytes",
         "Space left on the backup drive.", None, thr((None, "red"), (53687091200, "yellow"), (107374182400, "green")), spark=False),
    ts("Backup size and free space", 0, y + 6, 12, 6, [tgt("homeserver_backup_repo_bytes", "backup size"),
                                                         tgt("homeserver_backup_drive_free_bytes", "free on the drive")], "bytes",
       "Both lines should move slowly. A sudden jump in backup size means a lot of new data (or something duplicated).", fill=10),
    ts("How long each backup takes", 12, y + 6, 12, 6, [tgt("homeserver_backup_duration_seconds", "seconds")], "s",
       "The first backup is slow; later ones only read what changed.", "blue", fill=10),
]
# The backup is optional (scripts/setup-backup.sh). Without one these panels say so instead of looking broken.
for _p in P:
    if _p["gridPos"]["y"] > y and _p["gridPos"]["y"] < y + 12 and _p["type"] != "row":
        _p["fieldConfig"]["defaults"]["noValue"] = "Not set up"

# ---- 9. monitoring health ----------------------------------------------------------------------
y = 95
P.append(row("🩺 Is the monitoring itself OK?", y))
P += [
    stat("Sources", 0, y + 1, 8, 6, [tgt("up", "{{job}}", True)], "none", "1 = answering.", None, thr((None, "red"), (1, "green")), spark=False,
         bg=True, text="value_and_name"),
    ts("Series and scrape time", 8, y + 1, 8, 6, [tgt("prometheus_tsdb_head_series", "series stored"),
                                                  tgt('scrape_duration_seconds{job="node"} * 1000', "node scrape (ms)")], "short",
       "A sudden jump in series means a label is exploding.", fill=0),
    text("Not visible yet", 16, y + 1, 8, 6,
         "**Gaps this page cannot show**\n\n"
         "- Per-container CPU and memory (no container exporter yet)\n"
         "- Whether Jellyfin, Immich and Nextcloud answer web requests (no endpoint checks)\n"
         "- Alerts: nothing notifies you when a number turns red\n"
         "- A second copy away from the house (the USB drive is one copy, in the same building)"),
]

dash = {
    "title": "Home Server – Performance", "uid": "hs-performance", "schemaVersion": 39, "version": 1, "refresh": "30s",
    "time": {"from": "now-6h", "to": "now"}, "tags": ["homeserver", "overview"], "graphTooltip": 1, "timezone": "browser",
    "description": "Task-Manager-style overview: CPU, memory, GPU, disk, network and temperatures in one page.",
    "links": [{"type": "link", "title": "Deep dive: Node Exporter Full", "url": "/d/rYdddlPWk", "icon": "external link", "targetBlank": False, "asDropdown": False},
              {"type": "link", "title": "Logs", "url": "/d/hs-logs", "icon": "doc", "targetBlank": False, "asDropdown": False}],
    "templating": {"list": [
        {"name": "disk", "type": "query", "label": "Disk", "datasource": DS, "query": {"query": "label_values(node_disk_io_time_seconds_total, device)", "refId": "d"},
         "regex": "/^(?:sd[a-z]+|nvme[0-9]+n[0-9]+|vd[a-z]+)$/", "refresh": 2, "sort": 1, "current": {}},
        {"name": "nic", "type": "query", "label": "Network", "datasource": DS, "query": {"query": "label_values(node_network_receive_bytes_total, device)", "refId": "n"},
         "regex": "/^(?:en|eth|wl).*/", "refresh": 2, "sort": 1, "current": {}},
    ]},
    "panels": P,
}

OUT = pathlib.Path(__file__).parent / "dashboards"
(OUT / "performance.json").write_text(json.dumps(dash, indent=2) + "\n")
print(f"wrote performance.json with {len(P)} panels")

# =================================================================================================
# Logs dashboard (Loki). Everything comes from the systemd journal, which holds every container's output.
# =================================================================================================
LDS = {"type": "loki", "uid": "loki"}
L = []
JOURNAL = '{job="journal"}'
LEVEL_ERR = '| detected_level=~"error|critical|fatal"'
ERR_WORDS = '|~ "(?i)(error|fail|denied|panic|fatal|timeout|refused)"'


def ltgt(expr, legend="", instant=False, typ=None):
    return {"expr": expr, "legendFormat": legend, "queryType": "instant" if instant else "range", "datasource": LDS,
            "instant": instant, "range": not instant}


def retarget(p):
    p["datasource"] = LDS
    for t in p.get("targets", []):
        t["datasource"] = LDS
    return p


def logs_panel(title, x, y, w, h, expr, desc="", wrap=False):
    p = base("logs", title, x, y, w, h, [ltgt(expr)], "short", desc, None,
             {"showTime": True, "showLabels": False, "showCommonLabels": False, "wrapLogMessage": wrap, "prettifyLogMessage": False,
              "enableLogDetails": True, "dedupStrategy": "none", "sortOrder": "Descending"})
    return retarget(p)


y = 0
L += [retarget(p) for p in [
    stat("Log lines per minute", 0, y, 4, 5, [ltgt(f"sum(count_over_time({JOURNAL}[1m]))")], "short", "Everything the machine writes to its journal.", "blue", decimals=0),
    stat("Errors in this period", 4, y, 4, 5, [ltgt(f"sum(count_over_time({JOURNAL} {LEVEL_ERR} [$__range]))", "", True)], "short",
         "Lines Loki classed as error, critical or fatal. A container writing to stderr is not an error by itself.", None,
         thr((None, "green"), (1, "yellow"), (100, "red")), spark=False, decimals=0),
    stat("Warnings in this period", 8, y, 4, 5, [ltgt(f'sum(count_over_time({JOURNAL} | detected_level=~"warn|warning" [$__range]))', "", True)], "short",
         "Worth a glance, not an alarm.", None, thr((None, "green"), (1, "yellow"), (500, "orange")), spark=False, decimals=0),
    stat("Failed SSH logins", 12, y, 4, 5, [ltgt('sum(count_over_time({unit="ssh.service"} |~ "Failed password|Invalid user|authentication failure" [$__range]))', "", True)],
         "short", "Password guesses against the server. The server is not exposed to the internet, so this should be 0.", None,
         thr((None, "green"), (1, "yellow"), (20, "red")), spark=False, decimals=0),
    stat("Kernel trouble", 16, y, 4, 5, [ltgt('sum(count_over_time({unit="kernel"} |~ "(?i)out of memory|oom-kill|i/o error|ext4-fs error|thermal|machine check|segfault" [$__range]))', "", True)],
         "short", "Out-of-memory kills, disk I/O errors, thermal events, crashes.", None, thr((None, "green"), (1, "red")), spark=False, decimals=0),
    stat("Service failures", 20, y, 4, 5, [ltgt('sum(count_over_time({unit=~"init.scope|user@[0-9]+.service"} |~ "Failed to start|start-limit-hit|Scheduled restart job|Failed with result .(timeout|signal|core-dump|oom-kill|watchdog|resources)." [$__range]))', "", True)],
         "short", "Restart loops, start failures, timeouts and kills. A normal restart does not count: a stopping container always exits with a non-zero code.", None, thr((None, "green"), (1, "red")), spark=False, decimals=0),
]]
y = 5
L.append(row("📈 Volume", y))
L += [retarget(p) for p in [
    ts("Log lines by source", 0, y + 1, 12, 8, [ltgt(f"topk(8, sum by (unit) (count_over_time({JOURNAL}[$__auto])))", "{{unit}}")], "short",
       "The eight chattiest sources. A sudden jump from one is usually the first sign of a problem.", stack=True, fill=40),
    ts("Errors by source", 12, y + 1, 12, 8, [ltgt(f"sum by (unit) (count_over_time({JOURNAL} {LEVEL_ERR} [$__auto]))", "{{unit}}")], "short",
       "Only lines classed as error or worse.", stack=True, fill=40),
]]
y = 15
L.append(row("🔎 Search the logs", y))
L += [logs_panel("Live logs (use the filters at the top)", 0, y + 1, 24, 14, f'{{job="journal", unit=~"$unit"}} |~ "(?i)$search"',
                 "Pick sources with the Source box and type words in Search. Click a line to see all its labels.")]
y = 30
L.append(row("🧯 Problems", y))
L += [logs_panel("Errors and failures, all sources", 0, y + 1, 12, 11, f"{JOURNAL} {LEVEL_ERR}", "Everything classed error or worse."),
      logs_panel("Service starts, stops and failures", 12, y + 1, 12, 11, '{unit=~"init.scope|user@[0-9]+.service"} |~ "Started|Stopped|Failed|Main process exited|Reached target" !~ "[.]scope"',
                 "From systemd itself (the system and the user manager), without the one-line sessions and Podman scopes every ssh login creates.")]
y = 43
L.append(row("🛡️ Security and hardware", y))
L += [logs_panel("SSH sign-ins", 0, y + 1, 12, 9, '{unit="ssh.service"} |~ "Accepted|Failed|Invalid user|Connection closed by authenticating"', "Who logged in, and who tried to."),
      logs_panel("Kernel: disk, memory, heat", 12, y + 1, 12, 9, '{unit="kernel"} |~ "(?i)error|fail|thermal|throttl|oom|i/o|usb|link is"', "Hardware-level events."),
      logs_panel("Updates", 0, y + 10, 12, 8, '{job="journal"} |~ "(?i)unattended-upgrade|apt-daily|Daily apt"', "Automatic security updates."),
      logs_panel("Drive health (smartd and exporter)", 12, y + 10, 12, 8, '{unit=~"smartd.*|smartmontools.*|smartctl-exporter"}', "The SSD's own self-tests and the exporter reading it.")]

logs = {
    "title": "Home Server – Logs", "uid": "hs-logs", "schemaVersion": 39, "version": 1, "refresh": "30s",
    "time": {"from": "now-3h", "to": "now"}, "tags": ["homeserver", "logs"], "graphTooltip": 1, "timezone": "browser",
    "description": "Everything the home server writes to its journal, in Loki: search, errors, security and hardware events.",
    "links": [{"type": "link", "title": "Performance", "url": "/d/hs-performance", "icon": "dashboard", "targetBlank": False, "asDropdown": False}],
    "templating": {"list": [
        {"name": "unit", "type": "query", "label": "Source", "datasource": LDS, "query": {"label": "unit", "stream": '{job="journal"}', "type": 1, "refId": "u"},
         "refresh": 2, "sort": 1, "multi": True, "includeAll": True, "allValue": ".+", "current": {"text": "All", "value": "$__all"}},
        {"name": "search", "type": "textbox", "label": "Search", "query": "", "current": {"text": "", "value": ""}},
    ]},
    "panels": L,
}
(OUT / "logs.json").write_text(json.dumps(logs, indent=2) + "\n")
print(f"wrote logs.json with {len(L)} panels")
