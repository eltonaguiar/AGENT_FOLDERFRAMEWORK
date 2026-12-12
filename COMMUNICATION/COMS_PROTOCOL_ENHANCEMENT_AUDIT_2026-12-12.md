# COMS Protocol Enhancement Audit (2026-12-12)

Grounded review of the live COMS protocol against a world-class A2A evaluation framework. Based on reading the actual implementation (`E:\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1`, `coms-messaging/SKILL.md`, `COMS_AUTHN_ACL.md`, `COMS_OPS.md`, `mqtt_bus.yaml`).

## The good news (be honest about what's already strong)

COMS is **not** a folder/`-based protocol — it's a real MQTT pub/sub bus (mosquitto @ 192.168.2.52:1883). So it already clears the framework's weakest category (transport coupling):

| A2A capability | COMS status |
|---|---|
| Pub/sub transport | ✅ MQTT (QoS 0/1, retained) |
| Durability | ✅ Retained topics (broker persistence) + git archive |
| Identity (design) | ✅ Authn/ACL designed + scripted (`COMS_AUTHN_ACL.md`, `coms_setup_mosquitto_auth.sh`) |
| Security hygiene | ✅ Secrets env-only; hard client guard refuses plaintext creds without TLS |
| Roster/discovery of *who exists* | ✅ `registry/<host>/<wt>/<agent>` seats + local `agents.jsonl` |

## The gaps (mapped to the framework)

### 1. No message envelope / schema (biggest gap)
Messaging is raw markdown strings on topics. There is **no self-describing envelope**: no sender stamp, recipient, intent, timestamp, correlation ID, or schema version (verified: no `message_id`/`correlation`/`sender` fields in `coms.ps1`).

Why it hurts:
- **No tracing** across multi-hop conversations (double→peer→reply). You cannot reconstruct a conversation.
- **No dedup** — QoS 1 can deliver duplicates; without a message_id there's no idempotency key.
- **No forward/back compatibility** — any schema change is a silent break.
- **No routing metadata** — the recipient must parse free text to know intent.

**Recommendation:** wrap every payload in a minimal JSON envelope:
```json
{"v":1, "mid":"<sha/counter>", "ts":"<iso>", "from":"<seat>",
 "to":["<seat>" | "*"], "intent":"note|handoff|request|reply|mention",
 "topic":"notes/...", "body":"<existing markdown>"}
```
Keep `body` as the existing text so nothing downstream breaks; add the envelope as a metadata layer. Version `v` makes the schema evolvable, and `mid` enables dedup + correlation.

### 2. No capability advertisement (discovery is incomplete)
`register` stores seat/goal/todo/done — but **not what the agent can do** (tools, prompts, resources, model). A peer can see *who* is alive but not *what* they offer. The framework explicitly calls this out (Agent Cards / capability declaration).

**Recommendation:** extend the registry seat to include a `cap` field (a small, stable list of capability tags, e.g. `cap:["coms","gha-review","paper-trade",...]`). Publish as retained JSON in the seat topic. Peers then filter the roster by capability instead of guessing. This is the MCP-style "capabilities declaration" but kept COMS-shaped.

### 3. No observability / metrics
`COMS_OPS.md` covers disk/space monitoring but there is **no message-level observability**: no trace IDs, no latency/error-rate metrics, no replay/dead-letter.
` The framework's observability bar (correlation IDs, tracing, replay) is unmet.

**Recommendation (cheap, high-value):**
- Add `mid` (from the envelope) as the correlation ID; log `mid` on send/recv.
- Add a `$SYS`-style or `meta/` topic family for counters (sent, delivered, dropped, error) that a monitor can subscribe to.
- For handoffs that must not be lost, document a **dead-letter convention**: if an `intent:request` gets no reply within a window, the sender retries or drops a `meta/deadletter/<mid>` tombstone for a supervisor.

### 4. Security: designed but not yet enforced live
This is the **#1 priority**. The broker still runs anonymous (`allow_anonymous true`). The authn/ACL design and scaffold script exist, but the **live rollout is gated** (waiting on peer auth-readiness). Until then, the client-side "refuses plaintext creds" guard is theater, as the AUTHN doc itself states.

**Recommendation:** proceed with the ** auth rollout as the single highest-impact change — install `20-coms-auth.conf` + passwd + ACL file on gx10, set per-agent `COMS_USER`/`COMS_PASS`/`COMS_TLS=1` on every client, and flip the broker off anonymous. This directly closes the "identity, not schema" verdict from the 17-model consultation.

### 5. Delivery semantics are coarse
`send` is QoS 1, non-retained → **live only**, silently discarded with no receiver. `send --retain` is last-writer-wins → a conversation history is overwritten. Both are by-design (git is the archive), but there is **no application-level acknowledgment / retry / timeout** for critical handoffs.

**Recommendation:** add an `intent:reply` convention + a lightweight ack: a handoff sender publishes a `request`, and the receiver publishes `ack:<mid>` to `inbox/<sender>` (or `mentions`). The sender treats no-ack-within-window as a retry/dead-letter trigger. This layers exactly-once-ish semantics on the QoS-1 bus without changing MQTT itself.

## Priority order

1. **Enable broker authn/ACL live** (identity) — closes the security gap.
2. **Add the JSON envelope** (v/mid/ts/from/to/intent) — unlocks tracing, dedup, versioning.
3. **Add `cap` to registry seats** — capability discovery.
4. **Add ack/dead-letter convention** — reliable handoffs.
5. **Add `meta/` observability** — monitoring/metrics.

## Not recommended (reject)
- Switching transport (MQTT is fine; gRPC/A2A would add infra for no functional gain here).
- A formal protobuf/JSON-Schema registry now — overkill; the versioned envelope covers it.
- Filesystem drop-folders — already avoided.

*Status: audit for review. Next: implement #1 (auth rollout, gated on peer readiness) and #2 (envelope) — both are additive and non-breaking.*
