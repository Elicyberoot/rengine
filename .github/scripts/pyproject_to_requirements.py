"""Turn the pinned dependencies of a Poetry pyproject.toml into a requirements file for pip-audit."""
import re
import sys
import tomllib

with open(sys.argv[1], "rb") as f:
    deps = tomllib.load(f)["tool"]["poetry"]["dependencies"]

for name, spec in deps.items():
    if name == "python":
        continue
    version = spec.get("version") if isinstance(spec, dict) else spec
    if isinstance(version, str) and re.fullmatch(r"[0-9][0-9A-Za-z.\-]*", version):
        extras = spec.get("extras") if isinstance(spec, dict) else None
        suffix = f"[{','.join(extras)}]" if extras else ""
        print(f"{name}{suffix}=={version}")
    else:
        print(f"# skipped (not an exact pin): {name} {spec}", file=sys.stderr)
