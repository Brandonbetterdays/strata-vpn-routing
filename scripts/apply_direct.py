#!/usr/bin/env python3
"""Apply the direct-routing rules at build time.

usage: apply_direct.py DATA_DIR OUT_DIR

1. Drop every domain from scripts/direct-exclude.txt (and its subdomains) from the «direct» lists in DATA_DIR.
2. Write OUT_DIR/subscription-template.json: profile/subscription-template.json plus data/strata-direct-verified,
   minus the excluded domains, in both domain lists (dns-direct and routing).
"""
import json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
data, out = sys.argv[1], sys.argv[2]


def rules(path):
    for line in open(path, encoding="utf-8"):
        token = line.split("#")[0].split()
        yield line, token[0] if token else ""


excluded = {t for _, t in rules(os.path.join(ROOT, "scripts", "direct-exclude.txt")) if t}


def drop(rule):
    parts = rule.split(":", 1)[-1].split(".")
    return any(".".join(parts[i:]) in excluded for i in range(len(parts)))


for name in ("category-ru", "whitelist", "strata-direct-custom", "strata-direct-verified"):
    path = os.path.join(data, name)
    kept = [line for line, t in rules(path) if not t or t.startswith(("include:", "regexp:", "keyword:")) or not drop(t)]
    with open(path, "w", encoding="utf-8") as f:
        f.writelines(kept)

template = json.load(open(os.path.join(ROOT, "profile", "subscription-template.json"), encoding="utf-8"))
verified = [t for _, t in rules(os.path.join(data, "strata-direct-verified")) if t]
server = next(s for s in template["dns"]["servers"] if isinstance(s, dict) and s.get("tag") == "dns-direct")
route = next(r for r in template["routing"]["rules"] if r.get("outboundTag") == "DIRECT" and "domain" in r)
for obj, key in ((server, "domains"), (route, "domain")):
    obj[key] = list(dict.fromkeys(d for d in obj[key] + verified if not drop(d)))
with open(os.path.join(out, "subscription-template.json"), "w", encoding="utf-8") as f:
    json.dump(template, f, ensure_ascii=False, indent=2)
    f.write("\n")
