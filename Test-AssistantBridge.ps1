# Exercises the running GUI app via its local bridge; no desktop automation.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
function State { .\Send-AssistantCommand.ps1 state | ConvertFrom-Json }
function Check($ok, $message) { if (-not $ok) { throw $message } }
function Edit($edits) {
    ConvertTo-Json -InputObject @($edits) -Depth 10 | Set-Content '.assistant-bridge\integration-edits.json'
    $s = State
    .\Send-AssistantCommand.ps1 edit -ExpectedRevision $s.revision -EditsFile '.assistant-bridge\integration-edits.json' | ConvertFrom-Json
}
function Undo {
    $s = State
    .\Send-AssistantCommand.ps1 undo -ExpectedRevision $s.revision | ConvertFrom-Json
}
$baseline = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
$skills = .\Send-AssistantCommand.ps1 inspect -Kind skills | ConvertFrom-Json
$items = .\Send-AssistantCommand.ps1 inspect -Kind items | ConvertFrom-Json
$nodes = .\Send-AssistantCommand.ps1 inspect -Kind nodes -AllocatedOnly | ConvertFrom-Json
Check ($baseline.state.build.name -eq 'Unnamed build' -and -not $baseline.state.build.unsaved -and
    $baseline.state.build.level -eq 1 -and $baseline.state.build.class -eq 'Ranger' -and
    @($skills.entries).Count -eq 0 -and @($items.entries | Where-Object {$_.id -ne 0}).Count -eq 0 -and
    @($nodes.entries).Count -eq 1) 'Requires a fresh empty Ranger build; existing builds will not be touched.'
$passed = [Collections.Generic.List[string]]::new()
$after = .\Send-AssistantCommand.ps1 set_level -ExpectedRevision $baseline.state.revision -Level 20 | ConvertFrom-Json
Check ($after.build.level -eq 20 -and $after.build.stats.Life -gt $baseline.state.build.stats.Life) 'Level calculation failed'
$null = Undo
$passed.Add('Level recalculation and undo')
$after = Edit @(@{op='set_class';id=7}, @{op='set_ascendancy';id=1},
    @{op='set_skill_group';label='Integration Spark';gems=@(@{id='Metadata/Items/Gems/SkillGemSpark';level=1})},
    @{op='set_config';name='conditionMoving';value=$true})
Check ($after.build.class -eq 'Sorceress' -and $after.build.ascendancy -eq 'Stormweaver' -and $after.build.config.conditionMoving) 'Class/config failed'
$gems = .\Send-AssistantCommand.ps1 inspect -Kind skills | ConvertFrom-Json
Check ($gems.entries[0].gems[0].name -eq 'Spark' -and $after.build.stats.TotalDPS -gt 0) 'Skill calculation failed'
$null = Undo
$passed.Add('Class, ascendancy, skill, config and undo')
$after = Edit @(@{op='allocate_node';id=56651},
    @{op='equip_item';slot='Ring 1';raw="Rarity: Rare`nBridge Test`nIron Ring`n--------`n+25 to maximum Life"})
$items = .\Send-AssistantCommand.ps1 inspect -Kind items | ConvertFrom-Json
$nodes = .\Send-AssistantCommand.ps1 inspect -Kind nodes -AllocatedOnly | ConvertFrom-Json
Check (@($items.entries | Where-Object {$_.slot -eq 'Ring 1' -and $_.id -gt 0}).Count -eq 1) 'Equipment failed'
Check (@($nodes.entries | Where-Object {$_.id -eq 56651}).Count -eq 1) 'Allocation failed'
$null = Undo
$passed.Add('Passive, equipment and undo')
$s = State
$rejected = $false
try { .\Send-AssistantCommand.ps1 set_level -ExpectedRevision ($s.revision - 1) -Level 90 | Out-Null }
catch { $rejected = $_.Exception.Message -match 'Build changed' }
Check $rejected 'Stale revision accepted'
$passed.Add('Stale revision rejected')
$rejected = $false
try { Edit @(@{op='set_class';id=7},@{op='unsupported_test_operation'}) | Out-Null }
catch { $rejected = $_.Exception.Message -match 'Unsupported edit' }
Check $rejected 'Invalid batch accepted'
$final = .\Send-AssistantCommand.ps1 export_xml | ConvertFrom-Json
Check ($final.xml -ceq $baseline.xml) 'Undo/rollback did not restore exact baseline XML'
$passed.Add('Failed batch rollback; final XML identical to baseline')
$name = 'Integration-' + [guid]::NewGuid().ToString('N')
$draft = .\Send-AssistantCommand.ps1 save_draft -ExpectedRevision $final.state.revision -Name $name | ConvertFrom-Json
Check ((Get-Content -LiteralPath $draft.path -Raw) -ceq $final.xml) 'Draft differs from live build'
$rejected = $false
try { .\Send-AssistantCommand.ps1 save_draft -ExpectedRevision $final.state.revision -Name $name | Out-Null }
catch { $rejected = $_.Exception.Message -match 'already exists' }
Check $rejected 'Draft overwrite allowed'
$passed.Add('Draft save and overwrite protection')
@{ testedAt = [DateTimeOffset]::Now.ToString('o'); passed = @($passed); draft = $draft.path } |
    ConvertTo-Json -Depth 5 | Tee-Object -FilePath '.assistant-bridge\integration-result.json'
