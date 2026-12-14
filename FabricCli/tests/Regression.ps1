# Offline only: fab is shadowed by a local function. No real CLI/service calls.
$ErrorActionPreference = 'Stop'
trap { Write-Host $_.ScriptStackTrace; throw }
$repo = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'FabricCli\Reusable.ps1')
$global:passed = 0
function Assert($Condition, [string]$Message) {
    if (-not $Condition) { throw "FAILED: $Message" }
    $global:passed++
}
function Assert-Throws([scriptblock]$Action, [string]$Pattern) {
    try { & $Action | Out-Null } catch {
        Assert ($_.ToString() -like "*$Pattern*") "Expected '$Pattern', got $_"
        return
    }
    throw "FAILED: Expected exception containing '$Pattern'"
}
function Envelope($Data) { @{status='Success';result=@{data=@($Data)}} | ConvertTo-Json -Depth 10 -Compress }
$global:source = '11111111-1111-1111-1111-111111111111'
$global:target = '22222222-2222-2222-2222-222222222222'
$global:group = '33333333-3333-3333-3333-333333333333'
$global:spaces = @(
    @{id='w1';name='Long finance workspace 日本.Workspace';capacityId=$source;capacityName='Original';capacityRegion='west'},
    @{id='w2';name='Unassigned.Workspace';capacityId=$null;capacityName='N/A';capacityRegion='Unknown'},
    @{id='w3';name='Hidden capacity.Workspace';capacityId='44444444-4444-4444-4444-444444444444';capacityName='N/A';capacityRegion='Unknown'},
    @{id='w4';name='Already target.Workspace';capacityId=$target;capacityName='Target';capacityRegion='west'},
    @{id='w5';name='Mine.Personal';capacityId=$source;capacityName='Original';capacityRegion='west'}
)
$global:calls = [System.Collections.Generic.List[object]]::new()
$global:failRead = $false
$global:failWrite = $false
$global:missingCapacity = $false
$global:missingData = $false
function fab {
    # No external executable can be reached from this harness.
    $a = @($args)
    $global:calls.Add($a)
    $global:LASTEXITCODE = 0
    if ($a[-2] -ne '--output_format' -or $a[-1] -ne 'json') { throw 'JSON flag missing' }
    if ($a[0] -eq 'auth') { throw 'Unexpected authentication call' }
    if ($a[0] -eq 'ls') {
        if ($a[1] -ne '/') { throw 'Workspace query depends on CLI cwd' }
        if ($global:missingData) { return '{"status":"Success","result":{}}' }
        if ($global:missingCapacity) { return Envelope @(@{id='broken';name='Broken.Workspace';capacityName='N/A'}) }
        return Envelope $global:spaces
    }
    if ($a[0] -eq 'acl' -and $a[1] -eq 'ls') {
        if ($global:failRead -and $a[2] -eq '/Unassigned.Workspace') {
            return '{"status":"Failure","result":{"message":"Forbidden","error_code":"403"}}'
        }
        $role = if ($a[2] -eq '/Hidden capacity.Workspace') { 'Admin' } else { 'Viewer' }
        return Envelope @(@{objectId=$global:group;identity='PowerBIAdmins';name='PowerBIAdmins';type='Group';acl=$role})
    }
    if ($a[0] -eq 'api' -or ($a[0] -eq 'acl' -and $a[1] -eq 'set')) {
        if ($global:failWrite) { $global:LASTEXITCODE=7; return 'simulated native error' }
        return '{"status":"Success","result":{"message":"Accepted"}}'
    }
    throw "Unexpected mocked fab call: $a"
}
function Mutations { @($global:calls | Where-Object { $_[0] -eq 'api' -or ($_[0] -eq 'acl' -and $_[1] -eq 'set') }) }
$capacityScript = Join-Path $repo 'CapacityAssignment\capacities.ps1'
$adminScript = Join-Path $repo 'fabCLIPermissions\Manage-FabricAdmins.ps1'

# Parse the actual emitted envelope, preserving full strings regardless of width.
$text = "Warning with {braces}`n" + (Envelope $spaces)
$data = (ConvertFrom-FabJson $text).result.data
Assert ($data.Count -eq 5) 'One object per workspace'
Assert ($data[0].name -eq $spaces[0].name) 'Full Unicode/long name survives'
Assert (@((ConvertFrom-FabJson (Envelope @())).result.data).Count -eq 0) 'Empty array'
Assert-Throws { ConvertFrom-FabJson 'not json' } 'JSON envelope'
Assert-Throws { ConvertFrom-FabJson '{"status":"Failure","result":{"message":"Denied"}}' } 'Denied'
Assert-Throws { ConvertFrom-FabJson '' } 'JSON envelope'
Assert-Throws { ConvertFrom-FabJson '{"status":"Success","result":null}' } 'invalid result'

