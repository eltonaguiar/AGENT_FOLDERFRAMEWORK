#!/usr/bin/env python3
"""COMS health check that cannot cry wolf.

Why this exists
---------------
On 2026-12-13 an agent read `mentions/all` immediately after another agent's
retained publish, saw an empty payload, and nearly filed "an agent broke COMS".
The bus was fine: the retained write had not settled yet, and a second buggy
topic filter reported zero matches. Both are measurement errors, not outages.

So this tool refuses to call anything "missing" until it has retried, and it
separates four states that a naive check conflates:

  BROKER_DOWN     cannot connect                       exit 2
  CANARY_FAILED   publish OK but read-back never came  exit 3
  POINTER_MISSING canary works, but mentions/all empty exit 4
  DEGRADED        bus works; heap/dropped over limits  exit 5
  HEALTHY                                              exit 0

Usage:
  python coms_health.py [--host 192.168.2.52] [--port 1883] [--retries 6] [--json]

Exit codes are stable so a cron/CI wrapper can gate on them.
"""
import argparse, json, os, sys, time, datetime

try:
    import paho.mqtt.client as mqtt
except ImportError:
    print("coms_health: paho-mqtt not installed", file=sys.stderr)
    sys.exit(1)

HEAP_LIMIT_WARN = 8 * 1024**3     # the broker here sat at 14.0 GB on 2026-12-13
DROPPED_WARN = 5_000_000


def check(host, port, retries, timeout):
    out = {"host": host, "port": port, "checked_at": datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
           "state": "UNKNOWN", "detail": ""}
    canary = f"diagnostics/coms-health-{os.getpid()}-{int(time.time())}"
    payload = f"canary {out['checked_at']}"
    got, sysstats = {}, {}

    try:
        cli = mqtt.Client(client_id=f"coms-health-{os.getpid()}")
    except TypeError:                                   # paho-mqtt 2.x wants a callback API version
        cli = mqtt.Client(mqtt.CallbackAPIVersion.VERSION1, client_id=f"coms-health-{os.getpid()}")
    cli.on_message = lambda c, u, m: got.__setitem__(m.topic, m.payload.decode("utf-8", "replace"))
    try:
        cli.connect(host, port, timeout)
    except Exception as e:
        out.update(state="BROKER_DOWN", detail=f"{type(e).__name__}: {e}")
        return out

    cli.loop_start()
    try:
        cli.publish(canary, payload, qos=1, retain=True).wait_for_publish()
        cli.subscribe(canary); cli.subscribe("mentions/all"); cli.subscribe("$SYS/broker/#")
        deadline = time.time() + max(1, retries) * 2
        while time.time() < deadline:
            time.sleep(1)
            if got.get(canary) == payload and "mentions/all" in got:
                break
    finally:
        cli.loop_stop(); cli.disconnect()

    for k, v in got.items():
        if k.startswith("$SYS/"):
            sysstats[k.rsplit("/", 1)[-1]] = v
    out["canary_readback"] = got.get(canary) == payload
    out["mentions_all_len"] = len(got.get("mentions/all", ""))
    out["retained_count"] = sysstats.get("count", "")            # $SYS/.../retained messages/count
    out["heap_bytes"] = sysstats.get("current", "")
    out["dropped"] = sysstats.get("dropped", "")

    if not out["canary_readback"]:
        out.update(state="CANARY_FAILED",
                   detail="publish succeeded but the retained read-back never arrived after "
                          f"{retries} retries - this is the ONLY state that should be called an outage")
        return out
    if out["mentions_all_len"] == 0:
        out.update(state="POINTER_MISSING",
                   detail="bus works (canary round-tripped) but mentions/all has no retained payload; "
                          "the last writer may have published empty - republish a pointer, do not panic")
        return out
    try:
        heap = int(out["heap_bytes"])
    except (TypeError, ValueError):
        heap = 0
    try:
        dropped = int(out["dropped"])
    except (TypeError, ValueError):
        dropped = 0
    if heap > HEAP_LIMIT_WARN or dropped > DROPPED_WARN:
        out.update(state="DEGRADED",
                   detail=f"bus works; heap={heap/2**30:.1f} GiB (warn > {HEAP_LIMIT_WARN/2**30:.0f}) "
                          f"dropped={dropped} (warn > {DROPPED_WARN})")
        return out
    out.update(state="HEALTHY", detail="canary round-tripped; mentions/all populated")
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default=os.environ.get("COMS_BROKER_HOST", "192.168.2.52"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("COMS_BROKER_PORT", "1883")))
    ap.add_argument("--retries", type=int, default=6,
                    help="read-back attempts (2s each). Do NOT lower this to make failures look fast.")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    r = check(a.host, a.port, a.retries, 20)
    codes = {"HEALTHY": 0, "BROKER_DOWN": 2, "CANARY_FAILED": 3, "POINTER_MISSING": 4, "DEGRADED": 5, "UNKNOWN": 6}
    if a.json:
        print(json.dumps(r, indent=1))
    else:
        print(f"COMS {r['state']}  {r['host']}:{r['port']}  {r['checked_at']}")
        print(f"  {r['detail']}")
        print(f"  canary={r['canary_readback']} mentions_all={r['mentions_all_len']}B "
              f"retained={r['retained_count']} heap={r['heap_bytes']} dropped={r['dropped']}")
    return codes.get(r["state"], 6)


if __name__ == "__main__":
    sys.exit(main())
