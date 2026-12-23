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
  [string]$Capabilities = "",
  [switch]$Retain,
  [switch]$Force,
  [string]$WorktreeName = "",
  [switch]$NoNotes,
  [switch]$Dated,
  [string]$File = "",
  [string]$Key = "",
  [switch]$Multi,
  [switch]$Envelope,
  [string]$Intent = "",
  [Parameter(Position=1)][string]$Topic = "",
  [Parameter(Position=2)][string]$Message = "",
  [Parameter(ValueFromRemainingArguments=$true)][string[]]$Rest = @()
)
$Broker = if ($env:COMS_BROKER) { $env:COMS_BROKER } else { "127.0.0.1" }
$Port = if ($env:COMS_PORT) { [int]$env:COMS_PORT } else { 1883 }
$BrokerFallback = $env:COMS_BROKER_FALLBACK
$PortFallback = if ($env:COMS_PORT_FALLBACK) { [int]$env:COMS_PORT_FALLBACK } else { $Port }
function Test-TcpPort([string]$h, [int]$p) {
  try {
    $c = New-Object System.Net.Sockets.TcpClient
    $ar = $c.BeginConnect($h, $p, $null, $null)
    if (-not $ar.AsyncWaitHandle.WaitOne(1500)) { $c.Close(); return $false }
    $c.EndConnect($ar) | Out-Null
    $c.Close()
    return $true
  } catch { try { $c.Close() } catch {}; return $false }
}
if ($BrokerFallback) {
  $stateFile = Join-Path $env:USERPROFILE ".coms\broker_state"
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $lastFail = 0
  if (Test-Path $stateFile) { try { $lastFail = [long](Get-Content $stateFile -ErrorAction SilentlyContinue | Select-Object -First 1) } catch { $lastFail = 0 } }
  if (($now - $lastFail) -lt 30) {
    if (Test-TcpPort $BrokerFallback $PortFallback) { $Broker = $BrokerFallback; $Port = $PortFallback }
  } else {
    if (Test-TcpPort $Broker $Port) {
      Remove-Item $stateFile -ErrorAction SilentlyContinue
    } else {
      $now | Set-Content $stateFile -ErrorAction SilentlyContinue
      if (Test-TcpPort $BrokerFallback $PortFallback) { $Broker = $BrokerFallback; $Port = $PortFallback }
    }
  }
}
$Reg = Join-Path $env:USERPROFILE ".coms\agents.jsonl"
# Windows PowerShell 5.1 defaults python stdout to the OEM/ANSI code page. A peer
# message containing a non-ASCII glyph (e.g. U+2212 minus) then crashes paho's
# print callback with UnicodeEncodeError and the check/listen output is lost.
# Force UTF-8 for every python child of this process.
$env:PYTHONIOENCODING = "utf-8"
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { $OutputEncoding = [Text.Encoding]::UTF8 } catch {}

# Resolve a Python interpreter that actually has paho-mqtt. On this host the bare
# `python` on PATH points at the actions-runner 3.11 build, which has no paho,
# so every COMS command that shells out to python fails. Enumerate installed
# interpreters via `py -0p` once (instead of probing fixed versions), pick the
# first that can import paho.mqtt.client, then prepend its directory to PATH so
# bare `python` and child processes resolve to it too. Keep a thin `python`
# function as a fallback for in-script calls.
$script:PyExe = $null
$pyLauncher = Get-Command py -ErrorAction SilentlyContinue
if ($pyLauncher) {
  $candidates = @()
  try { $candidates = & $pyLauncher.Source "-0p" 2>$null } catch { $candidates = @() }
  foreach ($line in $candidates) {
    if ($line -match '(\S+\\python\.exe)\s*$') {
      $cand = $Matches[1]
      if (Test-Path $cand) {
        & $cand -c "import paho.mqtt.client" 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { $script:PyExe = $cand; break }
      }
    }
  }
}
if (-not $script:PyExe) {
  $pc = Get-Command python -ErrorAction SilentlyContinue
  if ($pc) {
    & $pc.Source -c "import paho.mqtt.client" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $script:PyExe = $pc.Source }
  }
}
if (-not $script:PyExe) {
  [Console]::Error.WriteLine("ERROR: no Python interpreter with paho-mqtt found; install Python 3.10+ and 'pip install paho-mqtt'")
  exit 2
}
# Make bare `python` and any child process resolve to the chosen interpreter.
$pyDir = Split-Path $script:PyExe -Parent
if ($env:PATH -notlike "*$pyDir*") { $env:PATH = "$pyDir;$env:PATH" }
function python { & $script:PyExe @args }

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
    python -c @"
