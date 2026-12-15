# Shared by the capacity and workspace-administrator samples. Requires fab 1.7+.
function ConvertFrom-FabJson {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text, [string]$Command = 'fab')
    # Native stderr warnings may precede JSON. Accept only a complete envelope.
    $clean = $Text -replace '\x1b\[[0-?]*[ -/]*[@-~]', ''
    $lines = $clean -split '\r?\n'
    $envelope = $null
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].TrimStart().StartsWith('{')) {
            try {
                $candidate = ($lines[$i..($lines.Count - 1)] -join "`n") | ConvertFrom-Json -ErrorAction Stop
                if ($candidate.PSObject.Properties['status'] -and $candidate.PSObject.Properties['result']) {
                    $envelope = $candidate
                    break
                }
            } catch { }
        }
    }
    if ($null -eq $envelope) {
        throw "$Command did not return a Fabric CLI JSON envelope. Requires fab 1.7+ with --output_format json. Check authentication and CLI diagnostics."
    }
    if ($envelope.status -ne 'Success') { throw "$Command failed: $($envelope.result.message) [$($envelope.result.error_code)]" }
    if ($null -eq $envelope.result) { throw "$Command returned an invalid result." }
    return $envelope
}

function Invoke-FabJson {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Arguments)
    $command = 'fab ' + ($Arguments -join ' ')
    $previousPreference = $ErrorActionPreference
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        # Capture native stderr in Windows PowerShell 5.1 as well as PS7.
        $ErrorActionPreference = 'Continue'
        $global:LASTEXITCODE = 0
        $raw = @(& fab @Arguments --output_format json 2>&1)
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousPreference }
    $text = ($raw | ForEach-Object { $_.ToString() }) -join "`n"
    if ($code -ne 0) { throw "$command failed (exit $code): $text" }
    return ConvertFrom-FabJson -Text $text -Command $command
}

function Get-FabricWorkspaces {
    $response = Invoke-FabJson -Arguments @('ls', '/', '-l')
    if (-not $response.result.PSObject.Properties['data'] -or $response.result.data -isnot [array]) {
        throw 'Workspace response is missing its JSON data array.'
    }
    foreach ($workspace in @($response.result.data)) {
        if ($null -eq $workspace) { throw 'Workspace JSON contains a null record.' }
        if (-not $workspace.id -or -not $workspace.name -or -not $workspace.PSObject.Properties['capacityId']) {
            throw 'Workspace JSON is missing id, name or capacityId. Refusing to infer capacity from display text.'
        }
        $workspace
    }
}

function Test-WorkspaceWithoutCapacity {
    param([Parameter(Mandatory)]$Workspace)
    # The name may be N/A even when an inaccessible capacity has an ID.
    return [string]::IsNullOrWhiteSpace([string]$Workspace.capacityId) -or ([string]$Workspace.capacityId -in @('N/A', 'None'))
}

function Get-FabricWorkspacePermissions {
    param([Parameter(Mandatory)][string]$WorkspaceName)
    $response = Invoke-FabJson -Arguments @('acl', 'ls', "/$WorkspaceName", '-l')
    if (-not $response.result.PSObject.Properties['data'] -or $response.result.data -isnot [array]) {
        throw "ACL response for '$WorkspaceName' is missing its JSON data array."
    }
    foreach ($permission in @($response.result.data)) {
        if ($null -eq $permission) { throw "ACL JSON for '$WorkspaceName' contains a null record." }
        if (-not $permission.objectId -or -not $permission.acl) { throw "ACL JSON for '$WorkspaceName' is missing objectId or acl." }
        $permission
    }
}

function Test-FabricGroupAdmin {
    param([object[]]$Permissions, [string]$AdminGroupName, [string]$AdminGroupId)
    $matches = @($Permissions | Where-Object {
        if ($AdminGroupId) { $_.objectId -eq $AdminGroupId }
        else { $_.type -eq 'Group' -and ($_.identity -eq $AdminGroupName -or $_.name -eq $AdminGroupName) }
    })
    if (-not $AdminGroupId -and @($matches | Select-Object -ExpandProperty objectId -Unique).Count -gt 1) {
        throw "Multiple identities match '$AdminGroupName'. Specify -AdminGroupId."
    }
    return @($matches | Where-Object { $_.acl -eq 'Admin' }).Count -gt 0
}
