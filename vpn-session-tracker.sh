#!/bin/bash
CONFIG="/etc/vpn-capture.conf"

if [ -f "$CONFIG" ]; then
    source "$CONFIG"
else
    echo "Config $CONFIG not found, exiting"
    exit 1
fi

NOW=$(date +%s)
NOW_ISO=$(date -d @$NOW '+%Y-%m-%d %H:%M:%S')
TODAY=$(date -d @$NOW +%Y-%m-%d)
SESSION_DIR="$PCAP_BASE/$TODAY"
SESSION_FILE="$SESSION_DIR/sessions.csv"
LASTCHECK_FILE="$PCAP_BASE/.last-check"
GAP_THRESHOLD=180

mkdir -p "$SESSION_DIR"

log_state() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$SESSION_DIR/vpn-state.log"
}

detect_vpn_up() {
    if [ -n "$VPN_INTERFACE" ]; then
        if ip link show "$VPN_INTERFACE" > /dev/null 2>&1 && \
           ip route show dev "$VPN_INTERFACE" | grep -q via; then
            return 0
        fi
    fi

    for iface in $(ip -o link show | awk -F': ' '{print $2}' | grep -E '^(tun|tap|ppp)'); do
        gw=$(ip route show dev "$iface" | awk '/via/ {print $3; exit}')
        [ -z "$gw" ] && continue

        if [[ "$gw" =~ ^10\. ]]; then
            VPN_INTERFACE="$iface"
            return 0
        fi

        hostname=$(nslookup "$gw" 2>/dev/null | grep -i "name = " | awk '{print $NF}' | sed 's/\.$//')
        if [ -z "$hostname" ]; then
            hostname=$(dig -x "$gw" +short 2>/dev/null | sed 's/\.$//')
        fi
        if [ -n "$hostname" ] && [[ "$hostname" =~ "$VPN_HOSTNAME_KEYWORD" ]]; then
            VPN_INTERFACE="$iface"
            return 0
        fi
    done

    return 1
}

if detect_vpn_up; then
    VPN_UP=1
    log_state "VPN_UP: $VPN_INTERFACE"
else
    VPN_UP=0
    log_state "VPN_DOWN"
fi

echo "$NOW" > "$LASTCHECK_FILE"

YESTERDAY=$(date -d @$((NOW - 86400)) +%Y-%m-%d)
YESTERDAY_SESSION="$PCAP_BASE/$YESTERDAY/sessions.csv"

if [ "$YESTERDAY" != "$TODAY" ] && [ -f "$YESTERDAY_SESSION" ]; then
    YEST_LINE=$(tail -1 "$YESTERDAY_SESSION")
    YEST_START=$(echo "$YEST_LINE" | cut -d',' -f1)
    YEST_END=$(echo "$YEST_LINE" | cut -d',' -f2)
    if [ -n "$YEST_START" ] && [ -z "$YEST_END" -o "$YEST_END" = "" ]; then
        MIDNIGHT_ISO="$YESTERDAY 23:59:59"
        sed -i "\$s/$/$MIDNIGHT_ISO/" "$YESTERDAY_SESSION"
        log_state "MIDNIGHT_CROSSOVER: closed yesterday session at $MIDNIGHT_ISO"
        if [ "$VPN_UP" -eq 1 ]; then
            TODAY_START="$TODAY 00:00:00"
            echo "$TODAY_START," >> "$SESSION_FILE"
            log_state "MIDNIGHT_CROSSOVER: opened today session at $TODAY_START"
        fi
    fi
fi

session_open() { [ -n "$LAST_START" ] && [ -z "$LAST_END" -o "$LAST_END" = "" ]; }

LAST_START=""
LAST_END=""
if [ -f "$SESSION_FILE" ]; then
    LAST_LINE=$(tail -1 "$SESSION_FILE")
    LAST_START=$(echo "$LAST_LINE" | cut -d',' -f1)
    LAST_END=$(echo "$LAST_LINE" | cut -d',' -f2)
