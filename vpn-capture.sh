#!/bin/bash
# VPN Traffic Capture Script
# Runs on tun0, only if VPN hostname contains "techno"

VPN_INTERFACE="tun0"
VPN_HOSTNAME_KEYWORD="techno"
PCAP_DIR="/home/social"
PIDFILE="$PCAP_DIR/vpn-capture.pid"
LOGFILE="$PCAP_DIR/vpn-capture-$(date +%Y-%m-%d).log"

# Function to log
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOGFILE"
}

# Check if already running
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

# Check if tun0 exists
if ! ip link show "$VPN_INTERFACE" > /dev/null 2>&1; then
    log "$VPN_INTERFACE not found, exiting"
    exit 0
fi

VPN_GW=$(ip route show dev "$VPN_INTERFACE" | awk '/via/ {print $3; exit}')
if [ -z "$VPN_GW" ]; then
    log "No gateway found on $VPN_INTERFACE, exiting"
    exit 0
fi

# Check if internal IP (10.*)
if [[ "$VPN_GW" =~ ^10\. ]]; then
    log "VPN gateway is internal IP ($VPN_GW), skipping hostname check"
    VPN_HOSTNAME="internal-vpn"
else
    VPN_HOSTNAME=$(nslookup "$VPN_GW" 2>/dev/null | grep -i "name = " | awk '{print $NF}' | sed 's/\.$//')
    if [ -z "$VPN_HOSTNAME" ]; then
        VPN_HOSTNAME=$(dig -x "$VPN_GW" +short 2>/dev/null | sed 's/\.$//')
    fi

    if [ -z "$VPN_HOSTNAME" ]; then
        log "Could not resolve VPN gateway hostname, exiting"
        exit 0
    fi

    if [[ ! "$VPN_HOSTNAME" =~ "$VPN_HOSTNAME_KEYWORD" ]]; then
        log "VPN hostname '$VPN_HOSTNAME' does not contain '$VPN_HOSTNAME_KEYWORD', exiting"
        exit 0
    fi
fi

# All checks passed, start capture
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
PCAP_FILE="$PCAP_DIR/vpn-capture-$TIMESTAMP.pcapng"

log "Starting capture on $VPN_INTERFACE (VPN: $VPN_HOSTNAME)"
tcpdump -i "$VPN_INTERFACE" -w "$PCAP_FILE" -s 0 &
TSHARK_PID=$!
echo "$TSHARK_PID" > "$PIDFILE"
log "Capturing to $PCAP_FILE (PID: $TSHARK_PID)"