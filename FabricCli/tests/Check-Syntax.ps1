$ErrorActionPreference = 'Stop'
$repo = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$paths = @('FabricCli','CapacityAssignment','fabCLIPermissions')
$count = 0
foreach ($path in $paths) {
    foreach ($file in Get-ChildItem (Join-Path $repo $path) -Filter '*.ps1' -Recurse) {
        $tokens = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
        if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
        $count++
    }
}
Write-Host "Parsed $count PowerShell files without errors."
