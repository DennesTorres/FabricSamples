[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Position=0)][ValidateSet('list','list-noadmin','set-admin')][string]$Mode = 'list-noadmin',
    [Parameter(Position=1)][string]$AdminGroupName = 'PowerBIAdmins',
    [Parameter(Position=2)][string]$AdminGroupId
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Reusable.ps1')
if ($Mode -eq 'set-admin') {
    $groupGuid = [guid]::Empty
    if (-not [guid]::TryParse($AdminGroupId, [ref]$groupGuid) -or $groupGuid -eq [guid]::Empty) { throw '-AdminGroupId must be a nonempty group object GUID for set-admin.' }
    $AdminGroupId = $groupGuid.ToString()
}
$workspaces = @(Get-FabricWorkspaces)
if ($Mode -eq 'list') {
    $workspaces | Format-Table name, id, capacityName, capacityId, capacityRegion
    return
}
# Finish every ACL read before writing. A failed read aborts the entire scan.
$withoutAdmin = @(
    foreach ($workspace in $workspaces) {
        if ($workspace.name -like '*.Personal') { continue }
        $permissions = @(Get-FabricWorkspacePermissions -WorkspaceName $workspace.name)
        if (-not (Test-FabricGroupAdmin -Permissions $permissions -AdminGroupName $AdminGroupName -AdminGroupId $AdminGroupId)) { $workspace }
    }
)
if ($Mode -eq 'list-noadmin') {
    $withoutAdmin | Format-Table name, id, capacityName, capacityId, capacityRegion
    return
}
Write-Host "Selected $($withoutAdmin.Count) workspace(s) missing Admin access for $AdminGroupId."
foreach ($workspace in $withoutAdmin) {
    if ($PSCmdlet.ShouldProcess($workspace.name, "Grant Admin to $AdminGroupId")) {
        $null = Invoke-FabJson -Arguments @('acl', 'set', "/$($workspace.name)", '-I', $AdminGroupId, '-R', 'Admin', '-f')
        Write-Host "Admin access updated: $($workspace.name)"
    }
}
