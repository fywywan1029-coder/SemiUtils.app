"""Select an available iOS >= 27 simulator deterministically on the CI runner."""
import json
import subprocess

runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "--json"]))["runtimes"]
ios = {item["identifier"]: tuple(map(int, item["version"].split("."))) for item in runtimes
       if item.get("isAvailable") and "iOS" in item["name"] and int(item["version"].split(".")[0]) >= 27}
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))["devices"]
for runtime in sorted(ios, key=ios.get, reverse=True):
    candidates = [item for item in devices.get(runtime, []) if item.get("isAvailable") and item["name"].startswith("iPhone")]
    if candidates:
        print(sorted(candidates, key=lambda item: item["name"])[0]["udid"])
        break
else:
    raise SystemExit("No available iOS 27+ iPhone simulator. Check runner image / selected Xcode.")
