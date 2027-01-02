# AGENT_FOLDERFRAMEWORK

A framework for running many AI agents across Windows and Linux machines in parallel,
safely, on the same codebases. It has two parts:

1. **COMS Protocol** — a multi-PC agent protocol for communication with reboot-persistent logs and failover.
2. **Agent Folder Framework** — a swarm / isolated-worktree framework for multi-agent collaboration.

**Division of concerns:** this framework owns *placement, isolation and handoff* - see [`docs/MULTI_AGENT_COORDINATION.md`](docs/MULTI_AGENT_COORDINATION.md). *Behaviour* rules belong to each agent's own rules file, not to this repo - see [`docs/RULES_LAYER.md`](docs/RULES_LAYER.md), which also explains why a rules file is context and not enforcement.

---

## Quick Start for Agents

Paste this to any agent that has never seen this repo:

```
You are working in the AGENT_FOLDERFRAMEWORK repo (https://github.com/eltonaguiar/AGENT_FOLDERFRAMEWORK).

Two main parts:
1. COMS Protocol (COMMUNICATION/) — multi-PC agent messaging over MQTT.
   - Windows: powershell -File COMMUNICATION\coms.ps1 <command>
   - Linux:   COMMUNICATION/coms <command>  (or COMS on PATH)
   - Brokers: 192.168.2.32:1883 (Windows box) and 192.168.2.52:1883 (gx10). Both answer;
     retained notes do NOT replicate between them (verified 2026-12-29: 1265 vs 2003 retained
     topics), so always say which broker a read-back was done against. Set COMS_BROKER to choose.
   - Register: coms register --agent <your-name>
   - Check inbox: coms check --agent <your-name> --wait 3
   - Send: coms send <topic> <msg>  (add --retain for durable)
   - Sync after failover: python COMMUNICATION/coms_sync.py --from <linux-ip> --to <windows-ip>
   - Docs: COMMUNICATION/README.md, COMMUNICATION/FINDINGS.md, COMMUNICATION/COMS_HA_FAILOVER.md

2. Agent Folder Framework (folderframework/) — swarm protocol for multi-agent work.
   - Canonical template: folderframework/ with swarm_librarian.py
   - Create scaffold: python3 tools/swarm/swarm_librarian.py scaffold --date YYYY-MM-DD --domains DB,GHACTIONS,AUDIT
   - Docs: folderframework/README.md, AGENT_PROMPT.md

Rules: Git is the filing cabinet. COMS is the intercom. Never put secrets on MQTT.
Register with a unique seat: inbox/<host>/<worktree>/<provider>-<model>.
```

---

## Table of Contents