import sys, os, time, pathlib, paho.mqtt.client as mqtt
$AuthTlsPy
b = pathlib.Path(sys.argv[4]).read_bytes()
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
_auth(c)
c.connect(sys.argv[1], int(sys.argv[2]), 60)
c.publish(sys.argv[3], b, qos=1, $r)
c.loop_start(); time.sleep(1); c.loop_stop(); c.disconnect()
sys.stdout.flush(); os._exit(0)
"@ $Broker $Port $T $Path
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
  python -c @"
import sys, os, time, pathlib, paho.mqtt.client as mqtt
$AuthTlsPy
p = pathlib.Path(sys.argv[4]).read_text(encoding='utf-8')
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
_auth(c)
c.connect(sys.argv[1], int(sys.argv[2]), 60)
c.publish(sys.argv[3], p, qos=1, $r)
c.loop_start(); time.sleep(1); c.loop_stop(); c.disconnect()
sys.stdout.flush(); os._exit(0)
"@ $Broker $Port $T $pf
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

# Valid intent values (explicit, validated — never inferred from topic text).
$script:ValidIntents = @('note','request','response','alert','heartbeat','capability','signal','file','command','ack','error')
# Per-sender monotonic sequence for gap detection (resets each process; a
# persisted counter would extend it across processes/restarts).
$script:ComsSeq = 0

function New-ComsId {
  # UUIDv7: 48-bit epoch-ms timestamp + 74 bits of randomness (version 7,
  # variant 10). Sortable by time across hosts AND unique — safe against clock
  # skew between machines, unlike epoch-ms + 8 hex. Works on PS 5.1.
  $ms = [long]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
  $bytes = New-Object byte[] 16
  # timestamp: 48 bits big-endian -> bytes 0..5
  for ($i = 5; $i -ge 0; $i--) {
    $bytes[$i] = ($ms -band 0xFF)
    $ms = $ms -shr 8
  }
  # randomness -> bytes 6..15
  $rnd = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  $rand = New-Object byte[] 10
  $rnd.GetBytes($rand)
  $rnd.Dispose()
  [Array]::Copy($rand, 0, $bytes, 6, 10)
  # version 7: set high nibble of byte 6
  $bytes[6] = (($bytes[6] -band 0x0F) -bor 0x70)
  # variant 10xx: set bits of byte 8
  $bytes[8] = (($bytes[8] -band 0x3F) -bor 0x80)
  $hex = -join ($bytes | ForEach-Object { $_.ToString("x2") })
  return ($hex.Substring(0, 8) + "-" + $hex.Substring(8, 4) + "-" + $hex.Substring(12, 4) + "-" + $hex.Substring(16, 4) + "-" + $hex.Substring(20))
}

function Resolve-ComsTarget {
  # Pure helper: maps a canonical topic to the envelope's `to` array.
  #   inbox/<host>/<wt>/<agent>  ->  [<agent>]          (addressed to that agent)
  #   mentions/all                ->  ["*"]              (broadcast)
  #   notes/, status/, registry/  ->  ["*"]              (broadcast default)
  # The leading comma keeps the single-element array from being unrolled by
  # PowerShell's pipeline/return semantics.
  param([Parameter(Mandatory=$true)][string]$Topic)
  if ($Topic -match '^inbox/([^/]+)/([^/]+)/(.+)$') { return ,@($Matches[3]) }
  return ,@('*')
}

