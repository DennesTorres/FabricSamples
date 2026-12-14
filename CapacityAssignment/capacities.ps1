[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Position=0)]
    [ValidateSet('list','list-nocap','assign','replace','list-noadmin','set-admin')]
    [string]$Mode = 'list',
    [Parameter(Position=1)][string]$CapacityId,
    [Parameter(Position=2)][string]$SourceCapacityId,
    [string]$AdminGroupName = 'PowerBIAdmins',
    [string]$AdminGroupId
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Reusable.ps1')
# Preserve the combined interface from fabCLI and the separate admin sample.
if ($Mode -in @('list-noadmin','set-admin')) {
    & (Join-Path $PSScriptRoot '..\fabCLIPermissions\Manage-FabricAdmins.ps1') -Mode $Mode -AdminGroupName $AdminGroupName -AdminGroupId $AdminGroupId -WhatIf:$WhatIfPreference
    return
}
if ($Mode -in @('assign','replace')) {
    $targetGuid = [guid]::Empty
    if (-not [guid]::TryParse($CapacityId, [ref]$targetGuid) -or $targetGuid -eq [guid]::Empty) { throw '-CapacityId must be a nonempty destination capacity GUID.' }
    $CapacityId = $targetGuid.ToString()
    if ($Mode -eq 'replace' -and [string]::IsNullOrWhiteSpace($SourceCapacityId)) { throw '-SourceCapacityId (current capacity ID or name) is required for replace.' }
    $sourceGuid = [guid]::Empty
    if ($SourceCapacityId -and [guid]::TryParse($SourceCapacityId, [ref]$sourceGuid)) { $SourceCapacityId = $sourceGuid.ToString() }
    if ($Mode -eq 'replace' -and $CapacityId -eq $SourceCapacityId) { throw 'Source and target capacity IDs must differ.' }
}
$workspaces = @(Get-FabricWorkspaces)
switch ($Mode) {
    'list' {
        $workspaces | Format-Table name, id, capacityName, capacityId, capacityRegion
        return
    }
    'list-nocap' {
        $workspaces | Where-Object { Test-WorkspaceWithoutCapacity $_ } | Format-Table name, id, capacityName, capacityId, capacityRegion
        return
    }
    'assign' { $selected = @($workspaces | Where-Object { Test-WorkspaceWithoutCapacity $_ }) }
    'replace' {
        $selected = @($workspaces | Where-Object { -not (Test-WorkspaceWithoutCapacity $_) -and ($_.capacityId -eq $SourceCapacityId -or $_.capacityName -eq $SourceCapacityId) })
        $sourceIds = @($selected | Select-Object -ExpandProperty capacityId -Unique)
        if ($sourceIds.Count -gt 1) { throw 'Source name matches multiple capacities. Use the source capacity ID.' }
    }
}
# Personal workspaces are visible in ls but are not bulk assignment targets.
$selected = @($selected | Where-Object { $_.name -notlike '*.Personal' -and $_.capacityId -ne $CapacityId })
Write-Host "Selected $($selected.Count) workspace(s) for $Mode."
foreach ($workspace in $selected) {
    if ($PSCmdlet.ShouldProcess($workspace.name, "Assign capacity $CapacityId")) {
        $body = @{ capacityId = $CapacityId } | ConvertTo-Json -Compress
        $null = Invoke-FabJson -Arguments @('api', "workspaces/$($workspace.id)/assignToCapacity", '-X', 'post', '-i', $body)
        Write-Host "Assignment request accepted: $($workspace.name)"
    }
}
