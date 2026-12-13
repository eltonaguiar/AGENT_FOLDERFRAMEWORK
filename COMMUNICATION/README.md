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