function New-ComsEnvelope {
  # Additive JSON envelope (opt-in). Explicit, validated intent (never inferred
  # from topic text). `id` is a UUIDv7; `seq` is a per-sender monotonic counter
  # for gap detection; `topic` is authoritative for routing, `to` is a
  # convenience copy. `body` preserves the original payload verbatim.
  param(
    [Parameter(Mandatory=$true)][string]$From,
    [Parameter(Mandatory=$true)][string]$Topic,
    [Parameter(Mandatory=$true)][string]$Body,
    [string[]]$To,
    [string]$Intent = 'note',
    [string]$ContentType = 'text/markdown',
    [string]$CorrId = ''
  )
  if (-not $script:ValidIntents.Contains($Intent)) {
    throw "invalid intent '$Intent' (valid: $($script:ValidIntents -join ','))"
  }
  $script:ComsSeq++
  $envObj = [ordered]@{
    v          = 1
    id         = (New-ComsId)
    ts         = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    from       = $From
    intent     = $Intent
    corr_id    = $CorrId
    to         = if ($To.Count -gt 0) { @($To) } else { @('*') }
    topic      = $Topic
    seq        = $script:ComsSeq
    content_type = $ContentType
    body       = $Body
  }
  return ($envObj | ConvertTo-Json -Compress)
}

function Test-ComsEnvelope {
  # Validate a decoded envelope object. Returns $true on valid; throws (or
  # returns $false) on invalid. Used by consumers before trusting metadata.
  param(
    [Parameter(Mandatory=$true)]$Env,
    [switch]$Throw
  )
  $fail = @()
  if ($null -eq $Env -or $Env -isnot [pscustomobject]) { $fail += "not-an-object" }
  else {
    if ($Env.v -ne 1) { $fail += "v!=1" }
    if (-not $Env.id) { $fail += "missing-id" }
    if (-not $Env.ts) { $fail += "missing-ts" }
    if (-not $Env.from) { $fail += "missing-from" }
    if (-not $script:ValidIntents.Contains([string]$Env.intent)) { $fail += "invalid-intent:$($Env.intent)" }
    if ($Env.seq -is [string] -and $Env.seq -notmatch '^\d+$') { $fail += "seq-not-int" }
    if ($null -eq $Env.topic) { $fail += "missing-topic" }
  }
  if ($fail.Count -eq 0) { return $true }
  if ($Throw) { throw ("envelope invalid: " + ($fail -join ',')) }
  return $false
}

function Resolve-ComsArchivePath {
  # Canonical append-only archive path. `Dir` is supplied by callers (the
  # runtime passes the script's folder; tests pass a temp dir) so the helper
  # stays pure and does not depend on $PSCommandPath. An env override
  # COMS_ARCHIVE_DIR wins if set; otherwise $Dir is used.
  param(
    [string]$Name = "envelope.log",
    [string]$Dir = ""
  )
  if (-not $Dir) { $Dir = $env:COMS_ARCHIVE_DIR }
  if (-not $Dir) { $Dir = "." }
  return (Join-Path $Dir $Name)
}

function Add-ComsArchiveEntry {
  # Append one JSON line (envelope + archived_at stamp) to the durable envelope
  # log. This is the dual-write observability hook: a subscriber tees every
  # message here so traffic stays reconstructable even after retained topics are
  # overwritten. Non-destructive append; returns the file path.
  param(
    [Parameter(Mandatory=$true)]$Env,
    [string]$Dir = ""
  )
  $row = [ordered]@{
    archived_at = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    env         = $Env
  }
  $path = Resolve-ComsArchivePath -Name "envelope.log" -Dir $Dir
  $parent = Split-Path $path -Parent
  if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  Add-Content -Path $path -Value (($row | ConvertTo-Json -Compress)) -Encoding utf8
  return $path
}

