"""Collect local dependency notices for the installed native build."""
import json
import subprocess
from pathlib import Path

metadata = subprocess.check_output([
    "cargo", "metadata", "--offline", "--locked", "--format-version=1",
    "--filter-platform", "aarch64-apple-darwin", "--manifest-path", "NativeArchive/Cargo.toml"
])
for package in json.loads(metadata)["packages"]:
    if not package["source"]:
        continue
    print(package["name"], package["version"], package["license"], package["repository"])
    for source in sorted(Path(package["manifest_path"]).parent.iterdir()):
        if source.is_file() and source.name.upper().startswith(("LICENSE", "COPYING", "NOTICE")):
            print(source.read_text(errors="replace"))
