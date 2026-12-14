# Fabric CLI integration investigation

## Task and scope

Integrate capacity assignment/replacement and workspace administrator features from
the standalone fabCLI, fabCLIBlog and fabCLIPermissions copies into FabricSamples,
on `fix/fabric-cli-integration`, then push that branch. Keep the standalone copies
unchanged. Validation uses offline regression inputs and mocked CLI commands;
no real capacity or permission changes are authorized for validation.

## Evidence and causal question

Why does a command that already contains `-l` reach the old helper's
"Second line is not a valid separator" error?

- Baseline: both tracked Reusable.ps1 files require the first nonempty line to be
  the entire header and the second to begin with at least three dashes. Each
  subsequent physical line is treated as a complete record. The parser also
  discards non-ASCII characters.
- Runtime: `fab --version` reports 1.7.0. Its local help supports
  `--output_format json` for ls, acl ls, acl set and api.
- Active installed source is the user-site Python310 `fabric_cli` package, not the
  older 1.0.1 system-site copy. In 1.7.0 `utils/fab_ui.py`, `_wrap_text`,
  `_format_unix_style_field` and `_format_unix_style_entry` explicitly emit multiple
  physical rows for headers and values. `core/fab_output.py` exposes an unwrapped
  JSON envelope with `status` and `result.data`. Workspace details include
  `capacityId`; ACL rows expose `objectId`, `identity`, `name`, `type`, `acl`.

## Discriminating checks

| Observation | Consequence |
| --- | --- |
| Same installed renderer/input, narrow width makes header span rows; old parser rejects second line | Header wrapping explains the misleading missing-`-l` message |
| Wide header passes old separator check, but data wrapping creates extra physical records | Data wrapping is a separate correctness hazard |
| Structured JSON preserves full fields at either width | Parse JSON rather than reconstructing visual tables |
| Invalid/failed/empty CLI response | Stop, never reinterpret an unreadable response as no capacity or no administrator |

The user's actual failing tenant response has not been captured. Offline renderer
reproduction establishes the wrapping failure mechanism; it does not assert that
every occurrence of the old message has this cause. A banner, JSON configured as
the default, or another unexpected response can also violate the old assumptions.

## Implementation and verification state

- Shared JSON helper replaces both physical-table parsers. CLI failures, invalid
  envelopes and missing read-result arrays abort instead of becoming empty lists.
- Capacity entry point integrates `replace` and the combined administrator modes;
  the separate administrator entry point is retained. The capacity ID determines
  assignment state, not the capacity display name. Admin checks inspect the role
  and prefer a supplied object ID. `-WhatIf` gates writes in both entry points.
- Script-relative helper and launcher paths support unrelated working directories.
- `python FabricCli/tests/Reproduce-Wrapping.py` passed with the installed 1.7.0
  renderer: wide header = 1 row, narrow header = 2 rows (second row `Id`, not a
  separator); one record = 5 wrapped text rows but exactly 1 JSON object.
- `pwsh -NoProfile -File FabricCli/tests/Regression.ps1`: 35 assertions passed.
  Every CLI call is mocked, including mutation arguments, failed reads/writes,
  full Unicode names, empty/single collections, ID/name selection and WhatIf.
- `pwsh -NoProfile -File FabricCli/tests/Check-Syntax.ps1`: 7 scripts parsed.
  `git diff --check` passed. No live tenant queries or service mutations ran.
- Version-control record: `fix/fabric-cli-integration`; Git history and remote
  refs record publication. Do not equate mocked success with live validation.
