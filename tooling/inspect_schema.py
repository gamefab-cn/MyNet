import json
import sys

schema_path = r"D:\FlutterSpace\MyNet\tooling\sing-box.schema.json"
s = json.load(open(schema_path, encoding="utf-8"))
print("top:", list(s.keys()))
print("properties:", list(s.get("properties", {}).keys()))
defs = s.get("$defs", {})
print("defs:", list(defs.keys())[:120])

if len(sys.argv) > 1:
    key = sys.argv[1]
    node = defs.get(key)
    if node is None:
        node = s.get("properties", {}).get(key)
    print(json.dumps(node, indent=2, ensure_ascii=False)[:8000])
