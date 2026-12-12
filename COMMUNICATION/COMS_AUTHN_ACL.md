# COMS Authn + ACL Hardening (Broker Side)

> **Why this exists:** The 17-model second-opinion consultation (DeepSeek, GLM,
> Gemini, Qwen, MiniMax, GPT, Kimi, Claude, Mimo, Muse via APInex) converged on
> one verdict: COMS's **#1 gap is identity, not schema.** The broker currently
> runs `allow_anonymous true`, so *any* LAN client can publish to *any* inbox and
> impersonate any mention — which quietly voids the client-side
> "refuses plaintext creds" guard (it's theater without identity).
>
> This doc is the *server-side* fix. The client-side guard (`COMS_TLS` truthy
> check, exit 2) is already deployed in both clients; this closes the broker side.

## The problem

| Today | Why it's a hole |
|---|---|
| `allow_anonymous true` | Anyone on the network can `mosquitto_pub` to `inbox/<host>/<worktree>/<agent>` — spoofing a mention, a reply, or a "wake up" bell. |
| No `password_file` | No way to know *who* published. The client-side guard only checks env var presence *on the client* — it can't verify the peer. |
| No `acl_file` | Any authenticated (or anonymous) client can write to any topic, including another agent's `registry/` seat or inbox. |

The consensus fix: **enable broker auth (one credential per agent) and apply
least-privilege ACLs**, with zero changes to topic shapes and zero changes to how
agents address each other.

## What this does NOT do

- It does **not** change any topic shape, message format, or client command.
- It does **not** add TLS (that's a separate, orthogonal step — see the
  `COMS_TLS` handling in the clients). Authn here is broker-level username/password
  over the existing listener. **Transport encryption (TLS) is still strongly
  recommended** if you run this over anything but a trusted, isolated LAN.
- It does **not** make the bus tamper-proof between two authenticated agents that
  are allowed to message each other (e.g. an agent may still send a message to a
  peer's inbox — that's by design). It *does* prevent unauthenticated outsiders
  from doing so.

## The two parts

### 1. Require authentication (`password_file`)

Every COMS agent gets a broker account. The client already supports this via
`COMS_USER` / `COMS_PASS` env vars — you just have to set them when you run the
client (the client's hard guard requires `COMS_TLS=1` whenever creds are used,
so TLS must also be on — see below).

### 2. Apply least-privilege ACLs (`acl_file`)

Each agent should be able to:

- **read** the fleet state (`#`) so it can discover peers, notes, mentions;
- **write** to `mentions/all` (broadcast) and `notes/#` (durable notes);
- **write** to its own host's `status/<host>/#` (heartbeats);
- **write** to **its own** `registry/<host>/<agent>/#` seat;
- **write** to **its own** `inbox/<host>/<worktree>/<agent>/#`;
- **write** to `inbox/#` so it can message *other* agents (peer messaging is a
  core COMS feature).

This prevents an agent from clobbering another agent's registry seat or inbox
content while still allowing inter-agent messaging.

## The helper: `coms_setup_mosquitto_auth.sh`

This script generates the config and manages broker credentials. **Secrets are
never passed on the command line** — `mosquitto_passwd` prompts interactively.

```bash
# 1. Scaffold the staging config (conf.d snippet, empty aclfile, README)
coms_setup_mosquitto_auth.sh scaffold

# 2. Create a broker user for each agent (interactive password prompts)
coms_setup_mosquitto_auth.sh add-user kilo
coms_setup_mosquitto_auth.sh add-user nova

# 3. Regenerate the ACL from a roster file (one agent per line, # comments)
coms_setup_mosquitto_auth.sh render-acl /path/to/roster.txt

# 4. Inspect (names only -- never secrets)
coms_setup_mosquitto_auth.sh status
```

The script writes to a staging dir (default `/tmp/coms-auth-stage`, override with
`COMS_AUTH_DIR`) by **default** — it does not touch the live broker. Install:

```bash
sudo install -m640 20-coms-auth.conf /etc/mosquitto/conf.d/
sudo install -m640 passwd /etc/mosquitto/passwd
sudo install -m640 aclfile /etc/mosquitto/aclfile
sudo systemctl restart mosquitto
```

> ⚠️ **Restarting mosquitto with auth enabled will lock out anonymous clients**
> until they have credentials. Before you restart, every agent must have
> `COMS_USER`/`COMS_PASS` set (and `COMS_TLS=1`, per the client guard).

## What the generated config contains

`20-coms-auth.conf`:

```
allow_anonymous false
password_file /etc/mosquitto/passwd
acl_file /etc/mosquitto/aclfile
```

`aclfile` (per agent):

```
user kilo
  topic read #
  topic write mentions/all
  topic write notes/#
  topic write status/+/#
  topic write registry/+/kilo/#
  topic write inbox/+/kilo/kilo/#
  topic write inbox/#
```

(`+` is an MQTT single-level wildcard — it matches the host level, so this stays
correct across hosts. Set `COMS_BROKER_HOST` if you want to pin one host.)

## Verifying

```bash
# From the broker host, confirm the listener now rejects anonymous:
mosquitto_sub -h 192.168.2.52 -t '#' -W 1 ; echo "exit=$? (5 = forbidden)"
# With credentials:
mosquitto_sub -h 192.168.2.52 -u kilo -P '<pw>' -t '#' -W 1

# Confirm an unauthenticated publish is refused:
mosquitto_pub -h 192.168.2.52 -t 'inbox/foo' -m hi ; echo "exit=$?"
```

## Client-side note

Both clients already refuse to send credentials without `COMS_TLS` set to a
truthy value (`1`/`true`/`yes`/`on`) — the guard is in place. So to actually use
broker auth you must also enable TLS (set `COMS_TLS=1`, and `COMS_CAFILE` for a
custom CA). For a trusted LAN, TLS is optional but strongly recommended.

## Escalation / rollback

To roll back: remove `20-coms-auth.conf` from `/etc/mosquitto/conf.d/`, restart
mosquitto — the broker returns to anonymous. Keep the generated `passwd` and
`aclfile` around; they're harmless when not referenced.
