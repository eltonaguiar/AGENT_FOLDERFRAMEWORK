# COMS High Availability / Failover Design

## Goal

If the Windows broker host goes down, Linux hosts (and any other clients) should still be
able to communicate over COMS. When Windows comes back, the latest notes and state
re-sync to the Windows broker.

## What we learned (research)

- **A mosquitto bridge alone is NOT failover.** A bridge is a broker-to-broker client
  link. The two brokers stay independent and do not share session state. Bridges have no
  built-in failover and can create message loops or duplicates if misconfigured.
  (DeepSeek review; stackharbor.com "Mosquitto MQTT cluster bridging".)
- **Bridges ARE used for HA fan-out:** primary broker + secondary broker, devices
  configured with a fallback address list. The bridge replicates retained messages so
  that when the primary is down, the secondary already has them. There is a brief gap
  during failover and message ordering is not guaranteed. This is an accepted trade-off
  for COMS. (stackharbor.com; scadaprotocols.com redundancy guide.)
- **Active/passive with a virtual IP (Keepalived)** is the simplest HA pattern for
  Mosquitto: primary handles traffic, secondary monitors health via VRRP and takes the
  VIP on failure. (aletheiatech.net; scadaprotocols.com.)
- **Client-side failover** (clients know primary + secondary endpoints and rotate) is
  the other common pattern. State is not shared between brokers; clients must reconnect.
  (connectmq.com; HiveMQ HA guide.)
- **Mosquitto does not cluster natively.** True clustering (shared state, session sync)
  requires Pro Mosquitto (Cedalo) or a different broker (EMQX, HiveMQ, Coreflux).

## COMS-specific facts that shape the design

- COMS uses retained topics for notes, registry, status, and `inbox/<host>/<wt>/all`.
- COMS uses non-retained QoS 1 wake-ups (fire-and-forget for offline clients).
- Git is the durable store; MQTT is the intercom.
- Last-writer-wins semantics on retained topics are already accepted (Ch5/7).

## Proposed design: HA fan-out (bridge + client fallback + resync)

This matches the well-known "HA fan-out" pattern. It is not a true cluster, but it
gives COMS the resilience we need with the brokers we already run.

### 1. Brokers

- **Primary:** Windows box, `192.168.2.32:1883` (existing).
- **Secondary:** Linux box, run mosquitto always-on (new, must be installed).

### 2. Bridge (Windows <-> Linux)

Configure a **bidirectional mosquitto bridge** between the two brokers for these topic
prefixes:

- `inbox/#`
- `notes/#`
- `registry/#`
- `mentions/#`
- `status/#`

Bridge settings (both directions):

- `bridge_protocol_version mqttv5` (or mqttv311 if needed)
- `cleansession false`
- Bridge QoS 1 for retained replication.
- Set a unique `local_clientid` per direction to avoid loops.
- `try_private true` so the bridge can detect and avoid message loops.
- Persistence on on both brokers (already on for Windows; enable on Linux).

The bridge replicates **retained messages** when both brokers are up. It is eventually
consistent: there is a brief gap during failover, and a message published right before
a crash may not reach the other broker.

### 3. Client failover

Add a fallback broker to the clients:

- `COMS_BROKER` = primary (Windows IP, default `192.168.2.32`).
- `COMS_BROKER_FALLBACK` = secondary (Linux IP, optional).
- Client connects to primary first. On connection failure or timeout, it connects to
  the fallback. It retries the primary periodically (e.g. every 60 s) and switches
  back when it is reachable.

Both `coms.ps1` and `coms` need this logic. Keep it simple: try primary, on failure
try fallback, retry primary in the background.

### 4. During a partition (Windows down)

- Windows clients are down with the box.
- Linux clients connect to the Linux broker (fallback). They publish wake-ups and
  notes there. Retained topics accumulate on the Linux broker.
- Non-retained wake-ups sent during the partition are lost for anyone offline
  (acceptable, same as today).

### Client failover with circuit breaker

Clients implement a simple circuit breaker:

1. **Closed (normal):** client connects to primary (Windows). On connection
   failure, increment failure counter.
2. **Open (failover):** after 3 consecutive failures, switch to fallback (Linux).
   Keep probing primary every 30s with exponential backoff.
3. **Half-open (recovery):** on primary probe success, send one test message,
   verify ack, then switch back to primary.
4. **Health probe:** test create/read/rename/delete on the broker (not just
   "is the port open"). A broker that accepts connections but cannot publish
   is unhealthy.

