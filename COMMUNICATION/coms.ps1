# Windows COMS. Same protocol as Linux `COMS`.
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 learn
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 register -Agent claude
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 roster
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 heartbeat
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 send <topic> <message>
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 guard [files...]
#   powershell -File %USERPROFILE%\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 listen -Agent <role>
param(
  [Parameter(Position=0)][string]$Command = "learn",
  [string]$Agent = "",
  [string]$Todo = "",
  [string]$Done = "",
  [string]$Goal = "",
  [string]$Files = "",
  [string]$Commits = "",
  [string]$Prompt = "",
  [switch]$Retain,
  [switch]$Force,
  [string]$WorktreeName = "",
  [switch]$NoNotes,
  [switch]$Dated,
  [string]$File = "",
  [string]$Key = "",
  [switch]$Multi,
  [Parameter(Position=1)][string]$Topic = "",
  [Parameter(Position=2)][string]$Message = "",
  [Parameter(ValueFromRemainingArguments=$true)][string[]]$Rest = @()
)
$Broker = if ($env:COMS_BROKER) { $env:COMS_BROKER } else { "192.168.2.52" }
$Port = if ($env:COMS_PORT) { [int]$env:COMS_PORT } else { 1883 }
$Reg = Join-Path $env:USERPROFILE ".coms\agents.jsonl"
# Windows PowerShell 5.1 defaults python stdout to the OEM/ANSI code page. A peer
# message containing a non-ASCII glyph (e.g. U+2212 minus) then crashes paho's
# print callback with UnicodeEncodeError and the check/listen output is lost.
# Force UTF-8 for every python child of this process.
$env:PYTHONIOENCODING = "utf-8"
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { $OutputEncoding = [Text.Encoding]::UTF8 } catch {}