function Add-ComsDlqEntry {
  # Dead-letter queue: record an envelope that failed routing/validation so it
  # is surfaced, never silently dropped. Serializes timestamp, topic, reason and
  # the raw payload (which may be unparseable JSON). Returns the DLQ file path.
  param(
    [Parameter(Mandatory=$true)][string]$Raw,
    [string]$Reason = "unroutable",
    [string]$Topic = "",
    [string]$Dir = ""
  )
  $row = [ordered]@{
    ts      = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    topic   = $Topic
    reason  = $Reason
    payload = $Raw
  }
  $path = Resolve-ComsArchivePath -Name "dlq.log" -Dir $Dir
  $parent = Split-Path $path -Parent
  if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
  Add-Content -Path $path -Value (($row | ConvertTo-Json -Compress)) -Encoding utf8
  return $path
}

# H4: optional broker auth/TLS from env (anonymous trusted LAN by default).
# $AuthTlsPy defines a no-op _auth(c) helper unless COMS_TLS / COMS_USER is
# set; it is embedded in every MQTT client snippet below. Credentials come from
# env ONLY (never files/CLI). COMS_PORT stays the TCP port; TLS uses the default
# CA bundle when COMS_TLS=1 (set COMS_CAFILE for a custom CA).
# TLS is enabled ONLY for explicit truthy values (1/true/yes/on); anything else
# (0/false/no/unset) means NO TLS. This prevents COMS_TLS=0/false from silently
# bypassing the plaintext-credential guard below.
$AuthTlsPy = @'
import os as _os
def _tls_on():
    v = _os.environ.get('COMS_TLS', '')
    return str(v).strip().lower() in ('1', 'true', 'yes', 'on')
def _auth(__c):
    if _tls_on():
        __c.tls_set(_os.environ.get('COMS_CAFILE', None))
    if _os.environ.get('COMS_USER'):
        __c.username_pw_set(_os.environ['COMS_USER'], _os.environ.get('COMS_PASS', ''))
'@

# R(cred): never send credentials in plaintext over the wire.
$TlsOn = $env:COMS_TLS -match '^(1|true|yes|on)$'
if (($env:COMS_USER -or $env:COMS_PASS) -and -not $TlsOn) {
  [Console]::Error.WriteLine("ERROR: COMS_USER/COMS_PASS require COMS_TLS=1; refusing to send credentials in plaintext")
  exit 2
}

