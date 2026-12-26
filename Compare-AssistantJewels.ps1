param(
    [Parameter(Mandatory)][string]$CandidatesFile,
    [string[]]$Socket = @(),
    [double]$MinPhysicalHit = 0,
    [double]$MinElementalHit = 0,
    [double]$MinDps = 0
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$candidates = @(Get-Content -Raw -LiteralPath $CandidatesFile | ConvertFrom-Json)
if ($candidates.Count -lt 1 -or $candidates.Count -gt 20) {
    throw 'Provide 1 to 20 candidate jewels as a JSON array of {name, raw} objects.'
}
foreach ($candidate in $candidates) {
    if ([string]::IsNullOrWhiteSpace($candidate.raw) -or $candidate.raw.Length -gt 16000) {
        throw 'Every candidate needs non-empty PoB item text (up to 16,000 characters).'
    }
    if ([string]::IsNullOrWhiteSpace($candidate.name)) { throw 'Every candidate needs a name.' }
}

$baseline = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
if (-not $baseline.state.ready -or $baseline.state.build.calculating) { throw 'PoB is busy; try again when the build is ready.' }
$inspection = .\Send-AssistantCommand.ps1 inspect -Kind items | ConvertFrom-Json
$sockets = @($inspection.entries | Where-Object { $_.nodeId -and $_.allocated })
if ($Socket.Count) {
    $requested = @{}
    foreach ($name in $Socket) { $requested[$name] = $true }
    $sockets = @($sockets | Where-Object { $requested.ContainsKey($_.slot) })
    $missing = @($Socket | Where-Object { $_ -notin @($sockets | ForEach-Object slot) })
    if ($missing.Count) { throw "Unknown, unallocated, or non-jewel socket: $($missing -join ', ')" }
}
if (-not $sockets.Count) { throw 'No allocated jewel sockets found. Allocate sockets first or pass -Socket "Jewel <node id>".' }
if ($candidates.Count * $sockets.Count -gt 120) { throw 'This comparison would exceed 120 live recalculations. Select fewer candidates or sockets.' }

$results = [Collections.Generic.List[object]]::new()
$editsFile = Join-Path $PSScriptRoot '.assistant-bridge\jewel-preview.json'
foreach ($socket in $sockets) {
    foreach ($candidate in $candidates) {
        $current = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
        if ($current.xml -cne $baseline.xml) { throw 'Build changed during comparison; stop and inspect the open build.' }
        $edit = @(@{ op = 'equip_item'; slot = $socket.slot; raw = [string]$candidate.raw })
        ConvertTo-Json -InputObject $edit -Depth 8 | Set-Content -LiteralPath $editsFile
        $applied = $false
        try {
            $after = .\Send-AssistantCommand.ps1 edit -ExpectedRevision $current.state.revision -EditsFile $editsFile | ConvertFrom-Json
            $applied = $true
            $stats = $after.build.stats
            $results.Add([pscustomobject]@{
                candidate = [string]$candidate.name; socket = $socket.slot
                previousItem = $socket.name; life = $stats.Life; energyShield = $stats.EnergyShield
                fullDps = $stats.FullDPS; totalDps = $stats.TotalDPS; totalEhp = $stats.TotalEHP
                physicalMaxHit = $stats.PhysicalMaximumHitTaken; fireMaxHit = $stats.FireMaximumHitTaken
                coldMaxHit = $stats.ColdMaximumHitTaken; lightningMaxHit = $stats.LightningMaximumHitTaken
                chaosMaxHit = $stats.ChaosMaximumHitTaken
                delta = [pscustomobject]@{
                    life = [double]$stats.Life - [double]$baseline.state.build.stats.Life
                    energyShield = [double]$stats.EnergyShield - [double]$baseline.state.build.stats.EnergyShield
                    totalDps = [double]$stats.TotalDPS - [double]$baseline.state.build.stats.TotalDPS
                    totalEhp = [double]$stats.TotalEHP - [double]$baseline.state.build.stats.TotalEHP
                    physicalMaxHit = [double]$stats.PhysicalMaximumHitTaken - [double]$baseline.state.build.stats.PhysicalMaximumHitTaken
                    fireMaxHit = [double]$stats.FireMaximumHitTaken - [double]$baseline.state.build.stats.FireMaximumHitTaken
                    coldMaxHit = [double]$stats.ColdMaximumHitTaken - [double]$baseline.state.build.stats.ColdMaximumHitTaken
                    lightningMaxHit = [double]$stats.LightningMaximumHitTaken - [double]$baseline.state.build.stats.LightningMaximumHitTaken
                    chaosMaxHit = [double]$stats.ChaosMaximumHitTaken - [double]$baseline.state.build.stats.ChaosMaximumHitTaken
                }
            })
        } finally {
            if ($applied) {
                $state = .\Send-AssistantCommand.ps1 state | ConvertFrom-Json
                if ($state.canUndo) { $null = .\Send-AssistantCommand.ps1 undo -ExpectedRevision $state.revision | ConvertFrom-Json }
                else { throw 'Cannot undo jewel preview: build changed. Inspect the open build and before-edit.xml.' }
            }
        }
    }
}

$final = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
if ($final.xml -cne $baseline.xml) { throw 'Jewel comparison did not restore the original build XML.' }
$qualified = @($results | Where-Object {
    $elemental = @($_.fireMaxHit, $_.coldMaxHit, $_.lightningMaxHit) | Measure-Object -Minimum
    $_.physicalMaxHit -ge $MinPhysicalHit -and $elemental.Minimum -ge $MinElementalHit -and $_.totalDps -ge $MinDps
})
$frontier = @($qualified | Where-Object {
    $candidate = $_; $dominated = $false
    foreach ($other in $qualified) {
        if ([object]::ReferenceEquals($candidate, $other)) { continue }
        $noWorse = $other.totalDps -ge $candidate.totalDps -and $other.totalEhp -ge $candidate.totalEhp -and
            $other.physicalMaxHit -ge $candidate.physicalMaxHit -and $other.fireMaxHit -ge $candidate.fireMaxHit -and
            $other.coldMaxHit -ge $candidate.coldMaxHit -and $other.lightningMaxHit -ge $candidate.lightningMaxHit -and
            $other.chaosMaxHit -ge $candidate.chaosMaxHit
        $better = $other.totalDps -gt $candidate.totalDps -or $other.totalEhp -gt $candidate.totalEhp -or
            $other.physicalMaxHit -gt $candidate.physicalMaxHit -or $other.fireMaxHit -gt $candidate.fireMaxHit -or
            $other.coldMaxHit -gt $candidate.coldMaxHit -or $other.lightningMaxHit -gt $candidate.lightningMaxHit -or
            $other.chaosMaxHit -gt $candidate.chaosMaxHit
        if ($noWorse -and $better) { $dominated = $true; break }
    }
    -not $dominated
})
@{
    baseline = @{ life = $baseline.state.build.stats.Life; energyShield = $baseline.state.build.stats.EnergyShield
        totalDps = $baseline.state.build.stats.TotalDPS; totalEhp = $baseline.state.build.stats.TotalEHP }
    socketsTested = @($sockets | ForEach-Object slot); results = @($results); qualifiedCount = $qualified.Count
    frontier = @($frontier); constraints = @{ minPhysicalHit = $MinPhysicalHit; minElementalHit = $MinElementalHit; minDps = $MinDps }
    restored = $true; revision = $final.state.revision
} | ConvertTo-Json -Depth 16
