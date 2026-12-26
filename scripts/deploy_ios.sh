#!/usr/bin/env bash
# 构建并覆盖安装 iOS 主 App，Widget 扩展由主 target 构建和嵌入。
set -euo pipefail

if [[ ! ${IOS_DEVICE_UDID:-} =~ ^([[:xdigit:]]{8}-[[:xdigit:]]{16}|[[:xdigit:]]{40})$ ]]; then
    echo '请通过 IOS_DEVICE_UDID 指定真机 UDID。' >&2
    exit 1
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."
derived_data=build/ios-deploy
app="$derived_data/Build/Products/Debug-iphoneos/R-FocusTimer.app"

xcodebuild build -project FocusTimer.xcodeproj -scheme FocusTimer \
    -configuration Debug -destination "platform=iOS,id=$IOS_DEVICE_UDID" \
    -derivedDataPath "$derived_data" -allowProvisioningUpdates -jobs 1 </dev/null

expires=$(security cms -D -i "$app/embedded.mobileprovision" |
    plutil -extract ExpirationDate raw -expect date -)
xcrun devicectl device install app --device "$IOS_DEVICE_UDID" "$app" </dev/null
printf 'EXPIRES=%s\n' "$expires"
