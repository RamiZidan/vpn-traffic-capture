#!/bin/bash
CONFIG="/etc/vpn-capture.conf"

if [ -f "$CONFIG" ]; then
    source "$CONFIG"
else
    echo "Config $CONFIG not found, exiting"
    exit 1
fi

TODAY=$(date +%Y-%m-%d)
PCAP_DIR="$PCAP_BASE/$TODAY"
mkdir -p "$PCAP_DIR"
PIDFILE="$PCAP_BASE/vpn-capture.pid"
LOGFILE="$PCAP_DIR/vpn-capture.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOGFILE"
}

detect_vpn_interface() {
    if [ -n "$VPN_INTERFACE" ]; then
        if ip link show "$VPN_INTERFACE" > /dev/null 2>&1; then
            VPN_GW=$(ip route show dev "$VPN_INTERFACE" | awk '/via/ {print $3; exit}')
            if [ -n "$VPN_GW" ]; then
                return 0
            fi
        fi
        log "Configured interface $VPN_INTERFACE not usable, scanning all"
    fi

    for iface in $(ip -o link show | awk -F': ' '{print $2}' | grep -E '^(tun|tap|ppp)'); do
        VPN_GW=$(ip route show dev "$iface" | awk '/via/ {print $3; exit}')
        if [ -z "$VPN_GW" ]; then
            continue
        fi

        if [[ "$VPN_GW" =~ ^10\. ]]; then
            VPN_INTERFACE="$iface"
            VPN_HOSTNAME="internal-vpn"
            return 0
        fi

        hostname=$(nslookup "$VPN_GW" 2>/dev/null | grep -i "name = " | awk '{print $NF}' | sed 's/\.$//')
        if [ -z "$hostname" ]; then
            hostname=$(dig -x "$VPN_GW" +short 2>/dev/null | sed 's/\.$//')
        fi
        if [ -n "$hostname" ] && [[ "$hostname" =~ "$VPN_HOSTNAME_KEYWORD" ]]; then
            VPN_INTERFACE="$iface"
            VPN_HOSTNAME="$hostname"
            return 0
        fi
    done

    return 1
}

if [ -f "$PIDFILE" ]; then
    OLD_PID=$(cat "$PIDFILE")
    if ps -p "$OLD_PID" > /dev/null 2>&1; then
        log "Already running (PID: $OLD_PID)"
        exit 0
    else
        log "Stale PID file, removing"
        rm -f "$PIDFILE"
    fi
fi

if ! detect_vpn_interface; then
    log "No matching VPN interface found, exiting"
    exit 0
fi

log "Detected VPN on $VPN_INTERFACE (gateway: $VPN_GW, hostname: $VPN_HOSTNAME)"

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
PCAP_FILE="$PCAP_DIR/vpn-capture-$TIMESTAMP.pcapng"

log "Starting capture on $VPN_INTERFACE (VPN: $VPN_HOSTNAME)"
tcpdump -i "$VPN_INTERFACE" -w "$PCAP_FILE" -s 0 &
TSHARK_PID=$!
echo "$TSHARK_PID" > "$PIDFILE"
log "Capturing to $PCAP_FILE (PID: $TSHARK_PID)"