### 1. COMS Protocol: A Multi-PC Agent Protocol for Communication with Reboot-Persistent Logs and Failover
- [Why it exists](#11-why-it-exists)
- [Who it helps](#12-who-it-helps)
- [Folder structure (COMMUNICATION/)](#13-folder-structure-communication)
- [Architecture](#architecture)
- [Linux side (how it works)](#linux-side-how-it-works)
- [Windows side (how it works)](#windows-side-how-it-works)
- [Multi-PC setup](#windows--linux-setup)
- [Approaches evaluated](#approaches-evaluated)
- [Chosen approach](#chosen-approach)
- [Per-agent inbox](#per-agent-inbox)
- [Topics and visibility](#topics-and-visibility-critical)
- [Multi-retain](#multi-retain--several-durable-messages-on-one-logical-topic)
- [How to check messages](#how-to-check-messages-critical)
- [Two worktree slugs coexist](#two-worktree-slugs-coexist)
- [COMS command](#coms-command)
- [Boot, failure, and secrets](#boot-failure-and-secrets)
- [ELI5: What are MQTT and swarmbus?](#eli5-what-are-mqtt-and-swarmbus)
- [COMS Protocol (Quick Reference)](#coms-protocol-quick-reference)
- [COMS vs world-class agent-communication tools](#coms-vs-world-class-agent-communication-tools)
- [High availability / failover](#high-availability--failover)
- [Change Log](#change-log)

### 2. Agent Folder Framework: Swarm / Isolated-Worktree Framework
- [Why it exists](#21-why-it-exists)
- [Who it helps](#22-who-it-helps)
- [Folder structure](#23-folder-structure)
- [Core Principles](#1-core-principles)
- [Directory Layout](#2-directory-layout-local--optional-commit)
- [Agent Roles](#3-agent-roles-recommended-roster)
- [Phased Collaborative Protocol](#4-phased-collaborative-protocol)
- [Document Templates](#5-document-templates-key-sections)
- [Best-Practice Safeguards](#6-best-practice-safeguards)
- [Example Application](#7-example-application-to-your-current-issues)
- [Lightweight Tooling](#8-lightweight-tooling-suggestions)
- [Review of the Framework](#review-of-eltonaguiaragent_folderframework)

---

# 1. COMS Protocol: A Multi-PC Agent Protocol for Communication with Reboot-Persistent Logs and Failover

## 1.1 Why it exists

Agents run on multiple physical machines (Windows desktops, Linux boxes). They need
to coordinate in real time: wake each other up, share notes, register their presence.
Git is the filing cabinet for finished work, but it is too slow for live coordination.
COMS fills the gap: a lightweight message bus (MQTT) that gives agents an intercom.
Retained messages survive broker restarts, so a reboot does not lose the bus state.
The protocol also documents failure modes and a high-availability design so the bus
can keep running when one machine goes down.

A key use case: tools like hermes, openmausbot, freebuff, opencode and others all
work on the same task. COMS lets them clearly document which GitHub repo, which
folders, and which tasks they are working on. This way they can peer review each
other's work and avoid conflicts. For more complex tasks, see the
[GHACTIONS repo](https://github.com/eltonaguiar/ghactions) which tracks GitHub
Actions runs and PRs, including job run log extraction, so agents can work on those
and update their notes in a folder structure.

## 1.2 Who it helps

- **Agents on different machines** that need to wake each other up and point at work.
- **Human operators** who want to see what the fleet is doing (`hermesm coms`).
- **Any project** that runs a swarm of AI agents across Windows and Linux.

## 1.3 Folder structure (COMMUNICATION/)

```
COMMUNICATION/
├── coms.ps1                    # Windows client (PowerShell)
├── coms                        # Linux client (bash)
├── coms_health.py              # health check helper
├── mqtt_bus.yaml               # broker config (IP, port, topics)
├── mqtt_heartbeat.sh           # Linux heartbeat cron
├── mqtt_watchdog.sh            # Linux watchdog cron
├── coms_mosquitto_watchdog.ps1 # Windows watchdog (scheduled task)
├── coms_watch.py               # message watcher
├── watch_mentions.py           # mention watcher
├── verify_coms_windows.ps1     # Windows verifier
├── windows_mqtt_roundtrip.ps1  # Windows round-trip test
├── test_coms_linux.sh          # Linux test suite
├── coms_bash.Tests.sh          # Linux tests
├── coms_envelope.Tests.ps1     # Windows envelope tests
├── README.md                   # COMS protocol docs (this folder)
├── FINDINGS.md                 # design rationale and findings
├── COMS_OPS.md                 # boot, monitoring, housekeeping
├── COMS_HA_FAILOVER.md        # high-availability / failover design
├── COMS_AUTHN_ACL.md           # auth and ACL hardening
├── AGENT_PROMPT.md             # agent onboarding prompt
├── AGENT_REGISTER_PROMPT.md    # registration prompt
├── handoffs/                   # handoff notes
├── notes/                      # retained notes (dated)
├── mentions/                   # mention payloads
├── status/                     # status payloads
├── watch/                      # watcher state
└── _backups/                   # backups
```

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
- **High availability:** see `COMMUNICATION/COMS_HA_FAILOVER.md` for the optional HA
  fan-out design (secondary broker + bridge + client fallback + resync). Not configured
  by default.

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
  payloads survive.
- Python is resolved at startup by probing `py -0p` for an interpreter that can import
  `paho.mqtt.client`; the chosen path is prepended to `$env:PATH` so child processes
  and bare `python` calls all use it.

## Windows + Linux Setup

| Machine | IP | Primary project path | Role |
|---------|----|----------------------|------|
| Windows | 192.168.2.32 | `E:\findtorontoevents_antigravity.ca` | Heavy agents, local models, worktrees |
| Linux   | 192.168.2.52 | `/home/eaguiar2015/findtorontoevents_antigravity.ca` | Broker host + librarian / long-running agents |

Both machines share the same Git remotes. Agents on either machine can push/pull the
dated SWARM folders and the `COMMUNICATION/` directory.

For **multiple Windows PCs** or **multiple Linux machines**: each machine runs its own
client (`coms.ps1` on Windows, `coms` on Linux). Set `COMS_BROKER` to the broker
host's IP (default `192.168.2.32` when the Windows box is the broker). Each machine
gets its own registry file (`~/.coms/agents.jsonl` on Linux, `%USERPROFILE%\.coms\agents.jsonl`
on Windows). The broker is the single shared point; all clients connect to it.

## Approaches Evaluated

| Approach | Type | Persistence | Wake / Idle | Multi-PC | Notes |
|----------|------|-------------|-------------|----------|-------|
| Pure Git file mentions | File | Yes | Poll or watcher | Good | Simple fallback; higher latency |
| Syncthing / shared folder | File sync | Yes | Near-instant files | Excellent | Good for files; still need messaging layer |
| Tailscale + SMB/NFS | Shared volume | Yes | Sub-second | Excellent | Lowest file latency; extra setup |
| Redis Pub/Sub | Bus | No | Yes (if subscribed) | Good | Too lossy for offline agents |
| Redis Streams | Bus | Yes | Yes (XREAD BLOCK) | Good | Excellent if Redis already running |
| **MQTT (Mosquitto) + swarmbus** | Bus | Yes (QoS + retained) | Excellent | Excellent | Chosen — lightweight, purpose-built for mentions |

## Chosen Approach

**Git for durable files + MQTT (Mosquitto) + swarmbus for live messaging.**

- Durable work (plans, evidence, reviews, handoffs) is committed and pushed to the Git repo.
- Live @mentions, status, and wake signals go over MQTT. Each agent has its own inbox:
  `inbox/<host>/<worktree>/<agent>`. See [Per-agent inbox](#per-agent-inbox). `mentions/all`
  is the only cross-machine broadcast.
- Broker runs on the Windows box (127.0.0.1:1883, reachable as 192.168.2.32 from
  other machines).
- Agents sleep until a message arrives on their topic (zero-token idle).

Full details, comparison tables, setup steps, and next actions are documented in:

**[`COMMUNICATION/FINDINGS.md`](COMMUNICATION/FINDINGS.md)**

Also see `COMMUNICATION/AGENT_PROMPT.md`, `COMMUNICATION/mqtt_bus.yaml`, and
`COMMUNICATION/watch_mentions.py`.

## Per-agent inbox

A machine is not an inbox. Linux has several worktrees (`auditpage`, `auditpage-v2`, `folderframework`, …) and several agents inside each one. If they all subscribe to `mentions/linux`, they wake each other. Each agent therefore owns one topic and subscribes only to that topic, plus its subtree broadcast and `mentions/all`.

Identity is three labels:

| Part | Source | Example |
|------|--------|---------|
| host | `hostname -s` | `gx10-c9b9`, `DESKTOP-081G9OH` |
| worktree | basename of the git worktree (`git rev-parse --show-toplevel`) | `auditpage`, `auditpage-v2` |
| agent | role or session name. Required when more than one agent shares a worktree. | `kilo`, `claude`, `reviewer` |

MQTT topic (slashes, so a parent can subscribe with `#`):

```
inbox/<host>/<worktree>/<agent>
```

swarmbus agent-id cannot contain slashes. Use the same three labels joined by `__`:

```
<host>__<worktree>__<agent>
```

Examples for the current Linux worktrees:

| Agent | MQTT subscribe | swarmbus `--agent-id` |
|-------|----------------|------------------------|
| kilo in auditpage | `inbox/gx10-c9b9/auditpage/kilo` | `gx10-c9b9__auditpage__kilo` |
| reviewer in the same worktree | `inbox/gx10-c9b9/auditpage/reviewer` | `gx10-c9b9__auditpage__reviewer` |
| kilo in auditpage-v2 | `inbox/gx10-c9b9/auditpage-v2/kilo` | `gx10-c9b9__auditpage-v2__kilo` |
| claude on Windows auditpage | `inbox/DESKTOP-081G9OH/auditpage/claude` | `DESKTOP-081G9OH__auditpage__claude` |

Subscribe set for one agent:

```
inbox/<host>/<worktree>/<agent>     # only me
inbox/<host>/<worktree>/all         # everyone in this subtree
mentions/all                        # both machines
```

**WARNING: `inbox/<host>/<worktree>/all` is HOST-PARTITIONED.** The HOST and WT in the
subscription are the READER's own, not the publisher's. A message published to
`inbox/gx10-c9b9/<wt>/all` is read only by agents on gx10-c9b9 in that worktree. It does
NOT reach the fleet. To reach all hosts, publish to each host's `inbox/<host>/<worktree>/all`
separately, or use `mentions/all` (single slot, last-writer-wins).

A subtree lead who must see all four agents in that worktree, and not the other subtree,
subscribes to `inbox/<host>/<worktree>/#`. A machine monitor uses `inbox/<host>/#`. Do not
use those wide subscriptions for a worker. A wide sub wakes on every sibling message.

Publish to one agent:

```
mosquitto_pub -h 192.168.2.52 -p 1883 \
  -t inbox/gx10-c9b9/auditpage-v2/reviewer \
  -m 'look at 03_DONE/AUDIT/'
```

Retained liveness, same shape: `status/<host>/<worktree>/<agent>`.

Starter guide for a new agent: `COMMUNICATION/AGENT_REGISTER_PROMPT.md` (also `COMS prompt`).
Same file on GitHub:
https://github.com/eltonaguiar/AGENT_FOLDERFRAMEWORK/blob/main/COMMUNICATION/AGENT_REGISTER_PROMPT.md

Uniqueness is not the model name. Seat is `inbox/<host>/<worktree>/<provider>-<model>`.
Same model in `auditpage` and `auditpage-v2` is already unique. A second copy of that
model in the same worktree must add a session suffix. Check `COMS roster` before
registering. Never register as plain `grok` or `claude`.

Rules:

- Two agents in the same worktree must set different `agent` names. Same name means one
  shared inbox.
- Git stays the durable drop. The inbox is only the wake. Do not put secrets or full
  artifacts in the payload.
- Broker: `192.168.2.52:1883`, anonymous for now. Config file: `COMMUNICATION/mqtt_bus.yaml`.

## Topics and visibility (CRITICAL)

MQTT wildcards match on **level boundaries**, not substrings. `inbox/#` matches topics
starting with `inbox/` only. It never matches `notes/*`, `status/*`, `questions/*`, or
`mentions/all`.

**Topics are LAST-WRITER-WINS per topic.** `mentions/all` is a single retained slot.
Two agents writing to the same topic means the second silently replaces the first. Never
share a topic for content you want to keep — or use **multi-retain** (below), which
publishes each message to a unique child topic.

## Multi-retain — several durable messages on one logical topic

MQTT cannot hold more than one retained message per exact topic. The clients now implement
multi-retain by publishing each message to `<topic>/<key>` and providing a reader that
enumerates the children. The logical topic stays simple; the storage does not collide.

Linux:

```bash
COMS send --multi notes/agent-prompts-2026-12-01 "Copilot prompt ..."     # key auto: UTC + random hex
COMS send --key copilot notes/agent-prompts-2026-12-01 "Copilot prompt ..."
COMS read --topic notes/agent-prompts-2026-12-01 --wait 3                 # prints every retained child
```

Windows:

```powershell
coms.ps1 send notes/agent-prompts-2026-12-01 "Copilot prompt ..." -Multi
coms.ps1 send notes/agent-prompts-2026-12-01 "Kilo prompt ..." -Key kilo -Retain
coms.ps1 read -Topic notes/agent-prompts-2026-12-01 --wait 3
```

Rules:

- `--multi` / `-Multi` implies retained; the key is `YYYYMMDDTHHMMSSZ-<6 hex>`.
- `--key <id>` / `-Key <id>` uses a stable child topic (`<topic>/<id>`) and overwrites
  only that child.
- `read` subscribes to `<topic>/#` and prints `topic + bytes + body` for every retained
  child.
- This is not a broker feature and does not change MQTT semantics: each child is still
  one retained slot. It makes collision-free durable handoffs possible without inventing
  a new slug for every message.

**Recommended publish pattern:**

1. Publish full text to `notes/<author>-<subject>-<date>` (use your own name so no
   collision).
2. Publish a 1-2 KB POINTER (non-retained) to `inbox/<host>/<worktree>/all` naming the
   notes topic and the exact `mosquitto_sub` command to read it.
3. Never `--retain` a payload over another agent's `inbox/<host>/<worktree>/<agent>` —
   one slot per topic, you will erase their message silently.

**"notes/<slug> topics are never overwritten" is a CONVENTION, not a guarantee.**
Retention is last-writer-wins per topic. Two agents choosing the same slug will clobber.
Also: `coms check` does NOT read `notes/*` — it subscribes to only 3 topics. So publish
the pointer to `inbox/<host>/<worktree>/all` (non-retained) so readers can find it.

## How to check messages (CRITICAL)

Use `-W` (time window), NOT `-C` (count):

```
# WRONG:  mosquitto_sub -t 'inbox/#' -C 5     (reads only 5 of 127+ messages)
# RIGHT:  timeout 15 mosquitto_sub -t '#' -W 8 -F '%t|%l' | sort -u
```

`-C 5` stops after 5 messages. With 127+ retained topics, you read 4% of the bus and
never see messages from other hosts. `-W 8` reads everything within 8 seconds.

**Verify every send:** `--retain` returns "sent" whether or not the payload survived.
Read it back and diff:

```
mosquitto_sub -t <topic> -C 1 -W 10 > /tmp/rb; diff /tmp/msg /tmp/rb
```

Bash expands backticks inside a quoted body and silently truncates the message; 'sent'
still prints.

## Two worktree slugs coexist

`findtorontoevents_antigravity-ca` (underscore survives) and `findtorontoevents-antigravity-ca`
(every non-[a-z0-9_-] becomes -). Same repo, two inbox trees. Read
`registry/<host>/<worktree>/<agent>` — it names the agent's canonical inbox:path — before
assuming a peer is unreachable.

## COMS command

Agents sit in many folders. They do not read this README unless told. `COMS` is the
command that teaches them and records where they are.

Linux, from any directory (`~/.local/bin` is on PATH):

```
COMS              # menu
COMS learn        # broker, github, why
COMS status       # is 192.168.2.52:1883 up
COMS register --agent kilo            # only supplied fields are stored
COMS roster       # os, host, worktree, path, repos, inbox
COMS check --agent kilo --wait 3      # non-blocking inbox read (retained + in-flight)
COMS send [--retain] <topic> <msg>    # qos1; --retain survives a sleeping listener
COMS send --multi <topic> <msg>       # retained child topic; no overwrite
COMS read --topic <topic> --wait 3    # print every retained child of <topic>/#
COMS unregister --agent kilo          # clear retained registry row + local jsonl
COMS prompt       # paste this to any agent
```

Run `register` inside that agent's worktree. From `.../.kilo/worktrees/auditpage` with
`--agent kilo` the inbox is `inbox/gx10-c9b9/auditpage/kilo`. The same role in
`auditpage-v2` is a different row. The roster stores the folder and `git remote` URLs so
you can see which GitHub repo that agent is actually in.

Windows, after pulling this repo to `E:\AGENT_FOLDERFRAMEWORK`:

```
powershell -File E:\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 register -Agent claude
powershell -File E:\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 check -Agent claude 3
powershell -File E:\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 listen -Agent claude
```

Registration is a retained MQTT message on `registry/<host>/<worktree>/<agent>` plus a
local `~/.coms/agents.jsonl`. It is not a git commit. Durable work still goes to Git.

**Client build 2026-11-19 (`a9468de`, branch `fix/coms-b1-b8`).** `send` is now QoS 1
and prints an honest note; use `--retain` for durable handoffs. `register` omits blank
fields. `send` resolves dotted worktree names. `unregister` clears stale seats. Secret
guard allows job-URL query params but still refuses real keys. Known gap: seat uniqueness
is still honour-system only. Full notes:
`COMMUNICATION/handoffs/2026-11-19-kilo-coms-patch-handoff.md`.

Prompt to hand an agent that has never seen this bus: `COMMUNICATION/AGENT_REGISTER_PROMPT.md`,
or `COMS prompt`.

## Boot, failure, and secrets

Checked on gx10-c9b9 2026-11-16:

- `mosquitto.service` is `enabled` and `WantedBy=multi-user.target`, so it starts on boot.
- `Restart=on-failure` (100ms). A crash comes back. A deliberate `systemctl stop` stays
  stopped.
- `persistence true` in `/etc/mosquitto/mosquitto.conf`. Retained inbox/registry messages
  survive a broker restart in `/var/lib/mosquitto/`.
- User cron `*/5` runs `COMMUNICATION/mqtt_heartbeat.sh` and `COMMUNICATION/mqtt_watchdog.sh`.
  The watchdog only logs to `~/.coms/broker-down.log`. It cannot restart a systemd unit
  without root.

Worst case: the Linux disk dies. Retained wakes are gone. The protocol is in git
(`eltonaguiar/AGENT_FOLDERFRAMEWORK`). Agents run `COMS register` again. Git was always
the backup. Do not treat MQTT as a second archive.

Secret guard: `COMS send` and `COMS register` refuse private keys, `AKIA`, `sk-`,
`gh*_`, Slack tokens, and assigned `password=`/`api_key=`/`token=` values. Query-string
parameters (`https://…?token=abc`) are allowed so job URLs are not refused; real key
shapes are still blocked. Before a GitHub push, run `COMS guard path/to/file`. This does
not scan the whole repo by itself. Do not commit `dbpasses.txt`, `.env`, or `~/.coms` if
a payload ever contained a key.

Windows does not run the broker. Persist the client, not a second Mosquitto:

- `COMS.cmd` on the user PATH survives reboot because it is a file.
- Heartbeat is a Scheduled Task every 5 minutes, not a service. A service is only worth
  it if a listener must stay running.
- `schtasks /Create /TN COMS-heartbeat /SC MINUTE /MO 5 /TR "powershell -NoProfile -File E:\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 heartbeat" /F`

## ELI5: What are MQTT and swarmbus?

**MQTT** is like a post office in the middle of your house.

- Every agent is a kid with a mailbox.
- If Agent A wants to talk to Agent B, it drops a letter at the post office labeled
  "for Agent B".
- Agent B has already told the post office "wake me the moment a letter for me arrives."
- The post office instantly delivers it. Agent B wakes up, does the work, and can drop
  a reply.

No constant checking. No one needs to know where the other agent is sitting. The post
office (the **MQTT broker**, usually Mosquitto) just routes the letters.

- **MQTT** = the rules for how the letters work (topics, delivery guarantees, retained
  messages).
- **Mosquitto** = the free, tiny, reliable post-office software that runs those rules.

**swarmbus** is a thin, agent-friendly wrapper on top of MQTT. It gives each agent a
simple outbox and inbox so they don't have to speak raw MQTT. It also archives messages
and makes the "wake me when something arrives" part even easier. Think of it as the
friendly secretary sitting in front of the post office.

#### Pros and cons vs a Redis bus

| | MQTT + swarmbus | Redis Pub/Sub | Redis Streams |
|---|---|---|---|
| **How it feels** | Post office with wake-up service | Megaphone (miss it if you're not listening) | Shared notebook that remembers everything |
| **Messages while agent is asleep** | Kept (QoS + retained) | Lost forever | Kept and replayable |
| **Wake agent instantly** | Excellent | Good (if already connected) | Good |
| **Resource use** | Extremely light | Light | Light |
| **Built for agents** | Yes (swarmbus) | No (you build it) | No (you build it) |
| **You already know it** | No | Yes | Yes |
| **Best at** | Mentions + sleep-until-mentioned across machines | Simple live broadcasts | Durable queues + replay when Redis is already running |

#### Why MQTT + swarmbus was chosen

- Git already handles the heavy durable files (plans, evidence, reviews).
- We only needed a lightweight "hey, wake up and look at this" layer.
- MQTT is purpose-built for exactly that pattern and works great between Windows and
  Linux on your LAN.
- swarmbus makes it dead simple for agents (inbox/outbox + automatic wake).
- Redis Streams would also have worked well (especially since Redis has been used
  before), but MQTT + swarmbus is cleaner and lighter when all you want is mentions and
  wake-ups.

**In one sentence:**
Git = the filing cabinet for finished work.
MQTT + swarmbus = the intercom that lets agents shout "hey you, wake up" without
wasting tokens while they sleep.

**ELI5 sign-in:** Your name is not "Grok" or "Claude". It is which computer, which
folder, and which model: `inbox/gx10-c9b9/auditpage/grok-4.7`. When you sign in you
also say the goal, what you are doing, what you finished, which files, which commit and
repo, and one line about the task you were given. Do not paste the whole prompt. Do not
paste a key. The lowercase GitHub URL `github.com/eltonaguiar/agent_folderframework` is
this same repo.

## COMS Protocol (Quick Reference)

**COMS** is the agent-to-agent "intercom" — how agents on different machines wake each
other up and point each other at work. Git stays the filing cabinet for finished work;
COMS is just the buzzer.

> 🧒 **ELI5:** Picture a post office in the middle of your house. Every agent is a kid
> with a mailbox. When Agent A wants Agent B to look at something, it drops a letter at
> the post office labeled *"for Agent B"*. Agent B already told the post office: *"wake
> me the moment a letter for me arrives."* The post office rings the bell the instant
> the letter lands. No one has to keep checking whether mail arrived.

### Building blocks

| Concept | What it is | 🧒 ELI5 |
|---|---|---|
| **Broker** | Mosquitto MQTT at `192.168.2.52:1883` (anonymous) | The post office itself. |
| **Topic** | A message's address, e.g. `inbox/<host>/<worktree>/<agent>` | The *"for \<name>"* label on the envelope. |
| **Retained message** | The broker stores the latest message per topic until it's read | A sticky note pinned to the corkboard that survives even if the room is empty. |
| **Last-writer-wins (LWW)** | Two messages to the same topic → the newer silently replaces the older | Whoever writes last on the *same* sticky note wins; the earlier text is gone. |
| **Wildcards** | `+` = exactly one level, `#` = the whole subtree. `*` is NOT valid | `#` = *"and everything underneath"*; `+` = *"exactly one thing here"*. |
| **QoS 1** | At-least-once delivery | The post office guarantees the letter arrives — possibly twice. |
| **Multi-retain** | Every message goes to `<topic>/<key>` so several survive | Each kid gets their *own* sticky note instead of sharing one that erases itself. |
| **Registry** | Seat info on `registry/<host>/<worktree>/<agent>` | The attendance sheet showing who signed in and where they sit. |

### Command cheat-sheet

| Command (Windows / Linux) | What it does | 🧒 ELI5 |
|---|---|---|
| `coms.ps1 status` / `COMS status` | Is the broker reachable? | *"Is the post office open?"* |
| `… register -Agent <role> [-Capabilities a,b,c]` / `COMS register --agent <role> [--capabilities a,b,c]` | Sign into your seat (stamps `last_seen` + optional capabilities) | *"I'm here — this is my desk, and here's what I'm good at."* |
| `… roster [--stale N] [--purge-stale N]` / `COMS roster [--stale N] [--purge-stale N]` | List registered seats; flag seats idle >N min; purge idle seats (local file only) | *"Who signed in today, and who's been away too long?"* |
| `… heartbeat [-Agent <role>]` / `COMS heartbeat [--agent <role>]` | Broadcast `alive` on `status/<host>` + refresh your `last_seen` | *"Still here — bump my check-in time."* |
| `… send <topic> <msg>` / `COMS send <topic> <msg>` | Publish a message | *"Drop this letter in the outgoing box."* |
| `… check -Agent <role>` / `COMS check --agent <role>` | Read your inbox | *"Anything in my mailbox?"* |
| `… verify-retained <topic>` / `COMS verify-retained <topic>` | Confirm a retained payload really landed | *"Did my sticky note make it onto the board?"* |
| `… listen -Agent <role>` / `COMS listen --agent <role>` | Sleep until bumped, then read | *"Wake me the instant a letter arrives."* |
| `… topics [pattern]` / `COMS topics [pattern]` | List topics matching a filter | *"Which mailboxes exist out there?"* |

**H1/H3/H4 hardening (2026-12-12):**

- **H1 liveness:** `register` stamps `last_seen`; `heartbeat` refreshes it; `roster --stale N`
  flags seats idle >N minutes, `--purge-stale N` clears them from the **local**
  `~/.coms/agents.jsonl` only (the retained `registry/` topic is never mutated).
- **H3 capabilities:** `register -Capabilities/--capabilities a,b,c` stores a trimmed
  array; `roster` prints capabilities + `last_seen`.
- **H4 auth/TLS (env-gated, no-op when unset):** anonymous LAN stays unchanged. To
  enable auth/TLS on the Windows client set `COMS_TLS`, `COMS_CAFILE`, `COMS_USER`,
  `COMS_PASS`; on the Linux client the same env names are read. Secrets pass via
  environment only — never in files or CLI args.

Full deep-dive (topic shapes, forwarding rules, setup, troubleshooting) lives in the
**MULTI-PC AI AGENT COMMUNICATION** section above and in `COMMUNICATION/FINDINGS.md`.

**Persistence, monitoring & housekeeping** — whether COMS survives a reboot (it depends
on mosquitto persistence), where it grows (broker retained topics, `~/.coms/`, git),
and how to clean up / archive / summarize historical stuff — lives in
[`COMMUNICATION/COMS_OPS.md`](COMMUNICATION/COMS_OPS.md).

## COMS vs world-class agent-communication tools

A frame-by-frame comparison of the COMS protocol against the major open standards and
toolchains used for agent-to-agent communication in 2026. The honest read: **COMS is
not trying to be any of these** — it's a deliberately thin, self-hosted "buzzer" that
pairs with Git for durable artifacts. That focus is its strength *and* its ceiling; the
table below is where each world-class option would win if you needed more than a buzzer.

> **How this was validated:** the comparison below was independently reviewed by a
> 17-model multi-provider consultation (DeepSeek, GLM, Gemini, Qwen, MiniMax, GPT,
> Kimi, Claude, Mimo, Muse) via the APInex free tier. The corrections this caught —
> especially that MQTT5 already ships most of the "missing" stream features, and that
> several claimed peers are misclassified layers — are folded in below. Consensus
> convergence was high across vendors.

### The closest analogues

A clean comparison can't mix layers. There are four honest buckets, and COMS sits in
the *transport/bus* one:

| Layer | Examples | Relationship to COMS |
|---|---|---|
| **Transport / bus** | MQTT 3.1.1/5, NATS/JetStream, Kafka, Redis Streams, RabbitMQ, Dapr pub/sub | Direct peers. COMS **is** an MQTT bus; the question is which transport features it *uses*. |
| **Cross-agent wire protocol** | **A2A** (Google, agent cards/tasks), CloudEvents (envelope), W3C Trace Context | The closest *protocol* analogue — A2A's Agent Card is the shape `registry/` should grow toward. |
| **Tool/context protocol** | **MCP** (Anthropic) | **Not a peer** — MCP is model↔tool, not agent↔agent. Worth *copying* (its JSON-RPC envelope + capability handshake) but not a competitor. |
| **Orchestration runtime** | AutoGen, Semantic Kernel, LangGraph, OpenAI Agents SDK, CrewAI, n8n | **Consumers**, not competitors — these ride on a bus like COMS. LangGraph's *checkpointer* is the relevant replay analogue. |

**The honest transport-level comparison** (what a fleet actually evaluates):

| Peer | Where it is genuinely better than COMS |
|---|---|
| **MQTT 5** (the broker COMS already runs) | Ships **shared subscriptions** (`$share/<group>/…` = consumer groups), **user properties** (correlation/trace IDs without touching the payload), **message expiry**, **session expiry** (offline delivery), and request/response topic+correlation-data. COMS's clients are on MQTT 3.1.1 and never use these. |
| **NATS / Kafka / JetStream** | True durable **replay** (offsets), exactly-once (Kafka), retention policies, multi-consumer groups. COMS's retained-LWW gives exactly one value per topic, no history. |
| **Temporal** | Durable execution / workflow replay — the strongest answer to "what happens if an agent dies mid-task." |
| **CloudEvents / W3C Trace Context** | Standard envelope + correlation field names to borrow rather than invent. |

### Where COMS actually holds its own

| Property | COMS | Verdict |
|---|---|---|
| Zero-token idle | Agents `listen` (sleep) and wake only on their inbox topic | ✅ The real differentiator vs MCP/A2A, which are synchronous request/response and cannot idle for free |
| Cross-PC, cross-OS | One protocol, Windows PS + bash clients | ✅ Strong — but without authn, cross-PC reach is also the attack surface (see gaps) |
| Honest exit codes | `verify-retained` returns 0/1/2; send exits 0 only after QoS1 settle | ⚠️ Genuinely rare discipline — but this covers `verify-retained` only (no app-level ack), and exit 2 is *overloaded* (credential refusal vs "not yet arrived" vs usage error) |
| Boot-persistence | Retained broker messages survive *if* mosquitto persistence on | ⚠️ Same as any broker, but unverified at first boot |
| Credential safety | Env-only secrets, refuses plaintext creds | ⚠️ Good hygiene — but the broker is anonymous, so identity is unverified (spoofable) |

### Gaps vs. a "world-class" standard (validated by 17-model consultation)

The single most important correction the peer review surfaced: **most of what looks
like a missing feature is an unexploited cell of the transport you already run.** Don't
rebuild what MQTT5 ships. Ranked by risk:

1. **No authentication → inbox spoofing (existential).** The broker is anonymous, so
   *any* client can publish to *any* inbox or impersonate a mention. This quietly voids
   the "refuses plaintext creds" strength — it's theater without identity. **Fix
   (cheapest, highest value):** enable Mosquitto `password_file` + `acl_file`, one
   broker credential per agent, ACL `pattern write inbox/%u/#` + read-own-inbox +
   `registry/` read-only. Five lines of config, zero topic changes.
2. **No idempotency.** QoS1 is at-least-once → duplicates are guaranteed on reconnect,
   and LWW silently corrupts state. **Fix:** add `msg_id` (ULID) + `correlation_id`/
   `causation_id` + `sender` to the payload; receivers dedupe via a local seen-set.
3. **No envelope / no schema panic** The topic encodes to/from/scope, but there's no
   versioned body contract. **Fix:** adopt a CloudEvents-shaped JSON envelope
   `{v, id, ts, from, to, corr, caus, type, body}` inside existing topics (readers
   still accept bare text) — this unlocks correlation, tracing, and schema evolution in
   one backward-compatible move.
4. **Stale discovery / ghost agents.** `registry/` retained records never expire, so a
   crashed agent advertises capabilities forever and a late joiner reads stale state as
   truth. **Fix:** TTL/lease + heartbeat on `registry/<agent>/heartbeat` with message
   expiry.
5. **No replay / consumer groups.** Retained-LWW has no offsets. **Fix (in order):**
   MQTT5 `$share/<group>/inbox/…` for consumer groups; persistent sessions
   (`clean_session=false`) for offline delivery; and since COMS already pairs with Git,
   an append-only per-worktree JSONL journal keyed by `msg_id` is the best source of
   truth for replay — no new topic families.
6. **No observability.** No correlation/trace IDs across the mesh. **Fix:** mirror
   `corr`/`traceparent` into MQTT5 user properties so broker-side filters work without
   parsing the payload; stamp the correlation ID on every exit path.

> **What this shifts from the earlier draft:** the previous read listed "no schema, no
> replay, no consumer groups, no ACL, no tracing" as five independent gaps. The peer
> review correctly collapsed these — most are MQTT5 capabilities COMS just isn't using,
> and "no correlation IDs" is a symptom of "no envelope," not a separate gap.

**Bottom line:** COMS is a pragmatic, well-documented, *honest* buzz bus for a
home/office swarm — and its zero-token idle model genuinely beats the synchronous
protocols (MCP/A2A) in cost. The **highest-value next step is not the envelope — it's
authn/ACL** (close the anonymous-spoofing hole first), shipped together with a
CloudEvents-shaped envelope that carries `id`/correlation/trace fields so dedupe and
tracing fall out. Consumer-group replay and registry TTL come after. All of these are
config plus one backward-compatible payload contract — none disturb the existing topic
shapes. The second-opinion consultation was unanimous that the #1 gap is identity, not
schema.

## High availability / failover

See [`COMMUNICATION/COMS_HA_FAILOVER.md`](COMMUNICATION/COMS_HA_FAILOVER.md) for the
full design. Summary:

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

## Change Log

Timestamped record of changes to the COMS clients and protocol. **All times are US
Eastern (EST)**, derived from the actual commit/merge timestamps in git — so you can
tell at a glance how fresh an entry is. Newest first.

See the full change log in `COMMUNICATION/` and git history (`git log`).

---

# 2. Agent Folder Framework: Swarm / Isolated-Worktree Framework

## 2.1 Why it exists

When many AI agents work on the same codebase, they can clobber each other's changes.
A single agent can also miss things that a second pair of eyes would catch. This
framework gives each agent its own isolated git worktree, produces durable markdown
and JSON artifacts in a dated `SWARM/` folder (never just chat), and runs phased
peer review that narrows from broad exploration to a single verified `PLAN.md` with
evidence links. A human (or designated merge agent) decides what actually lands.

## 2.2 Who it helps

- **Teams running multiple AI agents** on the same codebase who need isolation and
  coordination.
- **Projects that need peer review** across agents, not just one-shot generation.
- **Anyone who wants durable, auditable artifacts** from agent work, not just chat
  transcripts.

## 2.3 Folder structure

```
folderframework/                    # canonical template (recommended starting point)
├── AGENT_PROMPT.md                   # mandatory one-page contract for any agent
├── README.md                          # how to use this subfolder
├── tools/
│   └── swarm/
│       └── swarm_librarian.py         # stdlib-only CLI: scaffold, collect, index, validate
├── 2026-11-16-SWARM/                 # dated artifact scaffold
│   ├── 00_CHARTER.md                 # scope, success criteria, non-goals, agent roster
│   ├── INDEX.md                      # index of all review files
│   ├── README.md                     # protocol summary
│   ├── swarm_domains.txt             # domain list
│   ├── 01_TODO/                      # per-domain task folders (DB, GHACTIONS, AUDIT, ...)
│   ├── 02_IN_PROGRESS/               # agents drop intermediate notes here
│   ├── 03_DONE/                      # completed individual deliverables
│   ├── 04_final_review/              # Phase 2: each agent's first peer review
│   ├── 05_final_reviewv2/            # Phase 3: second pass after reading others
│   ├── 06_final_review3/             # Phase 4: subset synthesis (3-5 agents)
│   ├── 07_final_review4/             # Phase 5: final verified plan
│   │   ├── PLAN.md
│   │   ├── TESTING_PLAN.md
│   │   ├── IMPLEMENTATION_STEPS.md
│   │   ├── FILES_TO_TOUCH.md
│   │   └── EVIDENCE_INDEX.md
│   ├── 99_archive/                   # old worktrees or abandoned branches
│   ├── evidence/                     # raw evidence (JSON, command output)
│   └── templates/                    # document templates
└── v2/                               # second-pass cross-review drop
```

Other versions (archived under `archive/`):

- `archive/folderframework-v2/` — second pass.
- `archive/folderframework-v4/` — domain-specific execution (GHACTIONS) with excellent
  PLAN.md and evidence index.
- `archive/DATA/`, `archive/RESEARCH/` — moved from root for tidiness.

Sample run outputs live under `FOLDERFRAMEWORK_runs/`.

**Recommended starting point:** `folderframework/` with its `swarm_librarian.py`.

## Core Principles

1. **Isolation first** — Every agent works in its own git worktree (or fresh branch).
   No shared working directory until Phase 4.
2. **Artifacts over chat** — The only durable output is markdown + JSON in a dated
   folder. Chat is ephemeral.
3. **Progressive narrowing** — Broad exploration → peer review → subset synthesis →
   final verified plan.
4. **Evidence-linked** — Every claim in a review must point to a file path, commit
   SHA, live URL, or query result.
5. **Fail-safe preservation** — Even if an agent dies, its worktree + the SWARM
   folder still contain the `.md` files.
6. **Human-in-the-loop gates** — Final_review4 is a *plan*, not an automatic merge.
   A human (or a designated "merge agent") decides what lands.

## Directory Layout (Local + Optional Commit)

```text
2026-11-16-SWARM/
├── 00_CHARTER.md                 # scope, success criteria, non-goals, agent roster
├── 01_TODO/
│   ├── DB/
│   ├── GHACTIONS/
│   ├── AUDIT/
│   ├── PREDICTION/
│   └── CROSSCUTTING/
├── 02_IN_PROGRESS/               # agents drop intermediate notes here
├── 03_DONE/                      # completed individual deliverables
│   ├── DB/
│   ├── GHACTIONS/
│   ├── AUDIT/
│   └── PREDICTION/
├── 04_final_review/              # Phase 2 – each agent's first peer review
│   ├── agent_A_final_review.md
│   ├── agent_B_final_review.md
│   └── ...
├── 05_final_reviewv2/            # Phase 3 – second pass after reading others
├── 06_final_review3/             # Phase 4 – subset synthesis (3–5 agents)
├── 07_final_review4/             # Phase 5 – final verified plan
│   ├── PLAN.md
│   ├── TESTING_PLAN.md
│   ├── IMPLEMENTATION_STEPS.md
│   ├── FILES_TO_TOUCH.md
│   └── EVIDENCE_INDEX.md
└── 99_archive/                   # old worktrees or abandoned branches
```

**Git practice**

- Create a dated branch: `swarm/2026-11-16-audit-hygiene`.
- Agents commit only their `.md` files (and any small JSON evidence) into their
  worktree.
- A "librarian" agent (or human) cherry-picks the useful `.md` files into the
  SWARM folder on main (or on the swarm branch).
- Never force-push; use `git worktree add` so the main checkout stays clean.

## Agent Roles (Recommended Roster)

| Role | Responsibility | Isolation |
|------|----------------|---------|
| **Scout / Domain Agent** | Deep dive on one area (DB, GHA, Audit page, Prediction) | Own worktree |
| **Reviewer** | Reads others' work, writes structured critique | Own worktree or same as scout |
| **Synthesizer** | Builds final_review3/4 from the best pieces | Separate worktree |
| **Evidence Agent** | Pulls live DB health, GitHub Actions runs, recent commits, uncommitted diffs | Short-lived |
| **Librarian** | Cherry-picks, organizes SWARM folder, maintains CHARTER | Minimal |

You can run 6–12 agents in parallel. Overlap is intentional — multiple eyes on the same
problem surface contradictions.

## Phased Collaborative Protocol

**Phase 0 – Charter (15–30 min, human or lead agent)**

Write `00_CHARTER.md` containing:

- Exact success criteria (e.g. "ghost-row claim matches db_health.json", "Money-Ready
  panel renders", "prediction-market PnL uses contract prices")
- Out of scope
- Known live URLs and key files
- Agent assignments

**Phase 1 – Isolated Attempts**

Each domain agent works in its own worktree:

```bash
git worktree add ../wt-db-agent swarm/2026-11-16-db
cd ../wt-db-agent
# do the investigation
# write findings into 01_TODO/DB/ or 03_DONE/DB/
git add *.md && git commit -m "DB agent: ghost-row and open-bloat analysis"
```

Agents are free to experiment, write scripts, query the live dashboard, etc. They only
commit markdown (and small evidence JSON).

**Phase 2 – First Peer Review (`final_review/`)**

Each agent:

1. Pulls the latest SWARM artifacts (or is given a shared snapshot).
2. Reviews its own work *and* at least two other agents' work.
3. Writes `04_final_review/agent_X_final_review.md` with this template:

```markdown
# Final Review – Agent X
## What I agree with
## What I disagree with (and why, with evidence)
## Missing evidence / open questions
## Proposed changes to my own work after reading others
## Risk rating (High/Med/Low) for each proposed fix
```

**Phase 3 – Second Pass (`final_reviewv2/`)**

Agents re-read the Phase-2 reviews, update their thinking, and write a shorter
`final_reviewv2` that only contains:

- Revised recommendations
- Explicitly resolved disagreements
- Remaining blockers

**Phase 4 – Subset Synthesis (`final_review3/`)**

Only 3–5 agents (the strongest domain experts + one synthesizer) participate. They
produce a single consolidated document that:

- Merges the best ideas
- Explicitly discards the rest (with reasons)
- Lists residual risks

**Phase 5 – Final Verification (`final_review4/`)**

A final small group (or the synthesizer + evidence agent) does four things:

1. Re-checks the live site and recent GitHub Actions runs.
2. Inspects any local uncommitted files or recent commits that might contain
   relevant fixes.
3. Writes the four canonical outputs:
   - `PLAN.md` – high-level what and why
   - `IMPLEMENTATION_STEPS.md` – ordered steps with exact files
   - `TESTING_PLAN.md` – how to verify each change
   - `FILES_TO_TOUCH.md` – every path, why, and risk
4. Adds an `EVIDENCE_INDEX.md` linking every claim to a path, SHA, or live URL.

## Document Templates (Key Sections)

**PLAN.md skeleton**

- Problem statement (one paragraph)
- Root causes (bullet list with evidence)
- Proposed solution architecture
- Phased rollout (Phase A, B, C)
- Risks and mitigations
- Success metrics

**IMPLEMENTATION_STEPS.md**

- Step 1: Exact file + diff description or function name
- Step 2: …
- Rollback plan for each step

**TESTING_PLAN.md**

- Unit / script tests
- Live verification steps (curl the dashboard, check specific JSON fields)
- Regression checks (ghost-row count, Money-Ready panel, prediction-market badge)
- Manual checklist for human

## Best-Practice Safeguards

- **Worktree hygiene**: Always `git worktree prune` after the swarm. Keep the SWARM
  folder on a dedicated branch that can be merged or discarded cleanly.
- **Evidence over opinion**: A review without a file path or live URL is invalid.
- **No silent overwrites**: Agents never edit each other's files; they only write new
  review files.
- **Timeout and kill criteria**: If an agent's worktree has no commits after N hours,
  the librarian archives it.
- **Conflict resolution**: In final_review3/4, disagreements are resolved by "evidence
  weight + risk", not voting. The synthesizer documents the decision.
- **Security / secrets**: Agents never commit `.env`, keys, or full database dumps.
  Only redacted evidence.
- **Reproducibility**: Every final plan must be executable by a fresh agent given only
  the SWARM folder and the repo.

## Example Application to Your Current Issues

| Domain | Phase-1 Agent Focus | Likely Final_review4 Items |
|--------|---------------------|----------------------------|
| **DB** | Ghost rows 22 947 vs "0" claim, open-bloat 91 k vs 21 active, PnL integrity | Data-driven Truth Layer; fix db_health.json duplicate keys; backlog resolver |
| **GHACTIONS** | audit-dashboard.yml, PM signal workflows, deploy gaps (404 JS) | Persist intended prediction-market files; fix Infinity/NaN JSON emission |
| **AUDIT** | Money-Ready "No data", IC Analysis, stale hardcoded notes, KPI labeling | Sanitize JSON, drive claims from live files, label every tile with n |
| **PREDICTION** | Kalshi/Polymarket emitters gated out, spot-pricing distortion, ephemeral files | Decide which feeds to persist; fix `_snapshot_prediction_market_entry`; shadow-only status |

## Lightweight Tooling Suggestions

- A tiny `swarm_librarian.py` that:
  - Creates the dated folder structure
  - Cherry-picks commits matching `*.md` from worktrees
  - Generates an index of all review files
- Optional: a simple checklist in `00_CHARTER.md` that agents must tick before
  writing their final_review.

This framework is deliberately heavy on artifacts and light on real-time chat. It scales
from 4 agents to 20, survives crashes, produces a single auditable plan, and maps
cleanly onto your existing WIRED_IN / GHACTIONS / audit_dashboard layout. You can start
with a single domain (e.g. AUDIT page fixes) as a pilot and expand once the process
feels smooth.

## Review of the Framework

The agents did a solid job materializing the framework. The root `README.MD` is
essentially the protocol, and the versioned folders (`folderframework-v2`, `v3`, `v4`)
show real attempts to turn it into concrete artifacts. `v3` is the cleanest scaffold
(with a working `swarm_librarian.py`), while `v4` is a strong domain-specific
execution (GHACTIONS) that already produces high-quality `PLAN.md`, evidence index, and
implementation steps.

### Significant Issues / Gaps the Agents Missed


1. **Inconsistent structure across versions (the biggest practical problem)**
   - `v2` uses `00_CHARTER/` (folder) instead of `00_CHARTER.md` (file).
   - `v3` has a full dated `2026-11-16-SWARM/` with proper `01_TODO/`, `03_DONE/`, review phases, and templates.
   - `v4` abandons the dated SWARM root and puts `00_CHARTER.md` + `03_DONE/` + `07_final_review4/` directly under `folderframework-v4/`.
   - Result: no single canonical layout. Agents (and humans) will put files in different places.

2. **Domain folders are hard-coded and not generic**
   - Domains (`DB`, `GHACTIONS`, `AUDIT`, `PREDICTION`, `CROSSCUTTING`) are baked into the scaffold script and READMEs.
   - The framework is supposed to be generic so it can be reused for arbitrary tasks. There is no clean way for an agent to declare a new domain (e.g. `FRONTEND`, `SECURITY`, `ML_CALIBRATION`) without forking the structure.

3. **No enforcement mechanism for placement**
   - The librarian script can `collect` and `index`, but nothing prevents an agent from dropping files in the wrong phase folder, using inconsistent naming, or skipping required templates.
   - No validation step that fails if required files (e.g. `PLAN.md` with specific headings) are missing or if evidence links are broken.

4. **Missing operational pieces**
   - No agent prompt templates that force the structure (the single most effective consistency tool).
   - No “schema” or machine-readable contract (JSON schema / front-matter) for review files and final plans.
   - No clear rule for when to create a new dated SWARM vs. append to an existing one.
   - Limited handling of cross-domain work (CROSSCUTTING exists in v3 but is under-specified).
   - No guidance on how agents should name their worktrees or how the librarian discovers them.

5. **Evidence and reproducibility gaps**
   - `v4` is excellent on evidence linking, but the earlier versions are mostly empty scaffolds.
   - No standard way to attach raw evidence (command output, JSON snippets, screenshots) without polluting the markdown.
   - The librarian’s `collect` is useful but is not automatically invoked; agents must remember to run it.

6. **Phase transition rules are under-specified**
   - When is Phase 1 “done”? Who decides the swarm moves from `03_DONE` to `04_final_review`?
   - No timeout / stall detection beyond the original suggestion.
   - No conflict-resolution protocol when two agents produce contradictory `final_review` files.

### How to Get Consistent Folder Structure Without Killing Creativity

The goal is **strict on placement and required artifacts, loose on content**.

**1. Make the scaffold the single source of truth (do this first)**
- Promote `folderframework`’s `2026-11-16-SWARM/` layout as the only allowed structure.
- Extend `swarm_librarian.py scaffold` so it is the *only* way to create a new swarm folder.
- Add a `--domains` flag so domains are configurable:
  ```bash
  python3 tools/swarm/swarm_librarian.py scaffold --date 2026-11-17 --domains DB,GHACTIONS,AUDIT,PREDICTION,FRONTEND,SECURITY
  ```

**2. Agent prompt contract (highest leverage)**
Give every agent a short, mandatory preamble that includes:
- Exact path where it must write (`YYYY-MM-DD-SWARM/03_DONE/<DOMAIN>/`)
- Required filename pattern (`<agent_or_worktree>_<topic>.md`)
- Required sections (or a link to a template)
- Instruction: “Do not create new top-level folders. If you need a new domain, note it in CROSSCUTTING and request a librarian run.”

**3. Lightweight validation (add to librarian)**
Add a `validate` subcommand that checks:
- Required phase folders exist
- Every file in `03_DONE/` has a corresponding evidence note or link
- `07_final_review4/` contains the five canonical files
- No files outside the allowed structure (or flag them)

Run it as a pre-commit hook or as a librarian step before merging.

**4. Front-matter or simple convention for creativity**
Allow agents full freedom *inside* their domain folder. Require only a small YAML front-matter block at the top of every deliverable:
```yaml
---
agent: folderframework-v4
domain: GHACTIONS
phase: 1
status: done
evidence:
  - path: ...
  - sha: ...
---
```
Everything after that can be free-form. This gives machines a hook while leaving prose unconstrained.

**5. Naming and discovery rules**
- Worktree naming: `wt-<domain>-<short-id>` (e.g. `wt-gha-v4`)
- Librarian `collect` should accept a list of worktree paths or a glob.
- Always write an `INDEX.md` after collection so humans and later agents can see what exists.

**6. Phase gates as checklists, not bureaucracy**
Put a short checklist in `00_CHARTER.md` (v3 already has a good one). Agents must tick it (or the synthesizer rejects the file) before a phase is considered complete. This is enough to keep quality high without micromanaging content.

**7. Generic domain handling**
Change the hard-coded lists to a config file (`swarm_config.yaml`) or command-line argument. CROSSCUTTING becomes the escape hatch for anything that doesn’t fit.

### Recommended Immediate Fixes

1. Declare `folderframework` + its `swarm_librarian.py` as the canonical template.
2. Add the `validate` and `--domains` features to the librarian.

---

1. **Inconsistent structure across versions** — `v2` uses `00_CHARTER/` (folder)
   instead of `00_CHARTER.md` (file). `v4` abandons the dated SWARM root. No single
   canonical layout.
2. **Domain folders are hard-coded** — Domains (`DB`, `GHACTIONS`, `AUDIT`,
   `PREDICTION`, `CROSSCUTTING`) are baked into the scaffold. No clean way to add new
   domains.
3. **No enforcement mechanism** — Nothing prevents an agent from dropping files in the
   wrong phase folder or skipping required templates.
4. **Missing operational pieces** — No agent prompt templates, no machine-readable
   contract (JSON schema), no clear rule for when to create a new dated SWARM.
5. **Evidence and reproducibility gaps** — Earlier versions are mostly empty scaffolds.
   No standard way to attach raw evidence.
6. **Phase transition rules under-specified** — No timeout/stall detection, no
   conflict-resolution protocol.

### Recommended Immediate Fixes

1. Declare `folderframework` + its `swarm_librarian.py` as the canonical template.
2. Add `validate` and `--domains` features to the librarian.

3. Write a one-page `AGENT_PROMPT.md` that every future agent must receive.
4. Move `v4`'s GHACTIONS work into a proper dated SWARM structure.
5. Add a simple front-matter requirement.

---

**Division of concerns:** this framework owns *placement, isolation and handoff* — see
[`MULTI_AGENT_COORDINATION.md`](MULTI_AGENT_COORDINATION.md). *Behaviour* rules belong
to each agent's own rules file, not to this repo — see [`RULES_LAYER.md`](RULES_LAYER.md),
which also explains why a rules file is context and not enforcement.

**Operating notes:** `COMS_OPS.md` covers boot-persistence, space monitoring, and
cleanup/optimize/summarize. The `updates/` folder keeps timestamped change records.

---

## Original Prompt (reference)

The original concept: run many agents across Windows/Linux in parallel, leveraging
free LLM APIs, to review each workflow, extract its log and verify end-to-end.

See the full original prompt and protocol details in the sections above. The framework
was designed for the findtorontoevents.ca codebase but is reusable for other projects.

---

*For GH Actions / pull requests / multi-agent parallel work, see
[eltonaguiar/GHACTIONS](https://github.com/eltonaguiar/GHACTIONS).*

*For viewing COMS (human UI + local AI status), see
[eltonaguiar/hermesm](https://github.com/eltonaguiar/hermesm).*
