#!/bin/bash
CAPTURE_DST="/usr/bin/vpn-capture"
TRACKER_DST="/usr/bin/vpn-session-tracker"
CONFIG="/etc/vpn-capture.conf"

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root (sudo)"
    exit 1
fi

SRC_DIR="$(dirname "$0")"
if [ ! -f "$SRC_DIR/vpn-capture.sh" ] || [ ! -f "$SRC_DIR/vpn-session-tracker.sh" ]; then
    echo "Both vpn-capture.sh and vpn-session-tracker.sh must be next to this script"
    exit 1
fi

echo "=== VPN Capture Installer ==="
echo

read -rp "VPN interface [auto-detect]: " VPN_INTERFACE

read -rp "VPN hostname keyword (e.g. techno): " VPN_HOSTNAME_KEYWORD
VPN_HOSTNAME_KEYWORD="${VPN_HOSTNAME_KEYWORD:-techno}"

read -rp "Capture output directory [/home/social/techno-vpn-pcap]: " PCAP_BASE
PCAP_BASE="${PCAP_BASE:-/home/social/techno-vpn-pcap}"

read -rp "Crontab schedule [* * * * * (every minute)]: " CRON_SCHEDULE
CRON_SCHEDULE="${CRON_SCHEDULE:-* * * * *}"

read -rp "Retention days for old captures [30]: " RETENTION_DAYS
RETENTION_DAYS="${RETENTION_DAYS:-30}"

CAPTURE_CRON="$CRON_SCHEDULE $CAPTURE_DST"
TRACKER_CRON="$CRON_SCHEDULE $TRACKER_DST"

echo
echo "Config to be written to $CONFIG:"
echo "  VPN_INTERFACE=${VPN_INTERFACE:-<auto-detect>}"
echo "  VPN_HOSTNAME_KEYWORD=$VPN_HOSTNAME_KEYWORD"
echo "  PCAP_BASE=$PCAP_BASE"
echo "  RETENTION_DAYS=$RETENTION_DAYS"
echo
echo "Crontab entries:"
echo "  $CAPTURE_CRON"
echo "  $TRACKER_CRON"
echo
read -rp "Proceed? [y/N]: " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "Aborted"
    exit 0
fi

mkdir -p "$PCAP_BASE"

cat > "$CONFIG" <<EOF
VPN_INTERFACE="$VPN_INTERFACE"
VPN_HOSTNAME_KEYWORD="$VPN_HOSTNAME_KEYWORD"
PCAP_BASE="$PCAP_BASE"
RETENTION_DAYS="$RETENTION_DAYS"
EOF
chmod 600 "$CONFIG"
echo "Config written to $CONFIG"

cp "$SRC_DIR/vpn-capture.sh" "$CAPTURE_DST"
cp "$SRC_DIR/vpn-session-tracker.sh" "$TRACKER_DST"
chmod +x "$CAPTURE_DST" "$TRACKER_DST"
echo "Installed $CAPTURE_DST and $TRACKER_DST"

BACKUP="$PCAP_BASE/root-crontab.bak.$(date +%Y%m%d-%H%M%S)"
crontab -l 2>/dev/null > "$BACKUP"
echo "Crontab backed up to $BACKUP"

(crontab -l 2>/dev/null \
    | grep -v -F "$CAPTURE_DST" \
    | grep -v -F "$TRACKER_DST" \
    ; echo "$CAPTURE_CRON" \
    ; echo "$TRACKER_CRON" \
) | crontab -

echo "Root crontab:"
crontab -l
echo
echo "Done. To uninstall: remove '$CAPTURE_DST', '$TRACKER_DST', '$CONFIG', and the crontab entries."
