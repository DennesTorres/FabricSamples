# Fabric CLI administration samples

This is the integrated home for the features formerly split between fabCLI,
fabCLIBlog and fabCLIPermissions. Capacity operations live in
`../CapacityAssignment`; workspace administrator operations live in
`../fabCLIPermissions`. Both load this folder's shared `Reusable.ps1`.
Keep these three folders together when copying the samples.

## Requirements and authentication

- PowerShell 7 (`pwsh`) and Microsoft Fabric CLI 1.7 or later on PATH.
- Sign in separately with `fab auth login` before running these samples.
- The signed-in identity must be able to read the workspaces/capacities/ACLs and
  perform any requested assignment or role update. Scope is the workspaces the
  CLI returns for that identity; these scripts do not assert tenant-wide coverage.

The scripts explicitly request `--output_format json`; they do not depend on the
configured display format or terminal width, and do not initiate authentication.
They list workspaces from `/` regardless of the CLI's current directory. Paths
to scripts and helpers are resolved relative to their own locations.

## Capacity commands

From the repository root (or use an absolute path to the launcher):

```powershell
.\CapacityAssignment\capacities.bat list
.\CapacityAssignment\capacities.bat list-nocap
.\CapacityAssignment\capacities.bat assign -CapacityId '<TARGET-CAPACITY-GUID>' -WhatIf
.\CapacityAssignment\capacities.bat replace -CapacityId '<TARGET-CAPACITY-GUID>' -SourceCapacityId '<SOURCE-CAPACITY-GUID-OR-NAME>' -WhatIf
```

- `list` shows all returned workspaces and capacity IDs/details.
- `list-nocap` lists workspaces whose **capacity ID** is null, empty, `None` or
  `N/A`. A missing/unavailable capacity name alone does not mean unassigned.
- `assign` assigns the destination to those unassigned workspaces.
- `replace` reassigns workspaces on the specified existing capacity. A source
  name matching several IDs is rejected; use its ID. Workspaces already on the
  destination and personal workspaces are excluded from bulk writes.

Remove `-WhatIf` to submit the writes. `-WhatIf` performs the required reads and
reports proposed operations without submitting writes. Assignment success means
the CLI accepted the request; capacity moves may complete asynchronously.

## Administrator commands

```powershell
.\fabCLIPermissions\Manage-FabricAdmins.bat list
.\fabCLIPermissions\Manage-FabricAdmins.bat list-noadmin -AdminGroupName 'PowerBIAdmins'
.\fabCLIPermissions\Manage-FabricAdmins.bat list-noadmin -AdminGroupId '<GROUP-OBJECT-GUID>'
.\fabCLIPermissions\Manage-FabricAdmins.bat set-admin -AdminGroupId '<GROUP-OBJECT-GUID>' -WhatIf
```

`AdminGroupName` defaults to `PowerBIAdmins`. An explicit `AdminGroupId` takes
precedence over the name and is required for `set-admin`. Checks require the
actual `Admin` role; existing Viewer/Member/Contributor assignments are upgraded
by `set-admin`. Ambiguous names require an ID. Personal workspaces are excluded.
All ACL reads must succeed before the first write; an unreadable ACL is never
treated as an empty ACL. A failed write stops the run, but preceding accepted
writes are not rolled back.

The combined capacity entry point also accepts `list-noadmin` and `set-admin`
with **named** `-AdminGroupName`/`-AdminGroupId` parameters. Its positional slots
are `Mode`, `CapacityId`, `SourceCapacityId`; the separate administrator entry
point keeps `Mode`, `AdminGroupName`, `AdminGroupId`.

## Regression checks

```powershell
pwsh -NoProfile -File .\FabricCli\tests\Regression.ps1
# Optional: reproduce wrapping with an installed Python Fabric CLI renderer.
python .\FabricCli\tests\Reproduce-Wrapping.py
```

The PowerShell checks shadow `fab` with a local mock. All assignment and ACL write
calls in the checks are intercepted; no real CLI or service operations occur.
The Python check imports only the local CLI rendering/output functions.
See [INVESTIGATION.md](INVESTIGATION.md) for the evidence and its limits.

Official references: [Microsoft Fabric CLI](https://github.com/microsoft/fabric-cli),
[output envelope](https://github.com/microsoft/fabric-cli/blob/main/src/fabric_cli/core/fab_output.py),
[text renderer](https://github.com/microsoft/fabric-cli/blob/main/src/fabric_cli/utils/fab_ui.py).
