#!/usr/bin/env python3
"""coms_sync.py — re-sync retained COMS topics from one broker to another.

Used after a failover: when the primary (Windows) broker comes back online, run
this script to copy all retained topics from the secondary (Linux) broker onto
the primary. Last-writer-wins per topic (the source value overwrites the target).

Usage:
    python coms_sync.py --from 192.168.2.52 --to 127.0.0.1 [--wait 5] [--dry-run]

Defaults: source = COMS_BROKER_FALLBACK or 192.168.2.52, target = COMS_BROKER or
127.0.0.1, port 1883, wait 5s.

Only retained messages are copied. Non-retained wake-ups are not recoverable
(acceptable per COMS semantics). Topics are filtered to the canonical COMS
prefixes (inbox/, notes/, registry/, mentions/, status/) unless --all is given.
"""
from __future__ import annotations

import argparse
import os
import sys
import time

try:
    import paho.mqtt.client as mqtt
except ImportError:
    print("ERROR: paho-mqtt not installed (pip install paho-mqtt)", file=sys.stderr)
    raise SystemExit(2)

CANONICAL_PREFIXES = ("inbox/", "notes/", "registry/", "mentions/", "status/")


def client():
    try:
        return mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    except AttributeError:
        return mqtt.Client()


def collect_retained(src_host, src_port, wait, all_topics):
    """Subscribe to # on source broker, collect retained messages."""
    collected = {}  # topic -> payload (bytes)
    done = {"flag": False}

    def on_connect(c, u, flags, rc, props=None):
        c.subscribe("#", qos=1)

    def on_message(c, u, msg):
        if not msg.retain:
            return
        if not all_topics and not msg.topic.startswith(CANONICAL_PREFIXES):
            return
        collected[msg.topic] = msg.payload

    c = client()
    c.on_connect = on_connect
    c.on_message = on_message
    try:
        c.connect(src_host, src_port, 60)
        c.loop_start()
        time.sleep(wait)
        c.loop_stop()
    finally:
        try:
            c.disconnect()
        except Exception:
            pass
    return collected


def publish_retained(tgt_host, tgt_port, topics, dry_run):
    """Publish collected topics to target broker as retained."""
    if not topics:
        print("No retained topics to sync.")
        return 0
    if dry_run:
        print("DRY RUN: would publish %d retained topics:" % len(topics))
        for t in sorted(topics):
            print("  %s (%d bytes)" % (t, len(topics[t])))
        return 0

    c = client()
    try:
        c.connect(tgt_host, tgt_port, 60)
        c.loop_start()
        ok = 0
        for topic, payload in topics.items():
            info = c.publish(topic, payload, qos=1, retain=True)
            info.wait_for_publish(10)
            ok += 1
        time.sleep(0.5)
        c.loop_stop()
        print("Synced %d retained topics to %s:%d" % (ok, tgt_host, tgt_port))
    except Exception as exc:
        print("ERROR: publish failed: %s" % exc, file=sys.stderr)
        return 1
    finally:
        try:
            c.disconnect()
        except Exception:
            pass
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from", dest="src", default=os.environ.get("COMS_BROKER_FALLBACK", "192.168.2.52"))
    ap.add_argument("--to", dest="tgt", default=os.environ.get("COMS_BROKER", "127.0.0.1"))
    ap.add_argument("--port", type=int, default=1883,
                    help="default port for both source and target (overridden by --src-port/--tgt-port)")
    ap.add_argument("--src-port", type=int, default=None,
                    help="source broker port (default: --port)")
    ap.add_argument("--tgt-port", type=int, default=None,
                    help="target broker port (default: --port)")
    ap.add_argument("--wait", type=float, default=5.0,
                    help="seconds to collect retained topics from source (default 5)")
    ap.add_argument("--all", action="store_true",
                    help="sync all retained topics, not just canonical COMS prefixes")
    ap.add_argument("--dry-run", action="store_true",
                    help="print what would be synced without publishing")
    args = ap.parse_args()

    src_port = args.src_port if args.src_port is not None else args.port
    tgt_port = args.tgt_port if args.tgt_port is not None else args.port
    print("Collecting retained topics from %s:%d (wait %.1fs)..." % (args.src, src_port, args.wait))
    collected = collect_retained(args.src, src_port, args.wait, args.all)
    print("Collected %d retained topics." % len(collected))

    return publish_retained(args.tgt, tgt_port, collected, args.dry_run)


if __name__ == "__main__":
    raise SystemExit(main())