# Both launchers use script-relative file paths (unrelated working directories).
Assert ((Get-Content (Join-Path $repo 'CapacityAssignment\capacities.bat') -Raw).Contains('%~dp0capacities.ps1')) 'Capacity launcher path'
Assert ((Get-Content (Join-Path $repo 'fabCLIPermissions\Manage-FabricAdmins.bat') -Raw).Contains('%~dp0Manage-FabricAdmins.ps1')) 'Admin launcher path'
Push-Location $env:TEMP
try {
    & $capacityScript list | Out-Null
    Assert ((Mutations).Count -eq 0) 'list is read only'
    $listing = & $capacityScript list-nocap | Out-String -Width 4096
    Assert ($listing.Contains('Unassigned.Workspace') -and -not $listing.Contains('Hidden capacity.Workspace')) 'list-nocap uses capacity ID'
    $global:calls.Clear()
    & $capacityScript assign -CapacityId $target -Confirm:$false | Out-Null
    $writes = @(Mutations)
    Assert ($writes.Count -eq 1) 'assign selects only genuinely unassigned workspace'
    Assert ($writes[0][1] -eq 'workspaces/w2/assignToCapacity') 'N/A name with real capacity ID is not reassigned'
    Assert (($writes[0][5] | ConvertFrom-Json).capacityId -eq $target) 'JSON request body'
    $global:calls.Clear()
    & $capacityScript replace $target $source -Confirm:$false | Out-Null
    $writes = @(Mutations)
    Assert ($writes.Count -eq 1 -and $writes[0][1] -eq 'workspaces/w1/assignToCapacity') 'replace ID excludes personal and unrelated capacities'
    $global:calls.Clear()
    & $capacityScript replace $target Original -Confirm:$false | Out-Null
    $writes = @(Mutations)
    Assert ($writes.Count -eq 1 -and $writes[0][1] -eq 'workspaces/w1/assignToCapacity') 'replace accepts capacity name'
    $global:calls.Clear()
    & $capacityScript replace $target Original -WhatIf | Out-Null
    Assert ((Mutations).Count -eq 0) 'replace name WhatIf never writes'
    Assert-Throws { & $capacityScript replace $target } 'SourceCapacityId'
    Assert-Throws { & $capacityScript assign bogus } 'GUID'
    Assert-Throws { & $capacityScript replace $target $target } 'must differ'
    $global:missingCapacity=$true
    Assert-Throws { & $capacityScript assign $target } 'missing id, name or capacityId'
    $global:missingCapacity=$false
    $global:missingData=$true
    Assert-Throws { & $capacityScript assign $target } 'data array'
    $global:missingData=$false
    $global:calls.Clear()
    & $adminScript set-admin -AdminGroupId $group -WhatIf | Out-Null
    Assert ((Mutations).Count -eq 0) 'admin WhatIf never writes'
    $global:calls.Clear()
    & $adminScript set-admin -AdminGroupId $group -Confirm:$false | Out-Null
    $writes=@(Mutations)
    Assert ($writes.Count -eq 3) 'existing Viewer upgraded, Admin skipped, personal skipped'
    Assert ($writes[0][2] -eq ('/' + $spaces[0].name)) 'Unicode workspace path is one argument'
    Assert ($writes[0][6] -eq 'Admin') 'Admin role passed'
    $global:calls.Clear()
    $global:failRead=$true
    Assert-Throws { & $adminScript set-admin -AdminGroupId $group -Confirm:$false } 'Forbidden'
    Assert ((Mutations).Count -eq 0) 'ACL failure prevents every write'
    $global:failRead=$false
    $global:calls.Clear()
    & $capacityScript list-noadmin -AdminGroupId $group | Out-Null
    Assert ((Mutations).Count -eq 0) 'combined admin listing is read only'
    $global:calls.Clear()
    & $capacityScript set-admin -AdminGroupId $group -WhatIf | Out-Null
    Assert ((Mutations).Count -eq 0) 'combined set-admin propagates WhatIf'
    $global:failWrite=$true
    Assert-Throws { & $capacityScript replace $target $source -Confirm:$false } 'exit 7'
    $global:failWrite=$false
    $different = @(@{objectId='a';identity='same';type='Group';acl='Admin'},@{objectId='b';identity='same';type='Group';acl='Viewer'})
    Assert-Throws { Test-FabricGroupAdmin -Permissions $different -AdminGroupName same } 'Multiple identities'
    Assert (-not (Test-FabricGroupAdmin -Permissions @(@{objectId='u';name='PowerBIAdmins';type='User';acl='Admin'}) -AdminGroupName PowerBIAdmins)) 'User display name does not satisfy group check'
    $savedSpaces = $global:spaces
    $global:spaces = @()
    Assert (@(Get-FabricWorkspaces).Count -eq 0) 'empty workspace array remains empty'
    $global:spaces = @($savedSpaces[0])
    Assert (@(Get-FabricWorkspaces).Count -eq 1) 'single workspace remains one object'
    $global:spaces = $savedSpaces
} finally { Pop-Location }
Write-Host "Passed $global:passed offline regression assertions; all fab calls were mocked."
