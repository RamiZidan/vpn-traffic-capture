# VPN Capture

Automated VPN traffic capture and session tracking for Linux. Auto-detects the VPN interface across `tun*`, `tap*`, and `ppp*` devices, captures packets, and logs connection session start/end times with daily totals.

## Overview

Three scripts work together:

| Script | Installed to | Purpose |
|--------|-------------|---------|
| `vpn-capture.sh` | `/usr/bin/vpn-capture` | Captures packets on the VPN interface via `tcpdump`, organized into daily directories |
| `vpn-session-tracker.sh` | `/usr/bin/vpn-session-tracker` | Tracks VPN connection sessions (start/end) and computes daily connected time |
| `install-vpn-capture.sh` | — (run once) | Interactive installer: prompts for parameters, deploys scripts, sets up root crontab |

### vpn-capture.sh

- Auto-detects the VPN interface by scanning all `tun*`, `tap*`, `ppp*` interfaces
- Falls back to the configured `VPN_INTERFACE` if set
- Detection logic:
  - Interface has a route with a gateway (`via`)
  - Gateway is an internal `10.*` IP → match (no DNS needed)
  - Gateway's reverse DNS hostname contains the keyword (e.g. `domain`) → match
- Starts `tcpdump` on the matched interface, writing `.pcapng` files into `<output_dir>/<date>/`
- Prevents duplicate runs via a PID file

### vpn-session-tracker.sh

- Auto-detects VPN status using the same interface detection logic
- Records session start/end in `sessions.csv` (format: `start_time,end_time`)
- Handles edge cases:
  - **Device shutdown**: closes open session at last-seen timestamp
  - **Connection gap > 3 minutes**: closes previous session, opens a new one
- Automatically computes **total daily connected time** for the previous day and writes it to `<output_dir>/<date>/total_time`
- **Retention**: removes day directories older than `RETENTION_DAYS` (set during install)

### install-vpn-capture.sh

- Prompts for all configurable parameters
- Writes config to `/etc/vpn-capture.conf`
- Copies scripts to `/usr/bin/`
- Backs up root's crontab before modifying
- Adds both scripts to root's crontab

## Requirements

- Linux with `ip`, `tcpdump`, `date` (GNU coreutils)
- Root access (for `tcpdump` and interface inspection)
- Optional: `nslookup` or `dig` for hostname-based VPN detection

## Installation

```bash
git clone <repo-url> vpn-capture
cd vpn-capture
sudo ./install-vpn-capture.sh
```

The installer will prompt for:

| Parameter | Default | Description |
|-----------|---------|-------------|
| VPN interface | auto-detect | Specific interface or leave empty to auto-detect across tun/tap/ppp |
| VPN hostname keyword | `domain` | Substring to match in gateway's reverse DNS (skipped for `10.*` IPs) |
| Capture output directory | `/home/user/domain-vpn-pcap` | Base directory for captures and session data |
| Retention days | `30` | Number of days to keep; older day directories are deleted |
| Crontab schedule | `* * * * *` | Cron schedule (default: every minute) |

## Configuration

Config is stored in `/etc/vpn-capture.conf` (root-only, `chmod 600`):

```bash
VPN_INTERFACE=""
VPN_HOSTNAME_KEYWORD="domain"
PCAP_BASE="/home/user/domain-vpn-pcap"
RETENTION_DAYS="30"
```

- `VPN_INTERFACE` empty or unset = auto-detect
- Both scripts source this file on every run. If it's missing, the scripts exit with an error.

## Auto-Detection

When `VPN_INTERFACE` is not set, both scripts scan all interfaces matching `tun*`, `tap*`, `ppp*` and check each one:

1. Does it have a route with a gateway?
2. Is the gateway an internal IP (`10.*`)? → use this interface
3. Does the gateway's reverse DNS contain the keyword? → use this interface

First match wins. If a specific `VPN_INTERFACE` is configured, it's tried first; only if it's down does the script fall back to scanning.

## Output Structure

```
<PCAP_BASE>/
├── sessions.csv                  # All session start/end times
├── .last-check                   # Internal state (last check timestamp)
├── .last-check.prev              # Internal state (previous check)
├── vpn-capture.pid               # PID file for capture process
├── 2026-08-26/
│   ├── vpn-capture.log           # Capture log for the day
│   ├── vpn-capture-20260826-211500.pcapng
│   ├── vpn-capture-20260826-213000.pcapng
│   └── total_time               # "2026-08-26: 3h 24m 10s (12250 seconds)"
├── 2026-08-27/
│   ├── vpn-capture.log
│   └── vpn-capture-20260827-090000.pcapng
└── root-crontab.bak.20260826-213000  # Crontab backup from install
```

### sessions.csv Format

```csv
2026-08-26 09:00:15,2026-08-26 12:30:45
2026-08-26 13:00:00,2026-08-26 17:45:30
2026-08-27 08:15:00,
```

Each line is `start_time,end_time`. An empty `end_time` means the session is still open.

### total_time Format

```
2026-08-26: 8h 15m 30s (29730 seconds)
```

Written once per day (the day after), calculated by summing all session overlaps within that calendar day, including sessions that span midnight.

## Uninstall

```bash
sudo crontab -e   # remove the vpn-capture and vpn-session-tracker lines
sudo rm /usr/bin/vpn-capture /usr/bin/vpn-session-tracker /etc/vpn-capture.conf
```

## License

MIT
# vpn-traffic-capture
