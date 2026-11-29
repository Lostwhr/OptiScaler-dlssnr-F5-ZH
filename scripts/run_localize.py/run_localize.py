import json
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

from apply_patch import main

DICT = os.path.join(ROOT, "dict")
path = os.path.join(DICT, "strings.json")

# 1) Pull the latest dictionary from the upstream localization project,
#    so this fork always builds with the newest translations.
url = "https://raw.githubusercontent.com/Owiilnice/OptiScaler-dlssnr-F5-ZH/main/dict/strings.json"
try:
    with urllib.request.urlopen(url, timeout=60) as r:
        data = r.read().decode("utf-8")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(data)
    print("downloaded upstream dictionary")
except Exception as e:
    print("upstream dictionary download failed, using local copy:", e)

# 2) Merge all per-version supplement dictionaries.
base = {}
with open(path, encoding="utf-8") as f:
    base = json.load(f)
for name in sorted(os.listdir(DICT)):
    if name.startswith("strings_v") and name.endswith(".json"):
        with open(os.path.join(DICT, name), encoding="utf-8") as f:
            base.update(json.load(f))
        print("merged", name)
with open(path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(base, f, ensure_ascii=False, indent=1)

main()
