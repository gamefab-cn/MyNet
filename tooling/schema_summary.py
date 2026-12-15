import json
import sys

schema = json.load(open(r"D:\FlutterSpace\MyNet\tooling\sing-box.schema.json", encoding="utf-8"))
defs = schema["$defs"]

def summarize(node, name):
    if "oneOf" in node:
        print(f"== {name}: oneOf ==")
        for variant in node["oneOf"]:
            props = variant.get("properties", {})
            t = props.get("type", {}).get("const", "<no type>")
            print(f"-- {t} required={variant.get('required')}")
            for k, v in props.items():
                if k == "type":
                    continue
                ref = v.get("$ref")
                typ = v.get("type") or (ref.split("/")[-1] if ref else v.get("anyOf") and "anyOf" or v.get("const"))
                print(f"   {k}: {typ}")
    else:
        print(f"== {name} required={node.get('required')} ==")
        for k, v in node.get("properties", {}).items():
            ref = v.get("$ref")
            typ = v.get("type") or (ref.split("/")[-1] if ref else v.get("anyOf") and "anyOf" or v.get("oneOf") and "oneOf" or v.get("const"))
            extra = ""
            if typ == "array":
                items = v.get("items", {})
                iref = items.get("$ref")
                extra = f" of {iref.split('/')[-1]}" if iref else f" of {items.get('type')}"
            print(f"   {k}: {typ}{extra}")

for arg in sys.argv[1:]:
    if arg in defs:
        summarize(defs[arg], arg)
    elif arg in schema["properties"]:
        summarize(schema["properties"][arg], arg)
    else:
        print("not found:", arg)
