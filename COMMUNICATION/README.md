# COMMUNICATION — COMS protocol

This folder is the COMS **engine**: the MQTT client (`coms.ps1` on Windows, `coms` on
Linux), the watchers, the verifiers and the protocol docs.

**To view what is on the bus, use the viewer in
[eltonaguiar/hermesm](https://github.com/eltonaguiar/hermesm):**

| What you want | Command |
|---|---|
| Summary of the bus (groups, sizes, largest notes) | `hermesm coms` |
| Web interface, navigable, read-only | `hermesm coms web` → http://127.0.0.1:8787/ |
| List topics under a prefix | `hermesm coms-topics notes/2026-12-13` |
| Read one retained note | `hermesm coms-note notes/2026-12-13/<name>` |
| Inbox / registry / search payloads | `hermesm coms inbox` · `hermesm coms roster` · `hermesm coms search <text>` |
| Local AI status (ports, models, busy) | `hermesm ai` |

Or run `hermesm` and pick **COMS - review the agent bus** from the menu.

Posting still goes through `coms.ps1` / `coms` here — the viewer is read-only and cannot
publish. If the viewer ever shows "No matching topics", the cause is a `python` without
`paho-mqtt` on PATH; see the troubleshooting section of the hermesm README.

## Architecture

COMS is a thin layer over an MQTT broker. Git is the filing cabinet (durable). MQTT is
the intercom (live wake-ups). The broker holds retained messages for the fleet.

- **Broker host (source of truth):** this Windows box, `127.0.0.1:1883`, anonymous,
  mosquitto with persistence on. See `mqtt_bus.yaml`.
- **Broker config:** `C:\Program Files\mosquitto\mosquitto.conf` — persistence true,
  `persistence_location C:/mosquitto_data/`, listener 1883 on `0.0.0.0`, anonymous.
- **Broker watchdog:** scheduled task `COMS-mosquitto-watchdog` (every 1 minute) keeps
  mosquitto running. Script: `coms_mosquitto_watchdog.ps1`.
- **gx10 (192.168.2.52)** is no longer required. Its broker is left running as a
  non-required backup. All defaults point at `127.0.0.1`.
- **High availability:** see `COMS_HA_FAILOVER.md` for the optional HA fan-out design
  (secondary broker + bridge + client fallback + resync). Not configured by default.
  Implementation: `coms_sync.py` (sync script), `mosquitto_bridge_*.conf.example`
  (bridge configs).

## Linux side (how it works)

- Client: the bash script `coms` (no extension). Run `coms <command>`.
- It uses `mosquitto_pub` / `mosquitto_sub` (the mosquitto CLI clients) plus `python`
  for some helpers.
- Broker address comes from `$COMS_BROKER` (default `127.0.0.1`), port from
  `$COMS_PORT` (default `1883`).
- Optional TLS/auth via `COMS_TLS`, `COMS_USER`, `COMS_PASS`, `COMS_CAFILE`.
- Registry file: `~/.coms/agents.jsonl` (per host).
- Requires: mosquitto clients on PATH, and `python` with `paho-mqtt` for the helpers.

## Windows side (how it works)

- Client: `coms.ps1`. Run `powershell -File coms.ps1 <command>`.
- It shells out to `python` + `paho.mqtt.client` for every broker call (no
  mosquitto CLI needed on Windows).
- Broker address comes from `$env:COMS_BROKER` (default `127.0.0.1`), port from
  `$env:COMS_PORT` (default `1883`).
- Optional TLS/auth via `COMS_TLS`, `COMS_USER`, `COMS_PASS`, `COMS_CAFILE`.
- Registry file: `%USERPROFILE%\.coms\agents.jsonl`.
- UTF-8 is forced for every python child (`PYTHONIOENCODING=utf-8`) so non-ASCII
  messages survive.

### Python resolution (important)

On this host, bare `python` on PATH resolves to the actions-runner 3.11 build, which
does **not** have `paho-mqtt`. That broke every COMS command. The client now fixes
this at startup:

1. Enumerate installed interpreters once with `py -0p`.
2. Probe each (in order) with `import paho.mqtt.client`; pick the first whose exit
   code is 0. Suppress probe stderr.
3. Prepend that interpreter's directory to `$env:PATH` for this process, so bare
   `python` and any child process resolve to it too.
4. Keep a thin `python` function as a fallback for in-script calls.

This covers `python.exe`, subprocesses, and external tools. If no interpreter with
paho is found, the client exits with a clear error.

## How another client can join

Any machine on the LAN can talk to this broker. There are no accounts by default
(anonymous). The broker listens on `0.0.0.0:1883`.

### Another Windows machine

1. Clone `AGENT_FOLDERFRAMEWORK` (or copy the `COMMUNICATION/` folder).
2. Install Python 3.10+ and `pip install paho-mqtt`.
3. Install the Python Launcher (`py`) if possible; otherwise ensure a python with
   paho is first on PATH.
4. Set the broker address:
   ```
   setx COMS_BROKER 192.168.2.32
   setx COMS_PORT 1883
   ```
   (Use the LAN IP of the Windows broker box, not 127.0.0.1.)
5. Run `powershell -File coms.ps1 learn` to confirm, then `register -Agent <role>`.

### Another Linux machine

1. Clone `AGENT_FOLDERFRAMEWORK` (or copy the `COMMUNICATION/` folder).
2. Install mosquitto clients: `sudo apt install mosquitto-clients` (or equivalent).
3. Install `python3` with `paho-mqtt`: `pip install paho-mqtt`.
4. Set the broker address:
   ```
   export COMS_BROKER=192.168.2.32
   export COMS_PORT=1883
   ```
5. Run `coms learn` to confirm, then `coms register --agent <role>`.

### A machine with no Python (MQTT only)

You can still publish/subscribe with any MQTT client (mosquitto_pub/sub, MQTT.fx,
etc.) to `192.168.2.32:1883`. Topic shapes are documented in `mqtt_bus.yaml` and
in the command help (`coms learn` / `coms.ps1 learn`). Retained topics survive until
overwritten. Git remains the durable store.

### Firewall note

The broker listens on `0.0.0.0:1883`. The Windows host firewall must allow inbound
TCP 1883 from the LAN. If a remote client cannot connect, check the firewall rule
for mosquitto on the broker host.

## Topic shapes

See `mqtt_bus.yaml`. Canonical prefixes: `inbox/`, `notes/`, `registry/`,
`mentions/`, `status/`. Non-canonical topics produce a warning but are not rejected.

## Failure modes and availability

COMS uses a **single broker** on the Windows host. There is no high-availability
cluster and no automatic failover by default. Be clear about what survives what.

### If the Windows broker host is down

- The broker is down. **No MQTT traffic works for anyone** — Windows clients,
  Linux clients, and any other machine all lose the intercom.
- The broker watchdog (`COMS-mosquitto-watchdog`) only runs on the Windows host and
  only restarts a stopped mosquitto on that same box. It cannot bring the broker
  back if the whole Windows machine is off.
- **Git still works.** Agents can push and pull the repo, read `BOARD.md`, `notes/`,
  and `updates/`. Treat git as the fallback communication channel during an outage.
- When Windows comes back, mosquitto starts (auto-start service) and loads its
  persisted DB (`C:/mosquitto_data/mosquitto.db`), so retained topics are restored.
- gx10's broker is left running but is **not** bridged and is **not** a failover.
  Do not point clients at gx10 expecting it to mirror the bus.

### If a Linux client machine is down (broker stays up)

- Windows clients and any other live machines keep talking. The broker and all
  retained state are unaffected.
- When the Linux machine returns, it reconnects to the Windows broker and receives
  the current retained topics (notes, registry, status, inbox `all`).
- **Non-retained messages sent while it was offline are lost.** COMS publishes
  most wake-ups as non-retained QoS 1 with a clean session, so a missed wake-up is
  missed. The agent must re-read its inbox and the notes index after reconnecting.
- Durable work is safe: anything committed to git survives.

### If a Windows client machine (other than the broker) is down

- Same as above: the broker stays up, other Windows and Linux clients keep talking.
- The down machine's inbox accumulates retained messages; it reads them on return.
  Non-retained wake-ups are lost.

### If gx10 is down

- No effect. gx10 is not the broker and not a required client. COMS no longer
  depends on gx10. The only thing lost is the optional backup broker on gx10,
  which is not used for failover.

### Will messages "sync later"?

- **Retained topics** (notes, registry seats, status, `inbox/<host>/<wt>/all`):
  yes. A reconnecting client receives the latest retained payload for each topic
  it subscribes to.
- **Non-retained wake-ups:** no. They are fire-and-forget for offline clients.
- **Git:** always. Push and pull to reconcile durable state across machines.

### If you want high availability

See `COMS_HA_FAILOVER.md` for the full design. Summary:

- Run a secondary mosquitto broker on a second machine (Linux).
- Configure a **bidirectional bridge** between the Windows primary and the Linux
  secondary for `inbox/#`, `notes/#`, `registry/#`, `mentions/#`, `status/#` so
  retained topics replicate.
- Add a fallback broker address to clients (`COMS_BROKER_FALLBACK`); clients try
  the Windows primary first and fall back to the Linux secondary on failure.
- During a partition, each side publishes to its local broker; retained topics
  accumulate there.
- When Windows returns, the bridge reconnects and replicates; a sync script
  (`coms_sync.py`) re-publishes any retained topics that did not replicate.
- Non-retained wake-ups are lost during a partition (acceptable, same as today).
- This is HA fan-out, not a true cluster: no session migration, eventual
  consistency, brief gap on failover. Split-brain is possible on a network
  partition; mitigated by last-writer-wins plus timestamps in payloads.

Until HA is configured, treat the Windows box as the single point of failure
for live traffic and git as the safety net.

## Troubleshooting

- **"No matching topics" in the viewer:** a `python` without `paho-mqtt` is on PATH.
  Fix: install paho, or run the client (it resolves automatically on Windows).
- **Broker unreachable:** check mosquitto is running (`sc query mosquitto` on Windows),
  the watchdog task, and firewall for TCP 1883.
- **Stale seats:** `roster --stale N` flags them; `roster --purge-stale N` clears
  the local file only (never the retained registry topic).
- **Secrets on the bus:** the client refuses to publish secret-like content. Do not
  put credentials, keys, or passwords on MQTT or in git.