# R-FocusTimer

[English](README.md) | **简体中文**

R-FocusTimer 是一个 iPhone 和 Mac 上的专注计时器：默认专注 25 分钟、休息 5 分钟，时长也可以自己定。适合希望直接在锁屏、控制中心、菜单栏和 Siri 里操作计时，并把数据留在本机的人。

![iPhone 上的计时和统计，Mac 上的年度统计](docs/images/screenshot.zh-CN.png)

## 功能

**计时**

- 按结束时刻计时，到点时 App 已关闭或在后台，也会补上这次记录
- 5 个内置预设（默认 25+5），可以添加自定义预设，精确到秒，支持编辑、删除和排序
- 可选自动循环，自动开始下一阶段；没人操作时最多连续 4 次专注
- 10 种阶段结束提示音，通知和 App 内播放用同一个音频文件

**iPhone**

- 到点提醒可以用普通通知，也可以用 AlarmKit 闹钟，闹钟上有按钮直接开始下一阶段
- 锁屏和灵动岛显示实时活动，并为 Apple Watch 智能叠放提供小尺寸布局
- 主屏幕小组件（小号、中号）、锁屏小组件、控制中心开始 / 暂停控件
- 振动反馈

**Mac**

- 菜单栏显示剩余时间，并提供控制面板
- 键盘：空格开始 / 暂停，⌘R 重置，⌘→ 跳过，⌘, 打开设置

**两端都有**

- Siri 与快捷指令：开始、暂停、继续、跳过、重置
- 专注模式过滤器：进入某个系统专注模式时切换到指定预设
- 统计：今日、近 7 天、月度热力图、年度图表，包括完成次数、专注时长、被打断次数和连续完成次数
- 浅色、深色或跟随系统

## 系统要求

- iOS 27.0 或更高版本，或 macOS 27.0 或更高版本（只支持 iPhone 和 Mac，没有 iPad 和 Apple Watch App）
- 构建需要 Xcode 27 或更高版本
- 界面和 Siri 短语支持英文和简体中文，跟随系统语言（其他语言显示英文）

## 从源码构建

不提供打包好的下载。

```bash
git clone https://github.com/Renato-GH/r-focus-timer.git
cd r-focus-timer
```

不签名，先确认能编译：

```bash
# macOS
xcodebuild -project FocusTimer.xcodeproj -scheme FocusTimer \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO build

# iOS 模拟器
xcodebuild -project FocusTimer.xcodeproj -scheme FocusTimer \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

要装到自己的设备上，用 Xcode 打开 `FocusTimer.xcodeproj`，然后：

1. 在 **Signing & Capabilities** 里，为 App、小组件扩展和测试 target 选择自己的 Team。
2. 把 bundle ID 换成自己的。小组件扩展的 ID 必须以 App 的 ID 开头。
3. iPhone 版还要把 App Group 换成自己的，共三处：`FocusTimer/FocusTimer.entitlements`、`FocusTimerWidgets/FocusTimerWidgetsExtension.entitlements`，以及 `Shared/SessionSnapshotStore.swift` 里的 `appGroupID`。Mac 版不使用 App Group。
4. 选择 `FocusTimer` scheme 运行。单元测试在 Mac 上运行。

使用免费 Apple 账号时，iPhone 版 7 天后无法打开，需要重新安装。可以用 `scripts/deploy_ios.sh` 在命令行构建并重装：

```bash
IOS_DEVICE_UDID='<你的设备 UDID>' ./scripts/deploy_ios.sh
```

模拟器会自动拒绝 AlarmKit 授权，闹钟只能在 iPhone 真机上测试。

## API key 和费用

不需要。R-FocusTimer 不使用任何在线服务。

## 数据去向

- App 没有联网代码，没有账号、统计上报和广告。
- 专注记录和预设用 SwiftData 存在本机。设置和当前计时状态存在 UserDefaults（iPhone 上计时状态放在 App Group 里，供小组件读取）。
- 可以在设置里清除全部专注记录。

## 已知限制

- 没有 iCloud 同步，iPhone 和 Mac 的数据各自独立。
- 使用 AlarmKit 闹钟时不能自动循环，要在闹钟上点按钮进入下一阶段。
- 在 App 里关闭通知后，自动循环时锁屏卡片不会切到下一阶段，打开 App 后才更新。
- 自动切换阶段后，锁屏上偶尔会先显示已结束的旧卡片。

## 维护说明

这是个人项目，按现状提供，不保证回复 issue 或持续更新。

## 许可证

[MIT](LICENSE)。R-FocusTimer 没有第三方代码依赖，随附素材的说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
