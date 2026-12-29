#!/bin/bash
# Installs the milestone 0 app, saves a note, installs this version over it,
# and checks that the note survived and the calendar's tables exist.
set -euo pipefail
old=731c1e9
app=com.lifemaxxing.planner
device=$(scripts/simulator.sh)

build() {
  xcodebuild build -quiet -project "$1/LifeMaxxing.xcodeproj" -scheme LifeMaxxing -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$2" CODE_SIGNING_ALLOWED=NO
}

git worktree add build/old "$old"
build build/old build/old-app &
first=$!
build . build/new-app
wait "$first"

xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device"
xcrun simctl install "$device" build/old-app/Build/Products/Debug-iphonesimulator/LifeMaxxing.app
xcrun simctl launch "$device" "$app"
sleep 10
xcrun simctl terminate "$device" "$app"
store="$(xcrun simctl get_app_container "$device" "$app" data)/Library/Application Support/default.store"
sqlite3 "$store" "INSERT INTO ZPROOFNOTE (Z_PK, Z_ENT, Z_OPT, ZSAVEDAT, ZTEXT) VALUES (1, 1, 1, 700000000, 'Upgrade check');
UPDATE Z_PRIMARYKEY SET Z_MAX = 1 WHERE Z_NAME = 'ProofNote';"

xcrun simctl install "$device" build/new-app/Build/Products/Debug-iphonesimulator/LifeMaxxing.app
xcrun simctl launch "$device" "$app"
sleep 10
xcrun simctl spawn "$device" launchctl list | grep "$app"
store="$(xcrun simctl get_app_container "$device" "$app" data)/Library/Application Support/default.store"
note=$(sqlite3 "$store" "SELECT ZTEXT FROM ZPROOFNOTE;")
[ "$note" = "Upgrade check" ] || { echo "error: the note was lost, found '$note'"; exit 1; }
sqlite3 "$store" "SELECT count(*) FROM ZPLANNERTASK;" || { echo "error: the calendar tables are missing"; exit 1; }
echo "The note survived the upgrade."
