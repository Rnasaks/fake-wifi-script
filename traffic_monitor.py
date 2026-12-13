#!/usr/bin/env python3
"""Metadata-only monitor for the RNASAKS isolated Wi-Fi lab.

Captures IPv4 packet metadata on the specified interface, limited by default
to the lab subnet 10.77.0.0/24. It never reads or prints application payloads.
Use only on interfaces and devices you own or are explicitly authorized to test.
"""

from __future__ import annotations

import argparse
import json
import signal
import sys
from collections import Counter
from datetime import datetime, timezone
from threading import Lock

from scapy.all import IP, TCP, UDP, sniff


class LabTrafficMonitor:
    def __init__(self) -> None:
        self.protocols: Counter[str] = Counter()
        self.connections: Counter[tuple] = Counter()
        self.lock = Lock()
        self.packet_count = 0
        self.running = True

    def analyze(self, packet) -> None:
        if IP not in packet:
            return

        ip = packet[IP]
        protocol = "OTHER"
        source_port = None
        destination_port = None

        if TCP in packet:
            protocol = "TCP"
            source_port = int(packet[TCP].sport)
            destination_port = int(packet[TCP].dport)
        elif UDP in packet:
            protocol = "UDP"
            source_port = int(packet[UDP].sport)
            destination_port = int(packet[UDP].dport)

        connection = (
            ip.src,
            source_port,
            ip.dst,
            destination_port,
            protocol,
        )

        with self.lock:
            self.protocols[protocol] += 1
            self.connections[connection] += 1
            self.packet_count += 1

        # Metadata only: packet payload, credentials, cookies, and tokens
        # are deliberately never accessed or printed.
        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "source": ip.src,
            "destination": ip.dst,
            "protocol": protocol,
            "source_port": source_port,
            "destination_port": destination_port,
            "packet_size": len(packet),
        }
        print(json.dumps(event, separators=(",", ":")), flush=True)

    def stop(self, _signum=None, _frame=None) -> None:
        self.running = False

    def print_summary(self) -> None:
        with self.lock:
            summary = {
                "total_packets": self.packet_count,
                "protocols": dict(self.protocols),
                "top_connections": [
                    {
                        "source": key[0],
                        "source_port": key[1],
                        "destination": key[2],
                        "destination_port": key[3],
                        "protocol": key[4],
                        "packets": count,
                    }
                    for key, count in self.connections.most_common(10)
                ],
            }

        print("\n--- Lab traffic summary ---")
        print(json.dumps(summary, indent=2))

    def start(self, interface: str, subnet: str, duration: int | None) -> None:
        print(
            f"[+] Metadata-only monitoring on {interface}; "
            f"capture filter: net {subnet}",
            file=sys.stderr,
        )
        print("[+] Press Ctrl+C to stop.", file=sys.stderr)

        signal.signal(signal.SIGINT, self.stop)
        signal.signal(signal.SIGTERM, self.stop)

        try:
            sniff(
                iface=interface,
                filter=f"net {subnet}",
                prn=self.analyze,
                store=False,
                timeout=duration,
                stop_filter=lambda _packet: not self.running,
            )
        finally:
            self.print_summary()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Metadata-only packet monitor for an authorized RNASAKS lab."
    )
    parser.add_argument(
        "-i", "--interface", default="wlan0",
        help="lab interface (default: wlan0)",
    )
    parser.add_argument(
        "-n", "--subnet", default="10.77.0.0/24",
        help="authorized lab subnet in CIDR notation (default: 10.77.0.0/24)",
    )
    parser.add_argument(
        "-d", "--duration", type=int, default=None,
        help="stop after this many seconds (default: run until interrupted)",
    )
    args = parser.parse_args()

    if args.duration is not None and args.duration <= 0:
        parser.error("--duration must be a positive number")

    return args


if __name__ == "__main__":
    options = parse_args()
    LabTrafficMonitor().start(
        interface=options.interface,
        subnet=options.subnet,
        duration=options.duration,
    )
