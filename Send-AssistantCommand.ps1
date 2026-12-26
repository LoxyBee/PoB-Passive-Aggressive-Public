param(
    [ValidateSet('state', 'guide', 'diagnose', 'balance_attributes', 'export_xml', 'new_build', 'set_level', 'undo', 'inspect', 'edit', 'save_draft', 'routes','dependencies','discover_clusters','simulate_batch','simulate_tree','simulation_status','check_pathing','optimize_tree','optimize_build','compare_jewels','compare_gear','compare_supports')]
    [string]$Command = 'state',
    [int]$ExpectedRevision = -1,
    [int]$Level,
    [string]$Name,
    [string]$Kind,
    [string]$Query = '',
    [switch]$AllocatedOnly,
    [string]$EditsFile,
    [int]$TargetId,
    [int]$Limit = 5,
    [int]$TimeoutSeconds = 20,
    [hashtable]$Constraints
)
$ErrorActionPreference = 'Stop'
$connection = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '.assistant-bridge\connection.json') | ConvertFrom-Json
$heartbeatPath = Join-Path $connection.directory 'heartbeat.json'
if (-not (Test-Path -LiteralPath $heartbeatPath)) { throw 'Bridge has not started. Inspect the session startup.log.' }
if (((Get-Date).ToUniversalTime() - (Get-Item -LiteralPath $heartbeatPath).LastWriteTimeUtc).TotalSeconds -gt 15) {
    throw 'Bridge heartbeat is stale. The client may be closed or unresponsive.'
}
$requestPath = Join-Path $connection.directory 'request.json'
$responsePath = Join-Path $connection.directory 'response.json'
$lock = $null
try {
    $lock = [IO.File]::Open((Join-Path $connection.directory 'client.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    if (Test-Path -LiteralPath $requestPath) { throw 'A request is pending. Do not retry a mutation without reading state.' }
    $request = @{ id = [guid]::NewGuid().ToString('N'); session = $connection.session; command = $Command
        expectedRevision = $ExpectedRevision; level = $Level; name = $Name
        expires = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $TimeoutSeconds }
    $request.kind = $Kind
    $request.query = $Query
    $request.allocatedOnly = [bool]$AllocatedOnly
    $request.targetId = $TargetId
    $request.limit = $Limit
    if ($Constraints) { $request.constraints = $Constraints }
    if ($Command -in 'edit','simulate_tree','simulate_batch','compare_jewels' -or ($Command -eq 'compare_gear' -and $EditsFile)) {
        $request.edits = @(Get-Content -Raw -LiteralPath $EditsFile | ConvertFrom-Json)
    }
    [IO.File]::WriteAllText("$requestPath.tmp", ($request | ConvertTo-Json -Compress -Depth 20), [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath "$requestPath.tmp" -Destination $requestPath
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        # Lua replaces the previous reply between polls. Allow replacement
        # while reading and poll the same request if the file is briefly absent.
        $reply = $null
        try {
            $stream = [IO.File]::Open($responsePath, 'Open', 'Read', [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
            try {
                $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
                try { $reply = $reader.ReadToEnd() } finally { $reader.Dispose() }
            } finally { $stream.Dispose() }
        } catch [IO.FileNotFoundException] {
            # No reply yet.
        }
        if ($reply) {
            $response = $reply | ConvertFrom-Json
            if ($response.id -eq $request.id) {
                if (-not $response.ok) { throw $response.error }
                $response.result | ConvertTo-Json -Depth 20
                return
            }
        }
        Start-Sleep -Milliseconds 100
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Timed out; outcome unknown. Read state before retrying an edit. Ensure the app is responsive.'
} finally {
    if ($lock) { $lock.Dispose() }
}