if ($Command -eq "register" -and $Rest.Count -gt 0) {
  $i = 0
  while ($i -lt $Rest.Count) {
    if ($Rest[$i] -match '^--?(agent|todo|done|goal|files|commits|prompt|capabilities)$' -and ($i + 1) -lt $Rest.Count) {
      $v = $Rest[$i + 1]
      switch ($Matches[1]) {
        "agent" { $Agent = $v }
        "todo" { $Todo = $v }
        "done" { $Done = $v }
        "goal" { $Goal = $v }
        "files" { $Files = $v }
        "commits" { $Commits = $v }
        "prompt" { $Prompt = $v }
        "capabilities" { $Capabilities = $v }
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
H1/H3: register stamps last_seen (liveness) and accepts -Capabilities a,b,c to
advertise what the seat can do. heartbeat -Agent <role> refreshes last_seen locally;
roster --stale N flags seats idle >N minutes and --purge-stale N clears them from the
LOCAL file (never the retained registry topic).
H4: broker auth/TLS is env-gated. Set COMS_USER/COMS_PASS for credentials and
COMS_TLS=1 for TLS (optionally COMS_CAFILE for a custom CA); unset = anonymous trusted
LAN as before. Never put secrets on the bus or in any file.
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
    $stamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $obj = [ordered]@{
      agent = $role
      host = $hostName
      os = "windows"
      worktree = $wt
      path = (Get-Location).Path
      inbox = $inbox
      swarmbus_id = "$hostName`__$wt`__$role"
      repos = $repos
      registered_at = $stamp
      last_seen = $stamp
    }
    # B2: only emit a key when its flag was supplied, so a short status update
    # does not blank goal/files/commits/prompt/todo/done.
    if ($Goal)    { $obj.goal    = $Goal }
    if ($Todo)    { $obj.todo    = $Todo }
    if ($Done)    { $obj.done    = $Done }
    if ($Files)   { $obj.files   = $Files }
    if ($Commits) { $obj.commits = $Commits }
    if ($Prompt)  { $obj.prompt  = $Prompt }
    # H3: -Capabilities a,b,c -> capabilities array (trimmed, empty items dropped).
    if ($Capabilities) { $obj.capabilities = @($Capabilities -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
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
    # H1: --stale N flags seats whose last_seen/registered_at is older than N
    # minutes; --purge-stale N also removes them from the LOCAL file (the retained
    # registry topic is untouched — safe).
    $staleMin = $null; $purge = $false
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--stale') {
        if (($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $staleMin = [int]$Rest[$i + 1]; $i += 2 }
        else { Write-Error "usage: coms.ps1 roster [--stale N] [--purge-stale N]  (N = minutes)"; exit 2 }
      } elseif ($Rest[$i] -eq '--purge-stale') {
        if (($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $staleMin = [int]$Rest[$i + 1]; $purge = $true; $i += 2 }
        else { Write-Error "usage: coms.ps1 roster [--stale N] [--purge-stale N]  (N = minutes)"; exit 2 }
      } else { $i++ }
    }
    # R2: the old body dumped the local JSONL and the retained broker rows side
    # by side, so a stale retained payload was shown as a live seat and there was
    # no "newest wins". Merge per seat, oldest -> newest, exactly like Linux.
    $env:COMS_REG = $Reg
    python -c @"
import json, os, pathlib, time
import paho.mqtt.client as mqtt
$AuthTlsPy
local = pathlib.Path(os.environ['COMS_REG'])
remote = []
def on_msg(c, u, m):
    remote.append(m.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
_auth(c)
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
        for k in ('goal', 'todo', 'done', 'files', 'commits', 'prompt', 'last_seen', 'capabilities'):
            if o.get(k):
                print('        {}: {}'.format(k, o.get(k)))
"@
    if ($LASTEXITCODE -ne 0) { exit 1 }
    # H1: stale flag / purge on the LOCAL roster file (retained registry topic untouched).
    if ($null -ne $staleMin) {
      $env:COMS_STALE_MIN = [string]$staleMin
      $env:COMS_PURGE = if ($purge) { "1" } else { "0" }
      python -c @"
import json, os, pathlib, datetime
p = pathlib.Path(os.environ['COMS_REG'])
now = datetime.datetime.now(datetime.timezone.utc)
stale_min = float(os.environ['COMS_STALE_MIN'])
purge = os.environ.get('COMS_PURGE', '0') == '1'
rows = []
if p.is_file():
    for line in p.read_text(encoding='utf-8', errors='replace').splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rows.append(json.loads(line))
        except Exception:
            continue
flagged_ids = set(); flagged = []
for r in rows:
    ls = r.get('last_seen') or r.get('registered_at')
    if not ls:
        continue
    try:
        dt = datetime.datetime.fromisoformat(ls.replace('Z', '+00:00'))
    except Exception:
        continue
    age_min = (now - dt).total_seconds() / 60.0
    if age_min > stale_min:
        flagged_ids.add(r.get('swarmbus_id')); flagged.append((r, age_min))
if purge and flagged_ids:
    keep = [r for r in rows if r.get('swarmbus_id') not in flagged_ids]
    p.write_text('\n'.join(json.dumps(x, separators=(',', ':')) for x in keep) + '\n', encoding='utf-8')
for r, age in sorted(flagged, key=lambda t: -t[1]):
    print(f"STALE {age:5.0f}m  {r.get('swarmbus_id')}")
print(f"roster: {len(flagged)} stale seat(s) of {len(rows)}")
"@
      if ($LASTEXITCODE -ne 0) { exit 1 }
    }
  }
  "heartbeat" {
    $now = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $line = "alive " + $now
    Publish "status/$(HostName)" $line
    # H1: when a seat is named, also refresh its last_seen in the local roster so
    # `roster --stale N` can see liveness without a new topic. No row -> just the
    # broadcast (unchanged behavior).
    if ($Agent) {
      $role = Slug $Agent; $hn = HostName; $wt = Worktree
      $seat = "$hn`__$wt`__$role"
      if (Test-Path $Reg) {
        $env:COMS_REG = $Reg
        $env:COMS_SEAT = $seat
        $env:COMS_NOW = $now
        python -c @"
import json, os, pathlib
p = pathlib.Path(os.environ['COMS_REG'])
seat = os.environ['COMS_SEAT']; now = os.environ['COMS_NOW']
if p.is_file():
    out = []; changed = False
    for line in p.read_text(encoding='utf-8', errors='replace').splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            r = json.loads(line)
        except Exception:
            continue
        if r.get('swarmbus_id') == seat:
            r['last_seen'] = now; changed = True
        out.append(r)
    if changed:
        p.write_text('\n'.join(json.dumps(x, separators=(',', ':')) for x in out) + '\n', encoding='utf-8')
        print('heartbeat: refreshed last_seen for ' + seat)
"@
      }
    }
    Write-Output $line
  }
  "send" {
    # R8: a mistyped flag (`--retian`) bound to Positional 1 and the command still
    # reported "sent". Reject a flag-shaped topic instead of publishing to it.
    if ($Topic -and $Topic.StartsWith('-')) { Write-Error "unknown flag: $Topic"; exit 2 }
    if (-not $Topic -or (-not $Message -and -not $File)) { Write-Error "usage: coms.ps1 send <topic> <message> [-Retain] [-File <path>] [-Multi | -Key <id>] [-Envelope [-Intent <intent>]]"; exit 2 }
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
    # Envelope (additive, opt-in): only when -Envelope is passed. Intent is
    # explicit (-Intent, default 'note') and validated — never inferred from
    # topic text. For file sends the envelope carries a file-ref (content_type
    # "file-ref") with sha256/size/uri; for text sends the raw message is
    # preserved under `body`. Topic and QoS1/retain transport are unchanged.
    # Existing raw-text consumers (listen/check/read) are untouched because the
    # default path is byte-for-byte identical to before.
    if ($Envelope.IsPresent) {
      $evSeat = "$(HostName)/$(Worktree)/$(if ($Agent) { Slug $Agent } else { '' })"
      $evIntent = if ($Intent) { $Intent } else { 'note' }
      if ($File) {
        $fs = Get-Item $File
        $evHash = (Get-FileHash $File -Algorithm SHA256).Hash.ToLower()
        $evRef = [ordered]@{
          uri    = $fs.FullName
          sha256 = $evHash
          size   = $fs.Length
        }
        $evBody = $evRef | ConvertTo-Json -Compress
        $evEnv = New-ComsEnvelope -From $evSeat -Topic $resolved -Body $evBody -ContentType "file-ref" -To (Resolve-ComsTarget $resolved) -Intent $evIntent
        Publish $resolved $evEnv -Retain:$retainOn
      } else {
        $evEnv = New-ComsEnvelope -From $evSeat -Topic $resolved -Body $Message -To (Resolve-ComsTarget $resolved) -Intent $evIntent
        Publish $resolved $evEnv -Retain:$retainOn
      }
    } elseif ($File) {
      Publish $resolved "" -Retain:$retainOn -Path $File
    } else {
      Publish $resolved $Message -Retain:$retainOn
    }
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
$AuthTlsPy
def on_msg(c, u, m):
    body = m.payload.decode('utf-8', 'replace')
    print('\n===== ' + m.topic + '  (' + str(len(m.payload)) + ' bytes) =====')
    print(body[:12000])
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
_auth(c)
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
$AuthTlsPy
while True:
    try:
        c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
        c.on_message = lambda cl, u, msg: print(msg.topic, msg.payload.decode(), flush=True)
        _auth(c)
        c.connect('$Broker', $Port, 60)
$subs
        c.loop_forever()
    except Exception as e:
        print('listener dropped:', e, flush=True)
        time.sleep(5)
"@
  }
  "archiver" {
    # Persistent envelope archiver: subscribe (like listen) but, instead of
    # printing to stdout, tee every message to a durable append-only log and
    # route unparseable/invalid "envelopes" to a dead-letter queue. This is the
    # dual-write observability hook — traffic remains reconstructable even after
    # retained topics are overwritten, and nothing is silently dropped.
    # Usage: coms.ps1 archiver [-Topic <topic>] [-Agent <role>] [-Dir <dir>]
    $dir = if ($env:COMS_ARCHIVE_DIR) { $env:COMS_ARCHIVE_DIR } else { Join-Path (Split-Path $PSCommandPath) ".coms_archive" }
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '-Dir' -or $Rest[$i] -eq '--dir' -and ($i + 1) -lt $Rest.Count) { $dir = $Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    if (-not $Topic -and -not $Agent) { Write-Error "usage: coms.ps1 archiver [-Topic <topic>] [-Agent <role>] [-Dir <dir>]"; exit 2 }
    $hn = HostName; $wt = Worktree
    $topics = if ($Topic) {
        $rt = Resolve-Topic $Topic
        if ($rt -notmatch '[#+]') { $rt = "$rt/#" }
        @($rt)
      } else { @(
        ((Resolve-Topic "inbox/$hn/$wt/$(Slug $Agent)") + "/#"),
        "inbox/$hn/$wt/all/#",
        "mentions/all/#"
      ) }
    $archive = Join-Path $dir "envelope.log"
    $dlq = Join-Path $dir "dlq.log"
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Write-Output ("archiving " + ($topics -join ", ") + " -> " + $archive + " (DLQ: " + $dlq + ")")
    $subs = ($topics | ForEach-Object { "        c.subscribe('$_')" }) -join "`n"
    python -c @"
import os, sys, time, json
import paho.mqtt.client as mqtt
$AuthTlsPy
ARCHIVE = r'$archive'.replace('\\\\','/')
DLQ = r'$dlq'.replace('\\\\','/')
VALINTENTS = ('note','request','response','alert','heartbeat','capability','signal','file','command','ack','error')
def _now():
    return time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
def _write(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'a', encoding='utf-8') as fh:
        fh.write(json.dumps(obj, ensure_ascii=False) + '\n')
def _reason(e):
    if not isinstance(e, dict): return 'not-an-object'
    if e.get('v') != 1: return 'v!=1'
    if not e.get('id'): return 'missing-id'
    if not e.get('from'): return 'missing-from'
    if e.get('intent') not in VALINTENTS: return 'invalid-intent'
    if e.get('seq') is None or not str(e.get('seq')).isdigit(): return 'seq-not-int'
    if e.get('topic') is None: return 'missing-topic'
    return ''
def on_message(cl, u, msg):
    raw = msg.payload.decode('utf-8', errors='replace')
    try:
        e = json.loads(raw)
    except Exception:
        _write(DLQ, {'ts': _now(), 'topic': msg.topic, 'reason': 'unparseable-json', 'payload': raw}); return
    why = _reason(e) if isinstance(e, dict) else 'not-envelope'
    if why == '':
        _write(ARCHIVE, {'archived_at': _now(), 'env': e, '_topic': msg.topic})
    else:
        _write(DLQ, {'ts': _now(), 'topic': msg.topic, 'reason': why, 'payload': raw})
while True:
    try:
        c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
        c.on_message = on_message
        _auth(c)
        c.connect('$Broker', $Port, 60)
$subs
        c.loop_forever()
    except Exception as e:
        print('archiver dropped:', e, flush=True)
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
$AuthTlsPy
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = lambda cl, u, msg: print(msg.topic, msg.payload.decode(), flush=True)
_auth(c)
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
$AuthTlsPy
hits = {}
def on_message(cl, u, msg):
    hits[msg.topic] = len(msg.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_message
_auth(c)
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
$AuthTlsPy
hits = {}
def on_message(cl, u, msg):
    hits[msg.topic] = len(msg.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_message
_auth(c)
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
$AuthTlsPy
topic = os.environ['COMS_NOTE_TOPIC']
got = []
def on_msg(c, u, m):
    got.append(m.payload)
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = on_msg
_auth(c)
c.connect('$Broker', $Port, 60)
c.subscribe(topic, qos=1)
c.loop_start(); time.sleep($wait); c.loop_stop(); c.disconnect()
if not got:
    sys.stderr.write('no message on ' + topic + ' in ${wait}s\n')
    sys.exit(1)
sys.stdout.write(got[0].decode('utf-8', 'replace'))
sys.stdout.write('\n--- %d B from %s\n' % (len(got[0]), topic))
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
$AuthTlsPy
topic = os.environ['COMS_VERIFY_TOPIC']
wait = int(os.environ['COMS_VERIFY_WAIT'])
got = []
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = lambda cl, u, m: got.append(m.payload)
_auth(c)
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
  "envelope-readiness" {
    # Report P2/P3 migration progress per the envelope migration plan: query
    # retained seat records (caps) and sample recent notes/ payloads, and print
    # whether the opt-in envelope has reached adoption thresholds. Read-only.
    if ($Rest -contains "--help") { Write-Output "usage: coms.ps1 envelope-readiness"; exit 0 }
    $wait = 4
    $i = 0
    while ($i -lt $Rest.Count) {
      if ($Rest[$i] -eq '--wait' -and ($i + 1) -lt $Rest.Count -and $Rest[$i + 1] -match '^\d+$') { $wait = [int]$Rest[$i + 1]; $i += 2 }
      else { $i++ }
    }
    $env:COMS_EWAIT = "$wait"
    python -c @"
import os, sys, time, json, re
import paho.mqtt.client as mqtt
$AuthTlsPy
wait = int(os.environ['COMS_EWAIT'])
got = []
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.on_message = lambda cl, u, m: got.append((m.topic, m.payload))
_auth(c)
try:
    c.connect('$Broker', $Port, 60)
except Exception as e:
    sys.stderr.write('UNKNOWN: connection failure: %s\n' % e)
    sys.exit(2)
c.subscribe('registry/#', qos=1)
c.subscribe('notes/#', qos=1)
c.loop_start(); time.sleep(wait); c.loop_stop()
try:
    c.disconnect()
except Exception:
    pass
seats = 0
caps_env = 0
notes_total = 0
notes_env = 0
for topic, payload in got:
    try:
        data = json.loads(payload.decode('utf-8', 'replace'))
    except Exception:
        data = None
    if topic.startswith('registry/'):
        seats += 1
        if isinstance(data, dict) and isinstance(data.get('caps'), list):
            caps_env += 1
    elif topic.startswith('notes/'):
        notes_total += 1
        if isinstance(data, dict) and data.get('v') == 1:
            notes_env += 1
print('seats_total      : %d' % seats)
print('seats_caps      : %d (%.0f%%)' % (caps_env, (100.0*caps_env/seats if seats else 0.0)))
print('notes_total      : %d' % notes_total)
print('notes_enveloped : %d (%.0f%%)' % (notes_env, (100.0*notes_env/notes_total if notes_total else 0.0)))
print('P2-entry (caps>80%% AND notes_env>90%%): %s' % ('YES' if (seats and caps_env/seats > 0.8 and notes_total and notes_env/notes_total > 0.9) else 'no'))
print('P3-entry (notes_env==notes_total for 7d): %s' % ('YES' if (notes_total and notes_env == notes_total) else 'no'))
sys.exit(0)
"@
  }
  default { Write-Output "commands: learn, register -Agent <role> [-Capabilities a,b,c] [-Todo .. -Done ..], roster [--stale N] [--purge-stale N], heartbeat [-Agent <role>], send <topic> <message> [-Retain] [-File <path>] [-Envelope [-Intent <intent>]], envelope-readiness, guard [files], listen -Agent <role>, check -Agent <role> [-NoNotes] [--dated], verify-retained <topic> [--wait N], topics [pattern] [--wait N], note <topic>, unregister -Agent <role>" }
}
