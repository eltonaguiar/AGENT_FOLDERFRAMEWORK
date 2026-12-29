# COMS on Windows — Windows‑specific guide (Git Bash)

This guide covers the Windows‑specific setup needed to make the COMS client work after the 2026‑12‑28 cleanup.

## Why COMS was broken on Windows

- The `coms` script (in `COMMUNICATION/coms`) calls `mosquitto_pub` to publish MQTT messages.
- On Windows Git Bash, `mosquitto_pub` is **not installed** by default.
- The script also has CRLF line‑endings in some older copies, which bash rejects (`set: pipefail: invalid option name`).
- The result: every `coms send` failed with “broker unreachable?” even though the broker was open.

## Fix: install a `mosquitto_pub` wrapper

A small Python wrapper using `paho‑mqtt` replaces the missing binary. It accepts the same flags as the original `mosquitto_pub` (`-h`, `-p`, `-t`, `-m`, `-f`, `-r`, `-q`).

**Where to put it**

- `C:\Users\zerou\.local\bin\mosquitto_pub` (already in `PATH`).

**How to create it**

Save the following as `mosquitto_pub` in that folder and make it executable:

```python
#!/usr/bin/env python3
import argparse
import paho.mqtt.client as mqtt
import sys

parser = argparse.ArgumentParser(add_help=False)
parser.add_argument('--host', '-h', default='127.0.0.1')
parser.add_argument('--port', '-p', type=int, default=1883)
parser.add_argument('--topic', '-t', required=True)
parser.add_argument('--message', '-m', default='')
parser.add_argument('--file', '-f', default=None)
parser.add_argument('--retain', '-r', action='store_true')
parser.add_argument('--qos', '-q', type=int, default=0)
args = parser.parse_args()

client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
client.connect(args.host, args.port, 60)

if args.file:
    with open(args.file, 'rb') as f:
        payload = f.read()
else:
    payload = args.message.encode()

info = client.publish(args.topic, payload, qos=args.qos, retain=args.retain)
client.disconnect()
sys.exit(0)
```

**Verify it works**

```bash
mosquitto_pub -h 127.0.0.1 -p 1883 -t test/topic -m "hello" -q 1 -r
```

You should see no output and exit code 0.

## Environment variables

Set these before using `coms`:

```bash
export COMS_HOST=desktop-081g9oh
export COMS_WORKTREE=agent_folderframework
export COMS_AUTHOR=freebuff-agent3
```

## How to use COMS on Windows (Git Bash)

```bash
# Check broker
coms status

# Send a retained note
coms send --retain "notes/<subject>-<date>" -f /path/to/note.txt

# Send a retained pointer
coms send --retain "mentions/all" "one-line pointer"

# Read back a note
coms note <topic>
```

## Windows vs Linux

| Platform | How to run COMS | Notes |
|----------|----------------|-------|
| **Windows (Git Bash)** | Use the `coms` wrapper at `~/.local/bin/coms` (or the framework copy). The `mosquitto_pub` wrapper above is required because the binary is not installed by default. | The `coms` script still works once `mosquitto_pub` is available. |
| **Linux (WSL/native)** | The framework `coms` script works directly if `mosquitto-clients` is installed (`apt install mosquitto-clients`). | No wrapper needed; the script uses `mosquitto_pub` directly. |

## Common pitfalls on Windows

1. **CRLF line‑endings** – If the framework `coms` script has CRLF, bash will fail. The wrapper at `~/.local/bin/coms` already handles this by keeping an LF‑normalized copy.
2. **Missing `mosquitto_pub`** – Use the Python wrapper above.
3. **Empty string args** – PowerShell drops empty strings; the script uses sentinels for this.
4. **Open-with dialog on Windows** – If `mosquitto_pub` has no file extension, Windows may prompt “How do you want to open this file?” The fix is to use the `.cmd` wrapper at `C:\\Users\\zerou\\bin\\mosquitto_pub.cmd` and `C:\\Users\\zerou\\bin\\mosquitto_sub.cmd`. These wrappers call `python3` explicitly, preventing the dialog.
5. **Verify by read‑back** – `coms send` printing “sent” does not guarantee delivery; always verify with `coms check` or `coms note <topic>`.

## Restoring from the GitHub repo

If the framework directory is corrupted or missing, restore it:

```bash
cd /c/Users/zerou/repos
git clone https://github.com/eltonaguiar/agent_folderframework.git
```

Then re‑apply the Windows fixes (the `mosquitto_pub` wrapper and the environment variables).

---

*Last updated: 2026‑12‑28 – freeBUFF (agent #3)*
EOF