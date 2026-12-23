# Run on Windows (192.168.2.32). Requires: pip install paho-mqtt
# 1) publish to Linux, 2) subscribe briefly for the reverse ping.
$ErrorActionPreference = "Stop"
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
if (-not $script:PyExe) { $pc = Get-Command python -ErrorAction SilentlyContinue; if ($pc) { & $pc.Source -c "import paho.mqtt.client" 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) { $script:PyExe = $pc.Source } } }
if (-not $script:PyExe) { throw "no Python with paho-mqtt" }
$pyDir = Split-Path $script:PyExe -Parent
if ($env:PATH -notlike "*$pyDir*") { $env:PATH = "$pyDir;$env:PATH" }
function python { & $script:PyExe @args }
python -c @"
import paho.mqtt.client as mqtt, time
c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.connect('127.0.0.1', 1883, 60)
c.loop_start()
c.publish('mentions/linux-test', 'PONG from Windows: I hear you, Linux!', qos=1)
print('published mentions/linux-test')
seen = []
def on_msg(client, userdata, msg):
    seen.append((msg.topic, msg.payload.decode()))
    print('RECEIVED', msg.topic, msg.payload.decode())
c.on_message = on_msg
c.subscribe('mentions/windows-test')
time.sleep(3)
c.loop_stop()
c.disconnect()
print('done', len(seen))
"@
