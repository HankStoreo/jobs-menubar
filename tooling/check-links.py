"""Every relative link in the repo's Markdown files points at a file that exists."""
import re
import subprocess
import sys
from pathlib import Path

LINK = re.compile(r"\]\(([^)\s]+)\)")
files = subprocess.run(["git", "ls-files", "*.md"], capture_output=True, text=True, check=True).stdout.split()
bad = []
for name in files:
    text = Path(name).read_text(encoding="utf-8")
    for target in LINK.findall(text):
        if re.match(r"[a-z]+:", target) or target.startswith("#"):
            continue
        path = (Path(name).parent / target.split("#")[0]).resolve()
        if not path.exists():
            bad.append(f"{name}: {target}")
if bad:
    print("dead links:\n  " + "\n  ".join(bad), file=sys.stderr)
    sys.exit(1)
print(f"links: ok ({len(files)} files)")
