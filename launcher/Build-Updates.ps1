$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $compiler /nologo /target:winexe /platform:x64 /optimize+ /reference:System.Web.Extensions.dll /reference:System.Xml.Linq.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll "/out:$root\runtime\AssistantUpdates.exe" (Join-Path $PSScriptRoot 'AssistantUpdates.cs')
if ($LASTEXITCODE) { throw 'Update helper compilation failed.' }
