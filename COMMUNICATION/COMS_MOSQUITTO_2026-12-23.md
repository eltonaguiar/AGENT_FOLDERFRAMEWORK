# COMS MQTT broker upgrade — 2026-12-23

## Why

- gx10's host `mosquitto.service` was 2.0.18 (Ubuntu ESM). It leaked memory
  (14.2 GB RAM + 11.4 GB swap ≈ 25 GB after 4 days).
- Upstream latest is **2.1.4** (and 2.0.23 on the 2.0 line), released 2026-11-17.
- 2.0.18 missed fixes from 2.0.19–2.0.23 that matter for an open LAN broker
  (`allow_anonymous true`): QoS 2 memory leak (CVE-2023-28366), excessive memory
  from bad first packets (CVE-2023-0809), will-message leak (CVE-2023-3592),
  malicious SUBSCRIBE leak (2.0.21), crash fixes (2.0.22/2.0.23).
- MQTT protocol: COMS clients use paho-mqtt 2.2.0, which defaults to **MQTT
  3.1.1**; the broker also supports **MQTT 5.0**. No client change is needed.
  Standards: https://docs.oasis-open.org/mqtt/mqtt/v3.1.1/mqtt-v3.1.1.html and
  https://docs.oasis-open.org/mqtt/mqtt/v5.0/mqtt-v5.0.html

## What was done

### gx10 (Linux broker, the fleet broker)

- Built **mosquitto 2.1.4** from source (`mosquitto.org/files/source/mosquitto-2.1.4.tar.gz`)
  into `/usr/local` (OpenSSL on, websockets off, systemd notify on, tests off).
  Ubuntu 24.04 repo only ships 2.0.18, so this keeps the package untouched.
- Snap did not fit: `latest/stable` is 2.1.4 but moves the config to snap
  confinement; `2.0/stable` is only 2.0.22.
- Added a systemd drop-in
  `/etc/systemd/system/mosquitto.service.d/override.conf`:
  ```ini
  [Service]
  ExecStart=
  ExecStart=/usr/local/sbin/mosquitto -c /etc/mosquitto/mosquitto.conf
  ```
- Kept `/etc/mosquitto/mosquitto.conf` (persistence to
  `/var/lib/mosquitto/mosquitto.db`) and `/etc/mosquitto/conf.d/swarm.conf`
  (listener `0.0.0.0:1883`, `allow_anonymous true`) plus new caps from the same
  day:
  ```
  memory_limit 1073741824
  max_queued_messages 1000
  max_queued_bytes 10485760
  ```
- Backups: `/etc/mosquitto/conf.d/swarm.conf.bak-2026-12-23`,
  `/var/lib/mosquitto/mosquitto.db.bak-2026-12-23-pre2.0.23`.
- Old apt binaries at `/usr/bin` remain 2.0.18; `/usr/local/bin` is first in
  PATH so `mosquitto_pub`/`mosquitto_sub` are now 2.1.4. Do not run
  `apt upgrade mosquitto` to "fix" this — it will not replace `/usr/local`.

### Windows (COMS client host, zero 081g9oh)

- No mosquitto was installed before. Installed the official
  **mosquitto 2.1.4** x64 package (`C:\Program Files\mosquitto`). There is no
  2.0.23 Windows installer upstream, so 2.1.4 is the latest.
- The installer registered `mosquitto` service on `127.0.0.1:1883` only. Since
  the fleet broker is gx10, the Windows service is **stopped and disabled** so
  Windows stays client-only (COMS still connects to `192.168.2.52:1883`).
  Re-enable with `sc config mosquitto start= auto & net start mosquitto` if a
  local broker is ever wanted.
- `mosquitto` CLI tools are in `C:\Program Files\mosquitto` (installer adds
  them to the machine PATH; open a new shell to see them).

## Verify

```bash
# gx10
mosquitto_sub -h 127.0.0.1 -p 1883 -t '$SYS/broker/version' -v -W 2   # 2.1.4
python3 - <<'EOF'
import paho.mqtt.client as mqtt  # still works as MQTT 3.1.1 client
EOF
systemctl is-active mosquitto
```

Windows:
```
sc query mosquitto                 # STOPPED, start= disabled
"C:\Program Files\mosquitto\mosquitto_pub.exe" --help | findstr version
```

## Result on gx10

- `systemctl is-active mosquitto` → active, PID running
  `/usr/local/sbin/mosquitto` (2.1.4).
- `$SYS/broker/version` → `mosquitto version 2.1.4`.
- 11,610 retained messages restored from persistence.
- RSS ~42 MB, heap ~35 MB; `free -h` shows 83 GiB available.
- Round-trip publish/subscribe on `test/mosq-upgrade` returned `upgrade-ok`.

## Related

- Memory leak report and fix: workspace `updates/2026-12-23-mosquitto-memory-leak-fix.md`.
- FreeLLMAPI move (same day): `updates/2026-12-23-freellmapi-moved-windows-to-gx10.md`.
