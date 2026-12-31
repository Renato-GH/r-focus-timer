#!/usr/bin/env bash
# 构建 Release 版并覆盖安装 iOS 主 App，Widget 扩展由主 target 构建和嵌入。
set -euo pipefail

if [[ ! ${IOS_DEVICE_UDID:-} =~ ^([[:xdigit:]]{8}-[[:xdigit:]]{16}|[[:xdigit:]]{40})$ ]]; then
    echo '请通过 IOS_DEVICE_UDID 指定真机 UDID。' >&2
    exit 1
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."
derived_data=build/ios-deploy
# App 名称取自 Config.xcconfig，有 Local.xcconfig 时以它为准
configs=(Config.xcconfig)
[[ -f Local.xcconfig ]] && configs+=(Local.xcconfig)
app_name=$(awk -F' *= *' '$1 == "APP_NAME" { name = $2 } END { print name }' "${configs[@]}")
app="$derived_data/Build/Products/Release-iphoneos/$app_name.app"

# 先清掉上次的产物：扩展改名后旧的会留在里面，和新的 ID 重复，手机会拒绝安装
rm -rf "${app:?}"

# 构建号 = commit 数，在设置页能看出装的是哪个提交
xcodebuild build -project FocusTimer.xcodeproj -scheme FocusTimer \
    -configuration Release -destination "platform=iOS,id=$IOS_DEVICE_UDID" \
    -derivedDataPath "$derived_data" -allowProvisioningUpdates -jobs 1 \
    CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" </dev/null

expires=$(security cms -D -i "$app/embedded.mobileprovision" |
    plutil -extract ExpirationDate raw -expect date -)
xcrun devicectl device install app --device "$IOS_DEVICE_UDID" "$app" </dev/null
printf 'EXPIRES=%s\n' "$expires"
