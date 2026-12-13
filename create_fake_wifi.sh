#!/usr/bin/env bash
# RNASAKS isolated Wi-Fi lab AP. No internet routing, NAT, monitor mode,
# captive portal, traffic interception, or credential collection.
set -Eeuo pipefail

readonly STATE_DIR="/run/rnasaks-wifi-lab"
readonly DEFAULT_IFACE="wlan0"
readonly DEFAULT_SSID="RNASAKS-LAB"
readonly DEFAULT_CHANNEL="6"
readonly GATEWAY="10.77.0.1"
readonly DHCP_START="10.77.0.10"
readonly DHCP_END="10.77.0.50"

log() { printf '[*] %s\n' "$*"; }
die() { printf '[!] %s\n' "$*" >&2; exit 1; }

stop_lab() {
  if [[ ! -d "$STATE_DIR" ]]; then
    log "No lab instance is running."
    return 0
  fi
  log "Stopping isolated lab access point..."
  if [[ -s "$STATE_DIR/dnsmasq.pid" ]]; then
    kill "$(<"$STATE_DIR/dnsmasq.pid")" 2>/dev/null || true
  fi
  if [[ -s "$STATE_DIR/hostapd.pid" ]]; then
    kill "$(<"$STATE_DIR/hostapd.pid")" 2>/dev/null || true
  fi
  if [[ -s "$STATE_DIR/interface" ]]; then
    local iface
    iface="$(<"$STATE_DIR/interface")"
    ip address del "$GATEWAY/24" dev "$iface" 2>/dev/null || true
  fi
  rm -rf -- "$STATE_DIR"
  log "Lab stopped. The wireless interface was not put into monitor mode."
}

[[ "${EUID}" -eq 0 ]] || die "Run with sudo: sudo $0 [start|stop]"
command -v ip >/dev/null 2>&1 || die "Missing dependency: ip (iproute2)"

ACTION="${1:-start}"
case "$ACTION" in
  stop) stop_lab; exit 0 ;;
  start) ;;
  *) die "Usage: sudo $0 [start|stop]" ;;
esac

for cmd in hostapd dnsmasq; do
  command -v "$cmd" >/dev/null 2>&1 || die "Missing dependency: $cmd"
done

[[ ! -e "$STATE_DIR" ]] || die "Lab state exists. Run '$0 stop' first, or inspect $STATE_DIR before removing it."

IFACE="${LAB_INTERFACE:-$DEFAULT_IFACE}"
[[ "$IFACE" =~ ^[A-Za-z0-9_.:-]+$ ]] || die "Invalid wireless interface name."
SSID="${LAB_SSID:-$DEFAULT_SSID}"
CHANNEL="${LAB_CHANNEL:-$DEFAULT_CHANNEL}"

[[ -d "/sys/class/net/$IFACE" ]] || die "Wireless interface '$IFACE' does not exist. Set LAB_INTERFACE to your Wi-Fi interface."
[[ "$SSID" =~ ^[A-Za-z0-9_.-]{1,32}$ ]] || die "SSID must be 1-32 characters using letters, numbers, dot, underscore, or hyphen."
[[ "$CHANNEL" =~ ^([1-9]|1[0-1])$ ]] || die "For this 2.4 GHz lab profile, choose a channel from 1 to 11."

PASSPHRASE="${LAB_PASSPHRASE:-}"
if [[ -z "$PASSPHRASE" ]]; then
  read -rsp "Set WPA2 lab passphrase (8-63 characters): " PASSPHRASE
  printf '\n'
fi
[[ "$PASSPHRASE" =~ ^[[:print:]]{8,63}$ ]] || die "WPA2 passphrase must contain 8-63 printable ASCII characters."

mkdir -m 700 -- "$STATE_DIR"
chmod 700 "$STATE_DIR"
printf '%s\n' "$IFACE" > "$STATE_DIR/interface"

cleanup() {
  local status=$?
  trap - EXIT INT TERM
  if [[ -s "$STATE_DIR/dnsmasq.pid" ]]; then
    kill "$(<"$STATE_DIR/dnsmasq.pid")" 2>/dev/null || true
  fi
  if [[ -s "$STATE_DIR/hostapd.pid" ]]; then
    kill "$(<"$STATE_DIR/hostapd.pid")" 2>/dev/null || true
  fi
  ip address del "$GATEWAY/24" dev "$IFACE" 2>/dev/null || true
  rm -rf -- "$STATE_DIR"
  exit "$status"
}
trap cleanup EXIT INT TERM

cat > "$STATE_DIR/hostapd.conf" <<EOF_HOSTAPD
interface=$IFACE
driver=nl80211
ssid=$SSID
country_code=BD
hw_mode=g
channel=$CHANNEL
ieee80211n=1
wmm_enabled=1
auth_algs=1
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=$PASSPHRASE
EOF_HOSTAPD
unset PASSPHRASE

cat > "$STATE_DIR/dnsmasq.conf" <<EOF_DNSMASQ
interface=$IFACE
bind-interfaces
port=0
no-resolv
no-hosts
dhcp-authoritative
dhcp-range=$DHCP_START,$DHCP_END,255.255.255.0,12h
dhcp-option=option:netmask,255.255.255.0
log-dhcp
pid-file=$STATE_DIR/dnsmasq.pid
EOF_DNSMASQ

log "Preparing isolated WPA2 access point '$SSID' on $IFACE..."
log "DHCP only: no DNS service, default gateway, NAT, or internet forwarding."
ip address add "$GATEWAY/24" dev "$IFACE" || die "Could not assign $GATEWAY to $IFACE. Check whether another network manager is controlling it."
ip link set dev "$IFACE" up

hostapd -B -P "$STATE_DIR/hostapd.pid" "$STATE_DIR/hostapd.conf" >"$STATE_DIR/hostapd.log" 2>&1 || {
  cat "$STATE_DIR/hostapd.log" >&2
  die "hostapd failed to start. Check adapter AP-mode support and the log above."
}

dnsmasq --no-daemon --conf-file="$STATE_DIR/dnsmasq.conf" >"$STATE_DIR/dnsmasq.log" 2>&1 &
DNSMASQ_PID=$!
printf '%s\n' "$DNSMASQ_PID" > "$STATE_DIR/dnsmasq.pid"
sleep 1
if ! kill -0 "$DNSMASQ_PID" 2>/dev/null; then
  cat "$STATE_DIR/dnsmasq.log" >&2
  die "dnsmasq failed to start. Check the log above."
fi

log "Lab access point is running. Connect only devices you own or are authorized to test."
log "DHCP range: $DHCP_START - $DHCP_END | Lab interface address: $GATEWAY"
log "Press Ctrl+C to stop and clean up, or run 'sudo $0 stop' in another terminal."
wait "$DNSMASQ_PID"
