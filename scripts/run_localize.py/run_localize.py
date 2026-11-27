import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

from apply_patch import main

DICT = os.path.join(ROOT, "dict")
extra = os.path.join(DICT, "strings_v0139.json", "strings_v0139.json")
if os.path.exists(extra):
    path = os.path.join(DICT, "strings.json")
    with open(path, encoding="utf-8") as f:
        base = json.load(f)
    with open(extra, encoding="utf-8") as f:
        base.update(json.load(f))
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(base, f, ensure_ascii=False, indent=1)
main()
