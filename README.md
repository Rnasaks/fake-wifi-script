# RNASAKS — Isolated Wi-Fi Lab

A small Linux shell utility for creating a **WPA2-protected, isolated test access point** on a wireless adapter that supports AP mode.

> This project is for authorized lab testing only. It does not impersonate nearby networks, collect credentials, intercept traffic, create a captive portal, or provide internet access.

## What it does

- Starts a custom lab SSID (default: `RNASAKS-LAB`).
- Protects the access point with WPA2-PSK.
- Runs DHCP for test devices on `10.77.0.0/24`.
- Does **not** enable IP forwarding, NAT, DNS forwarding, or a default gateway.
- Does not use monitor mode or change another network's settings.
- Removes its processes, temporary configuration, and lab IP address when stopped.

Devices connected to this lab network can receive a local IP address, but they will not have internet access through this script.

## Requirements

- Linux
- A Wi-Fi adapter and driver that support Access Point (AP) mode
- Root privileges
- `hostapd`, `dnsmasq`, and `iproute2`

On Debian, Ubuntu, or Kali Linux:

```bash
sudo apt update
sudo apt install hostapd dnsmasq iproute2
```

## Install and run

```bash
git clone https://github.com/Rnasaks/fake-wifi-script.git
cd fake-wifi-script
chmod +x create_fake_wifi.sh
sudo ./create_fake_wifi.sh start
```

The script asks for a WPA2 passphrase. Use a passphrase between 8 and 63 printable characters. Connect only devices you own or are authorized to test.

Press `Ctrl+C` in the running terminal to stop the lab. You can also stop it from another terminal:

```bash
sudo ./create_fake_wifi.sh stop
```

## Optional configuration

Set these variables before running the script:

| Variable | Default | Purpose |
|---|---|---|
| `LAB_INTERFACE` | `wlan0` | Wireless interface name |
| `LAB_SSID` | `RNASAKS-LAB` | Lab network name |
| `LAB_CHANNEL` | `6` | 2.4 GHz channel, 1–11 |
| `LAB_PASSPHRASE` | Prompted | WPA2 passphrase |

Example:

```bash
sudo env LAB_INTERFACE=wlan1 LAB_SSID=RNASAKS-LAB-02 LAB_CHANNEL=11 ./create_fake_wifi.sh start
```

If `LAB_PASSPHRASE` is not set, the script prompts for it without echoing the characters.

## Troubleshooting

**The interface is missing:** run `ip link` and set `LAB_INTERFACE` to the correct wireless interface.

**AP mode is unsupported:** check the adapter's supported modes with `iw list`. The driver must list `AP` under supported interface modes.

**hostapd fails to start:** check whether NetworkManager, wpa_supplicant, or another hostapd process is already controlling the adapter. Review the log in `/run/rnasaks-wifi-lab/hostapd.log` while the script is running.

**The client gets no IP:** confirm that the client is connected to the lab SSID and inspect `/run/rnasaks-wifi-lab/dnsmasq.log`.

## Safety boundaries

This tool intentionally has no bridging, NAT, packet capture, deauthentication, network impersonation, portal redirection, or credential collection features. Do not connect devices or networks without their owners' permission.
