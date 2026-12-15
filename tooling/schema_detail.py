import json

d = json.load(open(r"D:\FlutterSpace\MyNet\tooling\sing-box.schema.json", encoding="utf-8"))["$defs"]

def props(v):
    if "properties" in v:
        return v["properties"]
    for part in v.get("allOf", []):
        if "properties" in part:
            return part["properties"]
    return {}

def pick(name, key):
    return [x for x in d[name]["oneOf"] if props(x).get("type", {}).get("const") == "tun"][0]

tun = pick("Inbound", "type")
print("tun stack enum:", tun["properties"]["stack"].get("enum"))
print("tun dns_mode enum:", tun["properties"]["dns_mode"].get("enum"))
vmess = [x for x in d["Outbound"]["oneOf"] if props(x).get("type", {}).get("const") == "vmess"][0]
print("vmess security enum:", props(vmess).get("security", {}).get("enum"))
hy2 = [x for x in d["Outbound"]["oneOf"] if props(x).get("type", {}).get("const") == "hysteria2"][0]
print("hy2 obfs:", json.dumps(props(hy2).get("obfs")))
print("DomainResolver:", json.dumps(d["DomainResolver"]))
for v in d["RuleAction"]["oneOf"]:
    p = props(v)
    action = p.get("action", {}).get("const")
    if action:
        print("rule action:", action, "props:", [k for k in p if k != "action"])
for v in d["Rule"]["oneOf"]:
    for part in v.get("allOf", []):
        t = part.get("properties", {}).get("type", {})
        if t:
            print("rule type:", t, "required:", part.get("required"), "first props:", list(part.get("properties", {}).keys())[:12])