function Slug([string]$s) {
  $t = $s.ToLower() -replace '[^a-z0-9_-]', '-'
  return $t.Trim('-')
}
function HostName {
  # COMS_HOST lets a machine declare a unique host segment (multi-PC setups,
  # cloned images with colliding computer names). Defaults to %COMPUTERNAME%.
  if ($env:COMS_HOST) { return (Slug $env:COMS_HOST) }
  return (Slug $env:COMPUTERNAME)
}
function Worktree {
  # B2: never trust the current directory alone. Order: explicit -WorktreeName,
  # then COMS_WORKTREE env, then the registry row for this agent on this host,
  # then the git toplevel, then the cwd. $script:WtSource is recorded so `check`
  # can print it — a seat derived from a home folder reads an inbox nobody
  # writes to and still exits 0.
  if ($WorktreeName) { $script:WtSource = "flag"; return (Slug $WorktreeName) }
  if ($env:COMS_WORKTREE) { $script:WtSource = "env"; return (Slug $env:COMS_WORKTREE) }
  $role = ""
  if ($Agent) { $role = Slug $Agent }
  if ($role -and (Test-Path $Reg)) {
    $cands = @()
    foreach ($line in (Get-Content $Reg)) {
      if (-not $line) { continue }
      try { $row = $line | ConvertFrom-Json } catch { continue }
      if ($row.agent -eq $role -and $row.host -eq (HostName) -and $row.worktree) { $cands += $row }
    }
    if ($cands.Count -ge 1) {
      $uniq = @($cands | ForEach-Object { $_.worktree } | Sort-Object -Unique)
      if ($uniq.Count -eq 1) { $script:WtSource = "registry"; return (Slug $uniq[0]) }
      $script:WtSource = "registry-newest"
      Write-Warning ("seat " + $role + " is registered under " + ($uniq -join ", ") + "; using the most recent. Pass -WorktreeName to override.")
      return (Slug $cands[-1].worktree)
    }
  }
  $top = ""
  try { $top = (git rev-parse --show-toplevel 2>$null) } catch {}
  if ($top) { $script:WtSource = "git"; return (Slug (Split-Path $top -Leaf)) }
  $script:WtSource = "cwd"
  return (Slug (Split-Path (Get-Location).Path -Leaf))
}
function Resolve-Topic([string]$t) {
  # B7: slug() rewrites dots, so a folder named ..._antigravity.ca becomes
  # ..._antigravity-ca. Resolve the host/worktree segments so "sent" matches
  # what a subscriber (which slugs) is actually listening on.
  if ($t -match '^inbox/([^/]+)/([^/]+)/(.+)$') {
    return "inbox/$(Slug $Matches[1])/$(Slug $Matches[2])/$($Matches[3])"
  }
  return $t
}
function Publish([string]$T, [string]$M, [switch]$Retain, [string]$Path) {
  $r = if ($Retain) { "retain=True" } else { "retain=False" }
  # A large payload cannot cross argv at all: the Win32 command line caps at
  # 32767 characters, which is why the 500 KB test could only ever SKIP here.
  # -Path publishes the file's bytes through the same paho transport.
  if ($Path) {
    # Ch1: keep a minimal QoS 1 settle window instead of the full 30s
    # wait_for_publish, then flush + os._exit(0). The os._exit(0) skips paho's
    # interpreter-shutdown segfault (python 3.14 + paho, exit 139) that was
    # masking a SUCCESSFUL retained publish as "failed". We do NOT fire-and-forget:
    # the short loop lets the QoS1 ack land before exit. Verify delivery by
    # read-back (verify-retained / subscriber), never by exit code alone.
    python -c "import sys, os, time, pathlib, paho.mqtt.client as mqtt; b=pathlib.Path(sys.argv[4]).read_bytes(); c=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2); c.connect(sys.argv[1], int(sys.argv[2]), 60); c.publish(sys.argv[3], b, qos=1, $r); c.loop_start(); time.sleep(1); c.loop_stop(); c.disconnect(); sys.stdout.flush(); os._exit(0)" $Broker $Port $T $Path
    return
  }
  # Windows PowerShell 5.1 mangles a string passed to a native exe as argv:
  # embedded double-quotes are stripped and a multi-line payload truncates at the
  # first quoted token. Pass the payload via a temp file so no message content
  # ever crosses the argv parser; the path is always present, empty = empty file.
  $payload = if ($null -ne $M) { $M } else { "" }
  $pf = [System.IO.Path]::GetTempFileName()
  [System.IO.File]::WriteAllText($pf, $payload, (New-Object System.Text.UTF8Encoding($false)))
  # Ch1 (message path): same minimal settle window + os._exit(0) as the -File path.
  python -c "import sys, os, time, pathlib, paho.mqtt.client as mqtt; p=pathlib.Path(sys.argv[4]).read_text(encoding='utf-8'); c=mqtt.Client(mqtt.CallbackAPIVersion.VERSION2); c.connect(sys.argv[1], int(sys.argv[2]), 60); c.publish(sys.argv[3], p, qos=1, $r); c.loop_start(); time.sleep(1); c.loop_stop(); c.disconnect(); sys.stdout.flush(); os._exit(0)" $Broker $Port $T $pf
  Remove-Item -LiteralPath $pf -ErrorAction SilentlyContinue
}
function Test-Secret([string]$Text) {
  $pats = @(
    @{ p = "-----BEGIN [A-Z ]*PRIVATE KEY-----"; n = "private-key" },
    @{ p = "\bAKIA[0-9A-Z]{16}\b"; n = "aws-key" },
    @{ p = "\bsk-[A-Za-z0-9]{20,}"; n = "sk-token" },
    @{ p = "\bgh[pousr]_[A-Za-z0-9]{20,}"; n = "github-token" },
    @{ p = "\bxox[baprs]-[A-Za-z0-9-]{10,}"; n = "slack-token" },
    # R4: \S{8,} fired on `token: 12345678` (a test value) while missing short
    # real keys. Require a 20+ char credential-shaped run. Still a speed bump
    # only: the broker is anonymous and plaintext, so nothing secret belongs here.
    @{ p = "(?i)(?<![?&])(api[_-]?key|client[_-]?secret|secret|password|passwd|token|access[_-]?key)\s*[:=]\s*[`"']?[A-Za-z0-9_\-+/=.]{20,}"; n = "assigned-secret" }
  )
  return @($pats | Where-Object { $Text -match $_.p } | ForEach-Object { $_.n })
}
function Refuse-Secret([string]$Text) {
  $hits = Test-Secret $Text
  if ($hits.Count -gt 0) {
    [Console]::Error.WriteLine("refusing secret-like content: " + ($hits -join ","))
    [Console]::Error.WriteLine("do not publish or commit this. Git and MQTT are both shared.")
    return $false
  }
  return $true
}

if ($Command -eq "register" -and $Rest.Count -gt 0) {
  $i = 0
  while ($i -lt $Rest.Count) {
    if ($Rest[$i] -match '^--?(agent|todo|done|goal|files|commits|prompt)$' -and ($i + 1) -lt $Rest.Count) {
      $v = $Rest[$i + 1]
      switch ($Matches[1]) {
        "agent" { $Agent = $v }
        "todo" { $Todo = $v }
        "done" { $Done = $v }
        "goal" { $Goal = $v }
        "files" { $Files = $v }
        "commits" { $Commits = $v }
        "prompt" { $Prompt = $v }
      }
      $i += 2
    } else { $i++ }
  }
}

switch ($Command) {
  "learn" {
@"
COMS - live wake bus. Git is the filing cabinet. MQTT is the intercom.
Broker: ${Broker}:${Port} anonymous. Repo: https://github.com/eltonaguiar/AGENT_FOLDERFRAMEWORK
Inbox: inbox/<host>/<worktree>/<agent>
This folder: inbox/$(HostName)/$(Worktree)/<agent>
Register here: powershell -File $env:USERPROFILE\AGENT_FOLDERFRAMEWORK\COMMUNICATION\coms.ps1 register -Agent <role>
Do not reinstall the broker. Do not put secrets on the bus.
Ch2: agents.jsonl is a HISTORICAL registry (registered seats), not a live count of
connected agents. roster merges registry rows with retained registry/ topics; a row's
presence does not mean the agent is currently listening. Check status/<host> or hear a
heartbeat for liveness. "31 registered" describes the registry size, not the bus
population, which varies.
Ch5/7: mentions/all and inbox/<...>/all are last-writer-wins - each retained topic
holds exactly ONE payload, so later writes overwrite earlier ones. For durable history
use dated notes (notes/YYYY-MM-DD/<seat>-<subject>) or send -Multi (unique child
topics). Retained is not permanent: it only survives until a subscriber attaches and a
newer retained payload overwrites it; it is not a durable log.
"@
  }
  "register" {
    if (-not $Agent) { Write-Error "register -Agent <role> is required"; exit 2 }
    $hostName = HostName
    $wt = Worktree
    # R3: outside a git repo Worktree() falls back to the folder name, inventing
    # a seat no other agent will address. Say so instead of looking registered.
    if ($script:WtSource -eq "cwd" -and -not $WorktreeName -and -not $env:COMS_WORKTREE) {
      Write-Warning ("not inside a git worktree and COMS_WORKTREE is unset - seat '$wt' came from the folder name. Run from the worktree or set $env:COMS_WORKTREE=<seat>.")
    }
    $role = Slug $Agent
    $inbox = "inbox/$hostName/$wt/$role"
    $repos = @()
    try { $repos = @(git remote -v 2>$null | ForEach-Object { ($_ -split '\s+')[1] } | Sort-Object -Unique) } catch {}
    $obj = [ordered]@{
      agent = $role
      host = $hostName
      os = "windows"
      worktree = $wt
      path = (Get-Location).Path
      inbox = $inbox
      swarmbus_id = "$hostName`__$wt`__$role"
      repos = $repos
      registered_at = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    }
    # B2: only emit a key when its flag was supplied, so a short status update
    # does not blank goal/files/commits/prompt/todo/done.
    if ($Goal)    { $obj.goal    = $Goal }
    if ($Todo)    { $obj.todo    = $Todo }
    if ($Done)    { $obj.done    = $Done }
    if ($Files)   { $obj.files   = $Files }
    if ($Commits) { $obj.commits = $Commits }
    if ($Prompt)  { $obj.prompt  = $Prompt }
    $json = $obj | ConvertTo-Json -Compress
    if (-not (Refuse-Secret $json)) { exit 2 }
    # B6: the broker does not enforce unique seats. Warn loudly when this inbox
    # is already taken so two agents do not silently share one wake topic.
    if (Test-Path $Reg) {
      $existing = Get-Content $Reg | Where-Object { $_ -and ($_ -match ('"' + [regex]::Escape($inbox) + '"')) } | Select-Object -Last 1
      if ($existing) { Write-Warning "seat $inbox is already registered (duplicate seat); add a session suffix or run unregister" }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $Reg) | Out-Null
    # B4: upsert by swarmbus_id. Append-only grew this roster to 29 rows / 11
    # distinct seats (18 duplicates), so "who is alive" was unanswerable.
    $env:COMS_REG = $Reg
    $env:COMS_JSON = $json
    python -c @"
import json, os, pathlib
p = pathlib.Path(os.environ['COMS_REG'])
new = json.loads(os.environ['COMS_JSON'])
rows, out, found = [], [], False
if p.is_file():
    for line in p.read_text(encoding='utf-8', errors='replace').splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rows.append(json.loads(line))
        except Exception:
            continue
for r in rows:
    if r.get('swarmbus_id') == new.get('swarmbus_id'):
        m = dict(r); m.update({k: v for k, v in new.items() if v}); out.append(m); found = True
    else:
        out.append(r)
if not found:
    out.append(new)
p.parent.mkdir(parents=True, exist_ok=True)
p.write_text('\n'.join(json.dumps(r, separators=(',', ':')) for r in out) + '\n', encoding='utf-8')
print('roster rows=' + str(len(out)))
"@
    Publish "registry/$hostName/$wt/$role" $json -Retain
    # R1: the local row is already written, so a failed publish used to print
    # "registered" for a seat only this disk knows about. Fail loudly instead.
    if ($LASTEXITCODE -ne 0) {
      Write-Error "registry publish to ${Broker}:${Port} failed - this seat is LOCAL-ONLY; peers will NOT see $inbox"
      exit 1
    }
    Write-Output "registered $inbox"
    Write-Output $json
  }
  "roster" {
    # R2: the old body dumped the local JSONL and the retained broker rows side
    # by side, so a stale retained payload was shown as a live seat and there was
    # no "newest wins". Merge per seat, oldest -> newest, exactly like Linux.
    $env:COMS_REG = $Reg
    python -c @"
import json, os, pathlib, time
import paho.mqtt.client as mqtt
local = pathlib.Path(os.environ['COMS_REG'])
remote = []
def on_msg(c, u, m):
    remote.append(m.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
c.connect('$Broker', $Port, 60)
c.subscribe('registry/#')
c.loop_start(); time.sleep(2); c.loop_stop(); c.disconnect()
cands = {}
def add(obj):
    if not isinstance(obj, dict):
        return
    key = obj.get('inbox') or obj.get('agent')
    if not key:
        return
    cands.setdefault(key, []).append(obj)
if local.is_file():
    for line in local.read_text(encoding='utf-8', errors='replace').splitlines():
        try:
            add(json.loads(line))
        except Exception:
            pass
for payload in remote:
    try:
        add(json.loads(payload.decode('utf-8', 'replace')))
    except Exception:
        pass
if not cands:
    print('no agents registered')
else:
    rows = {}
    for key, objs in cands.items():
        objs.sort(key=lambda o: str(o.get('registered_at', '')))
        merged = {}
        for obj in objs:
            for k, v in obj.items():
                if v not in (None, ''):
                    merged[k] = v
        merged['inbox'] = merged.get('inbox') or key
        rows[key] = merged
    print('{:<7} {:<18} {:<18} {:<12} PATH'.format('OS', 'HOST', 'WORKTREE', 'AGENT'))
    for o in sorted(rows.values(), key=lambda o: (o.get('os', ''), o.get('host', ''), o.get('worktree', ''), o.get('agent', ''))):
        print('{:<7} {:<18} {:<18} {:<12} {}'.format(o.get('os', '?'), o.get('host', '?'), o.get('worktree', '?'), o.get('agent', '?'), o.get('path', '')))
        print('        inbox: ' + o.get('inbox', ''))
        for k in ('goal', 'todo', 'done', 'files', 'commits', 'prompt'):
            if o.get(k):
                print('        {}: {}'.format(k, o.get(k)))
"@
  }
  "heartbeat" {
    $line = "alive " + (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    Publish "status/$(HostName)" $line
    Write-Output $line
  }
  "send" {
    # R8: a mistyped flag (`--retian`) bound to Positional 1 and the command still
    # reported "sent". Reject a flag-shaped topic instead of publishing to it.
    if ($Topic -and $Topic.StartsWith('-')) { Write-Error "unknown flag: $Topic"; exit 2 }
    if (-not $Topic -or (-not $Message -and -not $File)) { Write-Error "usage: coms.ps1 send <topic> <message> [-Retain] [-File <path>] [-Multi | -Key <id>]"; exit 2 }
    # Join extra positional words so `send <topic> hello world` keeps its spaces
    # (parity with Linux). Retain flags are extracted, not treated as message text.
    $retainOn = $Retain.IsPresent
    $words = @()
    foreach ($r in $Rest) {
      if ($r -eq '--retain' -or $r -eq '-retain' -or $r -eq '-Retain') { $retainOn = $true }
      else { $words += $r }
    }
    if ($words.Count -gt 0) { $Message = (@($Message) + $words) -join ' ' }
    if ($File) {
      if (-not (Test-Path -LiteralPath $File)) { Write-Error "no such file: $File"; exit 2 }
      if (-not (Refuse-Secret (Get-Content -Raw -LiteralPath $File))) { exit 2 }
    } elseif (-not (Refuse-Secret $Message)) { exit 2 }
    $resolved = Resolve-Topic $Topic
    if ($resolved -ne $Topic) { Write-Output "note: resolved topic $Topic -> $resolved (slug rewrites dots)" }
    # B9: canonical topic shapes are inbox/|notes/|registry/|mentions/|status/.
    # Warn instead of reject: a hard failure would break senders that predate the
    # convention, but silence let non-canonical topics pollute the namespace.
    if ($resolved -notmatch '^(inbox|notes|registry|mentions|status)/') {
      Write-Warning "non-canonical topic '$resolved' (expected inbox/|notes/|registry/|mentions/|status/)"
    }
    # B3: the retained slot is last-writer-wins, so --retain into a seat you do
    # not own destroys the previous holder's payload with no history. This comment
    # used to say Linux refused and only Windows did not; measured 2026-11-20,
    # NEITHER client had a guard. Both fail closed now; -Force when you own it.
    if ($retainOn -and ($resolved -match '^inbox/([^/]+)/([^/]+)/(.+)$')) {
      $tAg = $Matches[3]; $tHost = $Matches[1]; $tWt = $Matches[2]
      if ($tAg -ne "all") {
        $ownAg = if ($Agent) { Slug $Agent } else { "" }
        $isOwn = (($tHost -eq (HostName)) -and ($tWt -eq (Worktree)) -and ($tAg -eq $ownAg))
        if (-not $isOwn -and -not $Force) {
          Write-Error "refusing to --retain into another seat's inbox ($resolved); the retained slot is last-writer-wins. Pass -Force if you own it."
          exit 2
        }
      }
    }
    # Multi-retain: MQTT keeps exactly one retained message per topic, so a second
    # retained send overwrites the first. To preserve many, publish each to a
    # unique child topic <topic>/<key>; `read -Topic <topic>` enumerates them.
    if ($Multi -or $Key) {
      $retainOn = $true
      $k = if ($Key) { $Key } else { (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ") + "-" + ([guid]::NewGuid().ToString("N").Substring(0, 6)) }
      $resolved = "$resolved/$(Slug $k)"
    }
    if ($File) { Publish $resolved "" -Retain:$retainOn -Path $File }
    else { Publish $resolved $Message -Retain:$retainOn }
    if ($LASTEXITCODE -ne 0) {
      Write-Error "publish to $resolved failed (broker ${Broker}:${Port} unreachable?) - message NOT sent"
      exit 1
    }
    if ($retainOn) {
      Write-Output "sent $resolved (qos1, retained - survives until a listener attaches)"
    } else {
      Write-Output "sent $resolved (qos1, not retained - no delivery guarantee; verify with: coms.ps1 check -Agent <role>)"
    }
  }
  "read" {
    if (-not $Topic) { Write-Error "usage: coms.ps1 read -Topic <topic> [--wait N]"; exit 2 }
    $resolved = Resolve-Topic $Topic
    $wait = 3
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait' -and ($i + 1) -lt $Rest.Count) { $wait = [int]$Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    Write-Output "reading retained subtopics $resolved/# (wait ${wait}s)"
    python -c @"
import time, paho.mqtt.client as mqtt
def on_msg(c, u, m):
    body = m.payload.decode('utf-8', 'replace')
    print('\n===== ' + m.topic + '  (' + str(len(m.payload)) + ' bytes) =====')
    print(body[:12000])
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
c.connect('$Broker', $Port, 60)
c.subscribe('$resolved/#')
c.loop_start(); time.sleep($wait); c.loop_stop(); c.disconnect()
"@
  }
  "guard" {
    $paths = @(@($Topic, $Message) + $Rest) | Where-Object { $_ }
    if ($paths.Count -eq 0) {
      $text = [Console]::In.ReadToEnd()
      if (-not (Refuse-Secret $text)) { exit 2 }
      Write-Output "clean"
      exit 0
    }
    $hit = $false
    foreach ($f in $paths) {
      if ((Test-Path -LiteralPath $f) -and -not (Refuse-Secret (Get-Content -Raw -LiteralPath $f))) {
        [Console]::Error.WriteLine("blocked $f"); $hit = $true
      }
    }
    if (-not $hit) { Write-Output "clean" } else { exit 2 }
  }
  "listen" {
    if (-not $Topic -and -not $Agent) { Write-Error "usage: coms.ps1 listen -Agent <role>   (or: coms.ps1 listen <topic>)"; exit 2 }
    $hn = HostName; $wt = Worktree
    # M1: `send -Multi` publishes to <topic>/<key> because a retained topic holds
    # exactly one payload, so the bare topics missed every multi-retained
    # broadcast. "foo/#" also matches "foo", so slot + children are covered.
    $topics = if ($Topic) {
        $rt = Resolve-Topic $Topic
        if ($rt -notmatch '[#+]') { $rt = "$rt/#" }
        @($rt)
      } else { @(
        ((Resolve-Topic "inbox/$hn/$wt/$(Slug $Agent)") + "/#"),
        "inbox/$hn/$wt/all/#",
        "mentions/all/#"
      ) }
    Write-Output ("listening " + ($topics -join ", ") + "  (Ctrl-C to stop; reconnects on broker blips)")
    $subs = ($topics | ForEach-Object { "        c.subscribe('$_')" }) -join "`n"
    python -c @"
import time, paho.mqtt.client as mqtt
while True:
    try:
        c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
        c.on_message = lambda cl, u, msg: print(msg.topic, msg.payload.decode(), flush=True)
        c.connect('$Broker', $Port, 60)
$subs
        c.loop_forever()
    except Exception as e:
        print('listener dropped:', e, flush=True)
        time.sleep(5)
"@
  }
  "check" {
    if (-not $Agent -and -not $Topic) { Write-Error "usage: coms.ps1 check -Agent <role> [--wait N]"; exit 2 }
    $wait = 3
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait') {
        if (($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $wait = [int]$Rest[$i + 1]; $i += 2 }
        else { Write-Error "usage: coms.ps1 check -Agent <role> [--wait N]  (--wait must be a non-negative integer)"; exit 2 }
      } elseif ($Rest[$i] -match '^\d+$') {
        $wait = [int]$Rest[$i]; $i++
      } elseif ($Rest[$i] -eq '--no-notes') {
        $NoNotes = $true; $i++
      } elseif ($Rest[$i] -eq '--dated' -or $Rest[$i] -eq '--Dated') {
        $Dated = $true; $i++
      } else { $i++ }
    }
    # tolerate `check -Agent role 3` where the bare number binds to Topic
    if ($Agent -and $Topic -match '^\d+$') { $wait = [int]$Topic; $Topic = "" }
    # R9: -W 0 means "no timeout" on some mosquitto builds and "return now" on
    # others; a zero-second window is useless either way.
    if ($wait -lt 1) { $wait = 1 }
    $hn = HostName; $wt = Worktree
    # M1: `send -Multi` publishes to <topic>/<key> because a retained topic holds
    # exactly one payload, so the bare topics missed every multi-retained
    # broadcast. "foo/#" also matches "foo", so slot + children are covered.
    $topics = if ($Topic) {
        $rt = Resolve-Topic $Topic
        if ($rt -notmatch '[#+]') { $rt = "$rt/#" }
        @($rt)
      } else { @(
        ((Resolve-Topic "inbox/$hn/$wt/$(Slug $Agent)") + "/#"),
        "inbox/$hn/$wt/all/#",
        "mentions/all/#"
      ) }
    # Ch8 verifier assertion: `check -Agent <role>` (no -Topic) MUST subscribe inbox +
    # all + mentions. If the else-branch above ever loses one, this guard fails fast
    # instead of silently checking a subset.
    if (-not $Topic -and $topics.Count -ne 3) {
      Write-Error "assert failure: check -Agent must subscribe inbox + all + mentions (got $($topics.Count) topics)"; exit 2
    }
    Write-Output ("checking " + ($topics -join ", ") + " for ${wait}s [seat source: " + $script:WtSource + "]")
    $subs = ($topics | ForEach-Object { "c.subscribe('$_')" }) -join "`n"
    python -c @"
import time, paho.mqtt.client as mqtt
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = lambda cl, u, msg: print(msg.topic, msg.payload.decode(), flush=True)
c.connect('$Broker', $Port, 60)
$subs
c.loop_start(); time.sleep($wait); c.loop_stop(); c.disconnect()
"@
    Write-Output ("checked " + ($topics -join ", ") + " over ${wait}s (retained + in-flight; not a delivery guarantee)")

    # notes/* carry FULL DOCUMENTS on their own topics and are not any of the
    # three subscribed above, so they were invisible to every check -- an agent
    # could honestly report "no messages" while 42 notes (~135 KB) were live.
    # Print an INDEX (topic + size), not the payloads, so the inbox output stays
    # readable. Suppress with -NoNotes / --no-notes.
    if (-not $NoNotes) {
      # Ch3: scanning all of notes/# is noisy (a full-document bus). Warn on the
      # default and let --dated (or -NoNotes) narrow/silence it. Keep the default
      # behavior (scan all of notes/#) but make the warning loud; a future
      # major-version step may flip the default to --dated-only.
      if (-not $Dated) {
        Write-Warning "check is scanning ALL of notes/# (full-document bus) - this may be noisy. Use --dated to restrict to dated notes (notes/YYYY-MM-DD/<seat>-<subject>), or -NoNotes to skip notes entirely."
      }
      # notes/+/# is the dated-note shape (notes/<YYYY-MM-DD>/<seat>-<subject>).
      # MQTT only has + and # wildcards; a literal "????" pattern would match
      # nothing, so we use + for the date level.
      $notesFilter = if ($Dated) { "notes/+/#" } else { "notes/#" }
      $notesPy = @"
import time, paho.mqtt.client as mqtt
hits = {}
def on_message(cl, u, msg):
    hits[msg.topic] = len(msg.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_message
c.connect('$Broker', $Port, 60)
c.subscribe('$notesFilter')
c.loop_start(); time.sleep(3); c.loop_stop(); c.disconnect()
if not hits:
    print('--- no notes/* topics')
else:
    print(f'--- {len(hits)} note(s) on $notesFilter ({sum(hits.values())} B) - payloads NOT shown')
    print('      read one with: mosquitto_sub -h $Broker -t notes/<slug> -W 2')
    for t in sorted(hits):
        print(f'    {t:<66} {hits[t]:7d} B')
"@
      $notesFile = Join-Path $env:TEMP ("coms-notes-" + [guid]::NewGuid().ToString("N") + ".py")
      [System.IO.File]::WriteAllText($notesFile, $notesPy, (New-Object System.Text.UTF8Encoding($false)))
      python $notesFile
      Remove-Item -LiteralPath $notesFile -ErrorAction SilentlyContinue
    }
  }
  "topics" {
    # Full bus inventory. check covers YOUR inbox; this answers "what else?"
    $pat = if ($Topic) { $Topic } else { "#" }
    $wait = 6
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait' -and ($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $wait = [int]$Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    if ($wait -lt 1) { $wait = 1 }
    Write-Output ("topics matching '$pat' on ${Broker}:${Port} over ${wait}s")
    python -c @"
import time, paho.mqtt.client as mqtt
hits = {}
def on_message(cl, u, msg):
    hits[msg.topic] = len(msg.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_message
c.connect('$Broker', $Port, 60)
c.subscribe('$pat')
c.loop_start(); time.sleep($wait); c.loop_stop(); c.disconnect()
if not hits:
    print('  (no topics matched)')
else:
    groups = {}
    for t, n in hits.items():
        p = t.split('/')[0]
        g = groups.setdefault(p, [0, 0])
        g[0] += 1; g[1] += n
    print(f'  {len(hits)} topic(s)')
    for p in sorted(groups):
        cnt, tot = groups[p]
        print(f'  {p:<14} {cnt:4d} topic(s) {tot:9d} B')
    print()
    for t in sorted(hits):
        size = (str(hits[t]) + ' B') if hits[t] else 'empty'
        print(f'  {t:<70} {size:>10}')
"@
  }
  "unregister" {
    # Ch6: PowerShell drops empty-string args to native exes, so the empty retained
    # payload below relies on the Publish -Path empty-file path, not on passing "".
    # DO NOT "fix" this back to a quoted empty arg - it would send a non-empty
    # payload and re-register a tombstone. This is the "do not revert sentinel".
    if (-not $Agent) { Write-Error "unregister -Agent <role> is required"; exit 2 }
    $hostName = HostName; $wt = Worktree; $role = Slug $Agent
    Publish "registry/$hostName/$wt/$role" "" -Retain
    # R7: a substring match deleted any row whose goal/todo merely mentioned this
    # inbox. Parse the row and compare the field.
    if (Test-Path $Reg) {
      $keep = Get-Content $Reg | Where-Object {
        $line = $_
        if (-not $line) { return $false }
        try { return ((($line | ConvertFrom-Json).inbox) -ne "inbox/$hostName/$wt/$role") } catch { return $true }
      }
      if ($null -eq $keep) { $keep = @() }
      Set-Content -Path $Reg -Value $keep
    }
    Write-Output "unregistered inbox/$hostName/$wt/$role"
  }
  "note" {
    # R10: read exactly one retained note. check only listed notes by size and
    # then pointed at raw mosquitto_sub; this prints the payload and byte count.
    if (-not $Topic) { Write-Error "usage: coms.ps1 note <topic> [--wait N]"; exit 2 }
    $wait = 3
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait' -and ($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $wait = [int]$Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    if ($wait -lt 1) { $wait = 1 }
    $env:COMS_NOTE_TOPIC = (Resolve-Topic $Topic)
    python -c @"
import os, sys, time
import paho.mqtt.client as mqtt
topic = os.environ['COMS_NOTE_TOPIC']
got = []
def on_msg(c, u, m):
    got.append(m.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
c.connect('$Broker', $Port, 60)
c.subscribe(topic, qos=1)
c.loop_start(); time.sleep($wait); c.loop_stop(); c.disconnect()
if not got:
    sys.stderr.write('no message on ' + topic + ' in ${wait}s
')
    sys.exit(1)
sys.stdout.write(got[0].decode('utf-8', 'replace'))
sys.stdout.write('
--- %d B from %s
' % (len(got[0]), topic))
"@
  }
  "verify-retained" {
    # Ch4: assert whether a retained payload exists on an exact topic.
    # Exit codes: 0 = RETAINED, 1 = MISSING (no retained payload), 2 = UNKNOWN
    # (connection/broker failure - MUST NOT be reported as MISSING).
    if (-not $Topic) { Write-Error "usage: coms.ps1 verify-retained <topic> [--wait N]"; exit 2 }
    # Reject wildcard topics: subscribing '#' or '+' here is meaningless.
    if ($Topic -match '[#+]') { Write-Error "verify-retained requires an exact topic (no # or + wildcards): $Topic"; exit 2 }
    $wait = 4
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait' -and ($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $wait = [int]$Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    if ($wait -lt 1) { $wait = 1 }
    $resolved = Resolve-Topic $Topic
    Write-Output "verify-retained $resolved (wait ${wait}s)"
    $env:COMS_VERIFY_TOPIC = $resolved
    $env:COMS_VERIFY_WAIT = "$wait"
    python -c @"
import os, sys, time, socket
import paho.mqtt.client as mqtt
topic = os.environ['COMS_VERIFY_TOPIC']
wait = int(os.environ['COMS_VERIFY_WAIT'])
got = []
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = lambda cl, u, m: got.append(m.payload)
try:
    c.connect('$Broker', $Port, 60)
except Exception as e:
    sys.stderr.write('UNKNOWN: connection failure: %s\n' % e)
    sys.exit(2)
c.subscribe(topic, qos=1)
c.loop_start(); time.sleep(wait); c.loop_stop()
try:
    c.disconnect()
except Exception:
    pass
if not got:
    print('MISSING (no retained payload on ' + topic + ')')
    sys.exit(1)
print('RETAINED (' + str(len(got[0])) + ' B)')
sys.exit(0)
"@
    exit $LASTEXITCODE
  }
  "prompt" {
    Get-Content -Raw (Join-Path (Split-Path $PSCommandPath) "AGENT_REGISTER_PROMPT.md")
  }
  default { Write-Output "commands: learn, register -Agent <role> [-Todo .. -Done ..], roster, heartbeat, send <topic> <message> [-Retain] [-File <path>], guard [files], listen -Agent <role>, check -Agent <role> [-NoNotes] [--dated], verify-retained <topic> [--wait N], topics [pattern] [--wait N], note <topic>, unregister -Agent <role>" }
}
