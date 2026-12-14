"""Offline reproduction using the installed CLI renderer; no Fabric API access."""
import json
from fabric_cli.utils import fab_ui
from fabric_cli.core.fab_output import FabricCLIOutput

fields = ["name", "capacityId"]
record = {"name": "Finance 日本.Workspace", "capacityId": "11111111-1111-1111-1111-111111111111"}
wide = fab_ui._format_unix_style_field(fields, [24, 38])
narrow = fab_ui._format_unix_style_field(fields, [8, 8])
assert len(wide) == 1, wide
assert len(narrow) > 1, narrow
# Old parser checks the second physical row, before the actual separator.
assert not narrow[1].startswith("---"), narrow
wrapped_data = fab_ui._format_unix_style_entry(record, fields, [8, 8])
assert len(wrapped_data) > 1, wrapped_data
envelope = json.loads(FabricCLIOutput(command="ls", data=[record]).to_json())
assert envelope["result"]["data"] == [record]
print("Renderer:", fab_ui.__file__)
print("Wide header rows:", len(wide), "; narrow header rows:", len(narrow))
print("Narrow second row:", repr(narrow[1]))
print("Data physical rows:", len(wrapped_data), "; JSON objects:", len(envelope["result"]["data"]))
print("Confirmed: header wrapping triggers the old separator rejection; JSON preserves the record.")
