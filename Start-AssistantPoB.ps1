param([switch]$Visible, [switch]$KeepAlive)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$bridgeRoot = Join-Path $root '.assistant-bridge'
New-Item -ItemType Directory -Force -Path $bridgeRoot | Out-Null
$connectionPath = Join-Path $bridgeRoot 'connection.json'
if (Test-Path -LiteralPath $connectionPath) {
    $previous = Get-Content -Raw -LiteralPath $connectionPath | ConvertFrom-Json
    $heartbeat = Join-Path $previous.directory 'heartbeat.json'
    if ((Test-Path -LiteralPath $heartbeat) -and
        ((Get-Date).ToUniversalTime() - (Get-Item -LiteralPath $heartbeat).LastWriteTimeUtc).TotalSeconds -lt 15) {
        Write-Output 'Already connected. No additional instance started.'
        return
    }
}
$session = [guid]::NewGuid().ToString('N')
$sessionDir = Join-Path $bridgeRoot $session
New-Item -ItemType Directory -Path $sessionDir | Out-Null
$exe = Join-Path $root 'runtime\Path{space}of{space}Building-PoE2.exe'
@{ session = $session; directory = $sessionDir } | ConvertTo-Json |
    ForEach-Object { [IO.File]::WriteAllText((Join-Path $root 'src\assistant-connection.json'), $_, [Text.UTF8Encoding]::new($false)) }
try {
    $style = if ($Visible) { 'Normal' } else { 'Hidden' }
    $process = Start-Process -FilePath $exe -WorkingDirectory (Join-Path $root 'runtime') -WindowStyle $style -PassThru
    @{ session = $session; directory = $sessionDir; pid = $process.Id } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $bridgeRoot 'connection.json') -Encoding utf8
    Write-Output 'Waiting for the live PoB connection...'
    $deadline = [DateTime]::UtcNow.AddSeconds(50)
    while (-not (Test-Path -LiteralPath (Join-Path $sessionDir 'heartbeat.json'))) {
        if ([DateTime]::UtcNow -gt $deadline) { throw "No heartbeat. Inspect $sessionDir\startup.log and error.log." }
        Start-Sleep -Milliseconds 200
    }
    Write-Output "Connected to PoB. Session: $session"
    if ($KeepAlive) { $process.WaitForExit() }
} finally {
    Remove-Item Env:\POB_ASSISTANT_DIR -ErrorAction SilentlyContinue
    Remove-Item Env:\POB_ASSISTANT_SESSION -ErrorAction SilentlyContinue
}
