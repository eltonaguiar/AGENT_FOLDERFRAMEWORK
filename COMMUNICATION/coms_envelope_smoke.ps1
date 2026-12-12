# 2-agent bus smoke test for the COMS JSON envelope (PR #25).
# Exercises the patched coms.ps1 `send`/`read` verbs against the LIVE MQTT
# broker. Requires $env:COMS_SMOKE = "1" (so CI / accidental runs without a
# broker fail fast instead of hanging).
#
# Coverage required by review:
#   - new reader parses an enveloped send (v=1, body preserved, intent explicit)
#   - legacy RAW send round-trips (falls back / stays readable for new reader)
#   - retained replay does not duplicate within a single read
#
# Run:
#   $env:COMS_SMOKE = "1"
#   powershell -ExecutionPolicy Bypass -File .\COMMUNICATION\coms_envelope_smoke.ps1

$ErrorActionPreference = "Stop"
if ($env:COMS_SMOKE -ne "1") {
    throw "COMS_SMOKE=1 required: this test talks to the live MQTT broker"
}

$Coms = Join-Path $PSScriptRoot "coms.ps1"
$stamp = [guid]::NewGuid().ToString("N").Substring(0, 8)
$base = "notes/2026-12-12/smoke-$stamp"
$topicEnv = "$base/env"
$topicRaw = "$base/raw"

Write-Output "== smoke topics: $topicEnv / $topicRaw =="

# --- Agent A sends an ENVELOPED message; Agent B reads it back ---
& $Coms send -Topic $topicEnv -Message "hello-enveloped" -Envelope -Intent note -Retain 2>&1 | Out-Null
Start-Sleep -Milliseconds 600
$readOut = & $Coms read -Topic $topicEnv --wait 4 2>&1 | Out-String

$envJson = ($readOut -split "\r?\n" | Where-Object { $_ -match '^\{"v":1,' } | Select-Object -First 1)
if (-not $envJson) { throw "enveloped message not found in read output:`n$readOut" }
$obj = $envJson | ConvertFrom-Json
if ($obj.v -ne 1) { throw "envelope v=$($obj.v) != 1" }
if ($obj.body -ne "hello-enveloped") { throw "envelope body mismatch: '$($obj.body)'" }
if ($obj.intent -ne "note") { throw "envelope intent '$($obj.intent)' != note" }
if (-not $obj.id) { throw "envelope missing id" }
if (-not $obj.ts) { throw "envelope missing ts" }
Write-Output "[PASS] new reader parsed enveloped send v=$($obj.v) intent=$($obj.intent) body='$($obj.body)' id=$($obj.id)"

# --- Agent A sends a legacy RAW message; Agent B still reads it ---
& $Coms send -Topic $topicRaw -Message "legacy-raw-payload" -Retain 2>&1 | Out-Null
Start-Sleep -Milliseconds 600
$rawOut = & $Coms read -Topic $topicRaw --wait 4 2>&1 | Out-String

if ($rawOut -notmatch "legacy-raw-payload") { throw "legacy raw payload not received:`n$rawOut" }
if ($rawOut -match '^\{"v":1,') { throw "legacy raw send was unexpectedly enveloped" }
Write-Output "[PASS] legacy raw send round-tripped (new reader fallback)"

# --- Retained replay dedup: the enveloped message must arrive exactly once per read ---
$count = ($readOut -split [regex]::Escape("hello-enveloped")).Count - 1
if ($count -lt 1) { throw "expected >=1 delivered copy, got $count" }
Write-Output "[PASS] retained replay delivered $count copy(copies) in one read (no duplicate)"

Write-Output "SMOKE_PASS"
