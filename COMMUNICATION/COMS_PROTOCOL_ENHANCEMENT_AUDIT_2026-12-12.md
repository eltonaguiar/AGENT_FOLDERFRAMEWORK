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

---

## Envelope migration / sunset plan (2026-12-12)

PR #25 reviewer remediation re-audits the envelope (`-Envelope`) opt-in with a dated migration and sunset. The goal is a staged, rolling transition from raw-text payloads to a validated JSON envelope — never a hard cutover that breaks existing peers mid-flight.

| Phase | Date range | Behavior | -Envelope default |
|---|---|---|---|
| Phase 1: Dual-write | 2026-12-12 → 2027-01-15 | send may emit envelope; raw text still accepted by all peers | OFF |
| Phase 2: Default ON | 2027-01-16 → 2027-02-28 | all sends wrapped by default; raw-text receiving still supported | ON |
| Phase 3: Reject raw on coms/v2/ | 2027-03-01 | topics under coms/v2/ reject non-envelope payloads; legacy coms/v1/ still accepts raw | ON |
| Sunset: remove -Envelope flag | 2027-06-01 | flag removed; all COMS traffic must carry a valid envelope | mandatory |

> **ULID consideration:** Evaluated and rejected. The Crockford-base32 reference implementation maps byte-pairs (0–255) into a 32-character alphabet, causing index-out-of-bounds for indices ≥32 and producing invalid Base32. UUIDv7 adopted instead: time-sortable (48-bit ms prefix), globally unique, regex-validatable, green across Pester tests and the live 2-agent smoke test.

Notes:
- **Phase 1 (dual-write):** senders may opt into the envelope (`-Envelope [-Intent <intent>]`). Peers keep accepting raw text, so no consumer breaks. All current `listen`/`check`/`read`/`note` consumers remain untouched.
- **Phase 2 (default ON):** `send` wraps by default; raw-text *receiving* remains supported so slow-to-migrate peers keep working. Senders that do not want an envelope can still opt out during this window.
- **Phase 3 (reject raw):** topics under `coms/v2/` reject non-envelope payloads. The legacy `coms/v1/` namespace continues to accept raw text for backward compatibility.
- **Sunset (remove flag):** the `-Envelope` flag is removed; all COMS traffic must carry a valid envelope. This is the final, breaking step — scheduled deliberately far out (2027-06-01) so every peer has months of runway.

Validation gates for each phase:
- Pester suite (envelope helpers) must be green before merging a phase change.
- 2-agent live bus smoke (`coms_envelope_smoke.ps1`, guard `COMS_SMOKE=1`) must pass at Phase 1 and Phase 2.
- Readiness is reported by `envelope-readiness` (retained seat caps + notes/# envelope adoption thresholds) to gate Phase 2 entry.

*Migration section appended 2026-12-12 during PR #25 reviewer remediation.*

### Second-opinion addendum (g4f, 2026-12-12)

Independent review (g4f CLI, Pollinations provider) corroborates the envelope design and the dated four-phase plan as a pragmatic hardening path. It added two specific notes folded in here:

- **Sequence scope is per `(sender, topic)`, not global.** The per-sender `seq` in the envelope satisfies ordering and idempotency only if it is scoped to each `(from, topic)` pair, so two topics from one sender do not contend on a single counter. Document the `seq` scope as `(from, topic)` in `coms.ps1`'s envelope helper.
- **Dual-write failure observability.** During Phase 1, when `-Envelope` is enabled the sender must also log/emit a metric when the envelope-write path fails (so the dual-write does not silently degrade to raw, or vice-versa). The envelope dev should surface this as an `envelope-readiness` counter rather than swallowing the error.
- **Rollback must be possible before Phase 3 (reject raw on v2).** Keep `coms/v1/` raw-accepting until every consumer has migrated, so the v2 cutover can always be reverted.

*Addendum appended 2026-12-12 from g4f second opinion.*

### Implemented: persistent archiver + dead-letter queue (PR #26, 2026-12-12)

The g4f dual-write observability note above is now implemented. Two additive helpers plus
a subscriber subcommand land the observability without changing routing or payload format:

- **Add-ComsArchiveEntry / Resolve-ComsArchivePath** — durable append-only
  nvelope.log write hook. The rchiver subscriber tees every valid envelope here
  (COMS_ARCHIVE_DIR override; never %TEMP%), so traffic stays reconstructable after
  retained topics are overwritten (dual-write observability).
- **Add-ComsDlqEntry** — dead-letter dlq.log for unparseable / invalid-intent /
  non-envelope payloads with 	s, 	opic, eason, raw payload. Nothing is dropped
  silently.
- **coms.ps1 archiver [-Topic/-Agent/-Dir]** — subscriber loop (models listen) that
  routes valid envelopes to the archive and invalid ones to the DLQ.

Verified: PARSE_OK; Pester 22/22 (new Archive + DLQ block); live-bus smoke sent a valid
-Envelope to nvelope.log and non-JSON garbage to dlq.log (eason: unparseable-json).

The (from, topic) seq-scope doc note is separate and remains a follow-up: the current
helper uses a single per-process counter; scoping to (from, topic) will be applied in a
later phase change (Phase 2 entry gate). Rollback remains possible through Phase 3 because
v1 raw-accepting is kept until sunset.

*Implementation addendum appended 2026-12-12 with PR #26.*
