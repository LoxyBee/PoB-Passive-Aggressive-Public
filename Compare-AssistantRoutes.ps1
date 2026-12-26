param([Parameter(Mandatory)][int]$TargetId, [ValidateRange(1,12)][int]$Limit = 5,
    [double]$MinPhysicalHit = 0, [double]$MinElementalHit = 0, [double]$MinChaosHit = 0,
    [double]$MinTotalEhp = 0, [double]$MinDps = 0,
    [ValidateSet('Dps','TotalEhp','PhysicalHit','ElementalHit','ChaosHit')][string]$Objective = 'Dps')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$baseline = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
if (-not $baseline.state.ready -or $baseline.state.build.calculating) { throw 'PoB is busy; try again when the build is ready.' }
$candidates = .\Send-AssistantCommand.ps1 routes -TargetId $TargetId -Limit $Limit | ConvertFrom-Json
if ($candidates.revision -ne $baseline.state.revision) { throw 'Build changed during route discovery; try again.' }
$results = [Collections.Generic.List[object]]::new()
$file = Join-Path $PSScriptRoot '.assistant-bridge\route-preview.json'
foreach ($route in $candidates.routes) {
    $current = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
    if ($current.xml -cne $baseline.xml) { throw 'Build changed during comparison; stop and inspect the open build.' }
    $edit = @(@{op='allocate_route';nodes=@($route.nodes)})
    ConvertTo-Json -InputObject $edit -Depth 8 | Set-Content -LiteralPath $file
    $applied = $false
    try {
        $after = .\Send-AssistantCommand.ps1 edit -ExpectedRevision $current.state.revision -EditsFile $file | ConvertFrom-Json
        $applied = $true
        $stats = $after.build.stats
        $results.Add([pscustomobject]@{
            cost = $route.cost; nodes = $route.nodes; root = $route.root; travelStats = $route.stats
            life = $stats.Life; energyShield = $stats.EnergyShield; fullDps = $stats.FullDPS
            totalDps = $stats.TotalDPS; totalEhp = $stats.TotalEHP
            physicalMaxHit = $stats.PhysicalMaximumHitTaken
            fireMaxHit = $stats.FireMaximumHitTaken
            coldMaxHit = $stats.ColdMaximumHitTaken
            lightningMaxHit = $stats.LightningMaximumHitTaken
            chaosMaxHit = $stats.ChaosMaximumHitTaken
            elementalMaxHit = (@($stats.FireMaximumHitTaken, $stats.ColdMaximumHitTaken, $stats.LightningMaximumHitTaken) | Measure-Object -Minimum).Minimum
        })
    } finally {
        if ($applied) {
            $state = .\Send-AssistantCommand.ps1 state | ConvertFrom-Json
            if ($state.canUndo) { $null = .\Send-AssistantCommand.ps1 undo -ExpectedRevision $state.revision | ConvertFrom-Json }
            else { throw 'Cannot undo route preview: build changed. Inspect the open build and before-edit.xml.' }
        }
    }
}
$final = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
if ($final.xml -cne $baseline.xml) { throw 'Route comparison did not restore the original build XML.' }
$qualified = @($results | Where-Object {
    $elemental = @($_.fireMaxHit, $_.coldMaxHit, $_.lightningMaxHit) | Measure-Object -Minimum
    $_.physicalMaxHit -ge $MinPhysicalHit -and $elemental.Minimum -ge $MinElementalHit -and
    $_.chaosMaxHit -ge $MinChaosHit -and $_.totalEhp -ge $MinTotalEhp -and $_.totalDps -ge $MinDps
})
$frontier = @($qualified | Where-Object {
    $candidate = $_
    $dominated = $false
    foreach ($other in $qualified) {
        if ([object]::ReferenceEquals($candidate, $other)) { continue }
        $noWorse = $other.cost -le $candidate.cost -and
            $other.totalDps -ge $candidate.totalDps -and
            $other.totalEhp -ge $candidate.totalEhp -and
            $other.physicalMaxHit -ge $candidate.physicalMaxHit -and
            $other.fireMaxHit -ge $candidate.fireMaxHit -and
            $other.coldMaxHit -ge $candidate.coldMaxHit -and
            $other.lightningMaxHit -ge $candidate.lightningMaxHit -and
            $other.chaosMaxHit -ge $candidate.chaosMaxHit
        $better = $other.cost -lt $candidate.cost -or $other.totalDps -gt $candidate.totalDps -or
            $other.totalEhp -gt $candidate.totalEhp -or $other.physicalMaxHit -gt $candidate.physicalMaxHit -or
            $other.fireMaxHit -gt $candidate.fireMaxHit -or $other.coldMaxHit -gt $candidate.coldMaxHit -or
            $other.lightningMaxHit -gt $candidate.lightningMaxHit -or $other.chaosMaxHit -gt $candidate.chaosMaxHit
        if ($noWorse -and $better) { $dominated = $true; break }
    }
    -not $dominated
})
$objectiveProperty = switch ($Objective) {
    'Dps' { 'totalDps' }
    'TotalEhp' { 'totalEhp' }
    'PhysicalHit' { 'physicalMaxHit' }
    'ElementalHit' { 'elementalMaxHit' }
    'ChaosHit' { 'chaosMaxHit' }
}
$recommendations = @($qualified | Sort-Object -Property @{
    Expression = { $_.$objectiveProperty }; Descending = $true
}, @{ Expression = 'totalDps'; Descending = $true }, @{ Expression = 'totalEhp'; Descending = $true },
@{ Expression = 'cost'; Descending = $false } | Select-Object -First 3)
@{ baseline = @{life=$baseline.state.build.stats.Life; totalDps=$baseline.state.build.stats.TotalDPS;
    totalEhp=$baseline.state.build.stats.TotalEHP; physicalMaxHit=$baseline.state.build.stats.PhysicalMaximumHitTaken;
    chaosMaxHit=$baseline.state.build.stats.ChaosMaximumHitTaken}; targetId=$TargetId; routes=@($results);
    objective=$Objective; recommendations=$recommendations; qualifiedCount=$qualified.Count; frontier=@($frontier);
    constraints=@{minPhysicalHit=$MinPhysicalHit; minElementalHit=$MinElementalHit; minChaosHit=$MinChaosHit;
        minTotalEhp=$MinTotalEhp;minDps=$MinDps};
    restored=$true; revision=$final.state.revision } | ConvertTo-Json -Depth 12
