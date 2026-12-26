$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$exe = Join-Path $root 'PoB - Passive Aggressive.exe'
$iconPath = Join-Path $env:TEMP ("pob-" + [guid]::NewGuid().ToString('N') + ".ico")
Add-Type -AssemblyName System.Drawing
$icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Join-Path $root 'runtime\Path{space}of{space}Building-PoE2.exe'))
try {
    $stream = [IO.File]::Create($iconPath)
    try { $icon.Save($stream) } finally { $stream.Dispose() }
    & $compiler /nologo /target:winexe /platform:x64 /optimize+ /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /reference:System.Web.Extensions.dll "/win32icon:$iconPath" "/out:$exe" (Join-Path $PSScriptRoot 'AssistantPoB.cs')
    if ($LASTEXITCODE) { throw "Launcher compilation failed." }
    Copy-Item -LiteralPath $exe -Destination (Join-Path $root "PoB Assistant.exe") -Force
} finally {
    $icon.Dispose()
    Remove-Item -LiteralPath $iconPath -ErrorAction SilentlyContinue
}
