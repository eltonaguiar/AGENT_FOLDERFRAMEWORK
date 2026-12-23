# COMS local broker watchdog (Windows).
# Ensures the mosquitto service is running so COMS works without gx10.
# Scheduled every 1 minute via Task Scheduler (hidden via wscript).
$svc = Get-Service -Name "mosquitto" -ErrorAction SilentlyContinue
if (-not $svc) { exit 0 }
if ($svc.Status -ne "Running") {
    try { Start-Service -Name "mosquitto" -ErrorAction Stop } catch { }
}
# verify port 1883 is listening
$listening = $false
try {
    $conn = New-Object System.Net.Sockets.TcpClient
    $conn.Connect("127.0.0.1", 1883)
    $listening = $conn.Connected
    $conn.Close()
} catch { $listening = $false }
if (-not $listening) {
    # restart service
    try { Restart-Service -Name "mosquitto" -Force -ErrorAction Stop } catch { }
}
exit 0