### Idempotency on reconnect

To avoid duplicate processing after a failover:

- Each COMS message should carry a `msg_id` (ULID or UUID) in the payload.
- Receivers maintain a local seen-set (in `~/.coms/seen_ids.jsonl`) and skip
  already-processed `msg_id` values.
- The sync script (`coms_sync.py`) uses topic-level last-writer-wins, so
  duplicate retained topics are naturally deduplicated by topic name.

### Dead-letter for failed messages

If a message cannot be published after max retries (e.g., broker down during
the entire retry window), write it to `~/.coms/dead_letter/` as a JSON file
with the topic, payload, timestamp, and error. A later sync or manual review
can replay these.

### 5. On Windows return (re-sync)

When Windows comes back:

1. Mosquitto starts (auto-start service) and loads its persisted DB.
2. The bridge reconnects and replicates retained topics from Linux to Windows (and
   vice versa). Most state merges automatically.
3. For any retained topic that did not replicate (bridge gap), run a **sync script**
   that reads all retained topics from the Linux broker and republishes them to the
   Windows broker. Last-writer-wins on conflicts (by topic name; timestamp in the
   payload can be used to pick the newer one if needed).
4. Clients switch back to the primary.

The sync script is a one-shot Python script using paho: subscribe `#` on the Linux
broker with a wait window, collect retained payloads, then publish each to the Windows
broker with retain=True.

### 6. Split-brain mitigation

- Accept eventual consistency. COMS semantics (LWW retained, git durable) tolerate it.
- If both brokers are up but the network between them is down, both may accept
  writes to the same topic. On reconnect, the bridge overwrites with last-writer-wins.
  To reduce risk, keep the bridge's QoS at 1 and rely on timestamps in note payloads
  for human review.
- Do not run two primaries with a shared VIP unless you also add quorum (etcd/Keepalived).
  For COMS's scale, the simpler "primary + fallback + bridge + resync" is enough.

## Implementation status

Implemented in this repo (branch `swarm/coms-ha-impl`):

- `coms_sync.py` — sync script that reads all retained topics from the source
  broker and republishes them to the target broker (last-writer-wins). Supports
  `--from`, `--to`, `--port`, `--wait`, `--all`, `--dry-run`. Filters to canonical
  COMS prefixes by default.
- `mosquitto_bridge_linux.conf.example` — bridge config for the Linux secondary.
- `mosquitto_bridge_windows.conf.example` — bridge config for the Windows primary.

Implemented:

- Client fallback logic in `coms.ps1` and `coms` (COMS_BROKER_FALLBACK retry with
  30s cooldown state file).
- `mqtt_bus.yaml` fallback address field (`fallback_broker`, `fallback_port`).
- Automated test: `COMMUNICATION/test_failover.py` (see below).

Not yet implemented (future work):

- mosquitto on Linux secondary + bridge config (deployment steps remain).
- Authn/ACL and message envelope are optional.

## Implementation steps (remaining)

1. Install mosquitto on the Linux box (`sudo apt install mosquitto`).
2. Enable persistence on Linux (`persistence true`, `persistence_location /var/lib/mosquitto/`).
3. Add bridge config on both brokers (see the `.conf.example` files). Restart both.
4. Update `coms.ps1` and `coms` to support `COMS_BROKER_FALLBACK` and retry logic.
5. Update `mqtt_bus.yaml` and README with the fallback address.
6. Test: stop Windows broker, verify Linux clients still talk; restart Windows, run
   `python coms_sync.py --from <linux-ip> --to <windows-ip>`, verify retained
   topics merged.

## Limitations

- Not a true cluster: no session migration, no synchronous replication, brief gap on
  failover.
- Non-retained wake-ups are lost during a partition.
- Split-brain possible if the network partitions (mitigated by LWW + timestamps).
- Requires mosquitto on both machines and a bridge config on both.

## References

- DeepSeek review (2026-12-23): bridge is not failover; use clustering or client
  reconnect + HA broker.
- stackharbor.com: "Mosquitto MQTT cluster bridging" — HA fan-out pattern.
- scadaprotocols.com: redundancy patterns table (bridging = loose, topic-scoped).
- connectmq.com: client-side failover, store-and-forward.
- aletheiatech.net: active/passive with Keepalived + VRRP.
- Cedalo: Pro Mosquitto Full Sync / Dynamic-Security Sync cluster modes.