fi

if [ "$VPN_UP" -eq 1 ]; then
    if session_open; then
        LAST_SEEN=$(cat "$LASTCHECK_FILE.prev" 2>/dev/null || echo "$NOW")
        DIFF=$(( NOW - LAST_SEEN ))
        if [ "$DIFF" -gt "$GAP_THRESHOLD" ]; then
            END_ISO=$(date -d @$LAST_SEEN '+%Y-%m-%d %H:%M:%S')
            sed -i "\$s/$/$END_ISO/" "$SESSION_FILE"
            echo "$NOW_ISO," >> "$SESSION_FILE"
            log_state "SESSION_GAP: ${DIFF}s gap > ${GAP_THRESHOLD}s threshold, closed at $END_ISO, reopened at $NOW_ISO"
        fi
    else
        echo "$NOW_ISO," >> "$SESSION_FILE"
        log_state "SESSION_OPEN: $NOW_ISO"
    fi
else
    if session_open; then
        LAST_SEEN=$(cat "$LASTCHECK_FILE.prev" 2>/dev/null || echo "$NOW")
        if [ -n "$LAST_SEEN" ] && [ "$LAST_SEEN" -gt 0 ] 2>/dev/null; then
            END_ISO=$(date -d @$LAST_SEEN '+%Y-%m-%d %H:%M:%S')
        else
            END_ISO="$NOW_ISO"
        fi
        sed -i "\$s/$/$END_ISO/" "$SESSION_FILE"
        log_state "SESSION_CLOSE: $END_ISO"
    fi
fi

mv "$LASTCHECK_FILE" "$LASTCHECK_FILE.prev" 2>/dev/null
echo "$NOW" > "$LASTCHECK_FILE"

TOTAL_FILE="$PCAP_BASE/$YESTERDAY/total_time"
if [ -f "$YESTERDAY_SESSION" ] && [ ! -f "$TOTAL_FILE" ]; then
    TOTAL_SECS=0
    DAY_START=$(date -d "$YESTERDAY 00:00:00" +%s)
    DAY_END=$((DAY_START + 86400))
    while IFS=',' read -r START END; do
        [ -z "$START" ] && continue
        S=$(date -d "$START" +%s 2>/dev/null) || continue
        [ -z "$END" ] && continue
        E=$(date -d "$END" +%s 2>/dev/null) || continue
        if [ "$E" -gt "$DAY_START" ] && [ "$S" -lt "$DAY_END" ]; then
            OVERLAP_START=$S; [ $S -lt $DAY_START ] && OVERLAP_START=$DAY_START
            OVERLAP_END=$E; [ $E -gt $DAY_END ] && OVERLAP_END=$DAY_END
            TOTAL_SECS=$((TOTAL_SECS + OVERLAP_END - OVERLAP_START))
        fi
    done < "$YESTERDAY_SESSION"
    HOURS=$((TOTAL_SECS / 3600))
    MINS=$(( (TOTAL_SECS % 3600) / 60 ))
    SECS=$((TOTAL_SECS % 60))
    mkdir -p "$PCAP_BASE/$YESTERDAY"
    echo "$YESTERDAY: ${HOURS}h ${MINS}m ${SECS}s ($TOTAL_SECS seconds)" > "$TOTAL_FILE"
fi

# Retention: remove day directories older than RETENTION_DAYS
if [ -n "$RETENTION_DAYS" ] && [ "$RETENTION_DAYS" -gt 0 ] 2>/dev/null; then
    CUTOFF=$(date -d "$NOW - ${RETENTION_DAYS} days" +%Y-%m-%d)
    for dir in "$PCAP_BASE"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]; do
        [ -d "$dir" ] || continue
        day=$(basename "$dir")
        if [[ "$day" < "$CUTOFF" ]]; then
            rm -rf "$dir"
        fi
    done
fi
