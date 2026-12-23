#!/usr/bin/env python3
"""Automated failover test for COMS.

Tests:
  1. A secondary mosquitto broker can start on a spare port.
  2. Retained topics published to the secondary can be synced to the primary
     via coms_sync.py.
  3. Client fallback (COMS_BROKER_FALLBACK) makes a coms.ps1 invocation
     succeed against the fallback when the primary is unreachable.

Run from the COMMUNICATION folder:
    python test_failover.py

Requires: mosquitto installed (Windows: C:\\Program Files\\mosquitto\\mosquitto.exe),
          paho-mqtt, and the primary broker running on 127.0.0.1:1883.
"""
from __future__ import annotations

import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
MOSQUITTO = Path(r"C:\Program Files\mosquitto\mosquitto.exe")
PRIMARY_HOST = "127.0.0.1"
PRIMARY_PORT = 1883
SECONDARY_PORT = 1884
DEAD_PORT = 1889

PASS = []
FAIL = []


def check(name, cond, detail=""):
    if cond:
        PASS.append(name)
        print("PASS:", name, detail)
    else:
        FAIL.append(name)
        print("FAIL:", name, detail)


def tcp_open(host, port, timeout=2.0):
    try:
        s = socket.create_connection((host, port), timeout=timeout)
        s.close()
        return True
    except Exception:
        return False


def run(cmd, env=None, timeout=30):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env)
        return r.returncode, r.stdout, r.stderr
    except subprocess.TimeoutExpired as e:
        return 124, e.stdout or "", (e.stderr or "") + "\nTIMEOUT"


def main():
    if not MOSQUITTO.exists():
        print("mosquitto.exe not found at", MOSQUITTO, file=sys.stderr)
        sys.exit(2)
    if not tcp_open(PRIMARY_HOST, PRIMARY_PORT):
        print("primary broker not running on", PRIMARY_HOST, PRIMARY_PORT, file=sys.stderr)
        sys.exit(2)

    tmp = Path(tempfile.mkdtemp(prefix="coms_failover_"))
    sec_dir = tmp / "data"
    sec_dir.mkdir()
    cfg = tmp / "mosquitto.conf"
    cfg.write_text(
        "listener %d\nallow_anonymous true\npersistence true\npersistence_location %s\n"
        % (SECONDARY_PORT, str(sec_dir).replace("\\", "/") + "/"),
        encoding="utf-8",
    )

    # Start secondary broker
    proc = subprocess.Popen(
        [str(MOSQUITTO), "-c", str(cfg)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    time.sleep(2)
    check("secondary broker starts", tcp_open(PRIMARY_HOST, SECONDARY_PORT),
          "port %d" % SECONDARY_PORT)

    try:
        # Publish a retained topic to secondary
        topic = "notes/failover-test"
        payload = "hello from secondary"
        PY = Path(r"C:\Users\zerou\AppData\Local\Programs\Python\Python314\python.exe")
        if not PY.exists():
            # fall back to sys.executable
            PY = Path(sys.executable)
        env = dict(os.environ)
        rc, out, err = run(
            [str(MOSQUITTO.parent / "mosquitto_pub.exe"),
             "-h", PRIMARY_HOST, "-p", str(SECONDARY_PORT),
             "-t", topic, "-m", payload, "-r", "-q", "1"],
            timeout=10,
        )
        check("publish retained to secondary", rc == 0, err.strip())

        # Sync secondary -> primary
        rc, out, err = run(
            [str(PY), str(HERE / "coms_sync.py"),
             "--from", PRIMARY_HOST, "--src-port", str(SECONDARY_PORT),
             "--to", PRIMARY_HOST, "--tgt-port", str(PRIMARY_PORT),
             "--wait", "3"],
            timeout=30,
        )
        print(out.strip())
        if err.strip():
            print("stderr:", err.strip())
        check("coms_sync runs", rc == 0, "rc=%d" % rc)

        # Verify topic now on primary
        rc, out, err = run(
            [str(MOSQUITTO.parent / "mosquitto_sub.exe"),
             "-h", PRIMARY_HOST, "-p", str(PRIMARY_PORT),
             "-t", topic, "--retained-only", "-W", "2"],
            timeout=10,
        )
        check("retained topic synced to primary",
              payload in out, repr(out[:80]))

        # Client fallback test: primary dead port, fallback real
        env_fb = dict(os.environ)
        env_fb["COMS_BROKER"] = PRIMARY_HOST
        env_fb["COMS_PORT"] = str(DEAD_PORT)
        env_fb["COMS_BROKER_FALLBACK"] = PRIMARY_HOST
        env_fb["COMS_PORT_FALLBACK"] = str(PRIMARY_PORT)
        # Run coms.ps1 status (Windows only)
        ps1 = HERE / "coms.ps1"
        if ps1.exists() and sys.platform == "win32":
            rc, out, err = run(
                ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
                 "-File", str(ps1), "topics", "--wait", "1"],
                env=env_fb, timeout=20,
            )
            check("client fallback succeeds when primary dead",
                  rc == 0 and "127.0.0.1:1883" in out,
                  "rc=%d" % rc)
            # No fallback: should report closed
            env_nofb = dict(os.environ)
            env_nofb["COMS_BROKER"] = PRIMARY_HOST
            env_nofb["COMS_PORT"] = str(DEAD_PORT)
            env_nofb.pop("COMS_BROKER_FALLBACK", None)
            rc2, out2, err2 = run(
                ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
                 "-File", str(ps1), "topics", "--wait", "1"],
                env=env_nofb, timeout=20,
            )
            check("without fallback does not reach broker",
                  "ConnectionRefused" in err2 or "10061" in err2 or "topic(s)" not in out2,
                  "rc=%d" % rc2)
        else:
            print("SKIP: coms.ps1 fallback check (not on Windows or file missing)")

    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except Exception:
            proc.kill()

    print()
    print("PASS:", len(PASS), "FAIL:", len(FAIL))
    if FAIL:
        print("Failed:", ", ".join(FAIL))
        sys.exit(1)
    sys.exit(0)


if __name__ == "__main__":
    main()
