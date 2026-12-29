#!/bin/bash
# Prints the ID of an iPhone simulator on the newest iOS.
xcrun simctl list devices available -j | python3 -c "
import json, re, sys
found = []
for runtime, devices in json.load(sys.stdin)['devices'].items():
    version = re.search(r'iOS-(\d+)-(\d+)', runtime)
    if version:
        found += [(int(version[1]), int(version[2]), d['udid']) for d in devices if 'iPhone' in d['name']]
print(max(found, key=lambda f: f[:2])[2])"
