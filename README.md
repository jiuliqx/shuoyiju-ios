<p align="center">
  <img src="ShuoYiJu/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="140" alt="说一句 App 图标">
</p>

<h1 align="center">说一句</h1>

<p align="center">输入一句中文需求，让 DeepSeek 把它拆成具体动作：定闹钟、计时、一次性提醒。</p>

> 这是一个**自签/自用**取向的 iOS 工程，不是 App Store 上架项目。它包含完整的 SwiftUI 源码、GitHub Actions 云端构建和中文使用说明；在 Windows 上也能拿到未签名 IPA，再用「全能签」或 Sideloadly 签到自己手机上。

## 目录

- [它是什么](#它是什么)
- [四种提醒方式](#四种提醒方式)
- [使用注意事项（先看）](#使用注意事项先看)
- [在 Windows 上构建出 IPA](#在-windows-上构建出-ipa)
- [安装到 iPhone（全能签）](#安装到-iphone全能签)
- [在电脑上预览/测试](#在电脑上预览测试)
- [配置 DeepSeek](#配置-deepseek)
- [快捷指令模式的一次性设置](#快捷指令模式的一次性设置)
- [Critical Alerts 与静音](#critical-alerts-与静音)
- [项目结构](#项目结构)
- [本地开发（Mac）](#本地开发mac)
- [常见问题](#常见问题)
- [已知限制与说明](#已知限制与说明)

## 它是什么

- 输入「明早 7 点半闹钟，8 点提醒我开会」，App 调用 DeepSeek（JSON 输出模式）解析成结构化动作，再在本地排定。
- 支持一次说多件事：`set_alarm`、`set_timer`、`add_reminder` 可以混合出现。
- 提醒方式可以切换，四种模式在设置里选择：
  1. **系统闹钟（快捷指令）**：真正写进系统「时钟」。
  2. **本地通知铃声**：App 被关闭也触发。
  3. **应用内响铃（后台）**：后台播放 + 应用内循环响铃，可绕过静音开关。
  4. **来电式全屏（CallKit）**：系统来电界面（类似微信语音来电），实验性功能。
- API Key 存在本机 Keychain；没有服务器端，也没有中转。
- 首页下方按「闹钟 / 定时 / 提醒」分类列出所有任务，可以按分类筛选，并对每条任务执行：开启/关闭、编辑、重新运行、删除。
- 设置里还有「管理我的任务」入口，和首页列表使用同一套数据。

### 任务管理

- 首页下方「我的任务」会显示已经创建的闹钟、定时和提醒；顶部可按「全部 / 闹钟 / 定时 / 提醒」筛选。
- 开关：开启会重新排定任务，关闭会撤销对应通知/应用内排定。
- 重新运行：定时会从现在重新开始倒计时；闹钟会重新排到下一次；提醒过期后会排到下一次同一时刻。
- 编辑：可修改名称、时间、重复星期、计时时长、提醒备注。
- 删除：会同时撤销该任务的通知、应用内任务和备用通知。
- 旧版本已经排定的通知任务和后台任务会在启动时尽量自动导入；快捷指令闹钟因为存在系统「时钟」App 里，App 只能记录和重新运行，不能替你在时钟里开关或删除。

## 四种提醒方式

| 方式 | 谁来响 | App 被杀后 | 静音模式 | 重复闹钟 | 主要代价 / 限制 |
|---|---|---|---|---|---|
| 系统闹钟（快捷指令） | 系统时钟 App | 仍会响 | 系统闹钟不受静音开关影响 | 只设下一次 | 需先创建一次快捷指令，每次要手动点按钮确认 |
| 本地通知铃声 | 系统通知 | 仍会通知/响铃 | 只震动/横幅，除非有 Critical Alerts | 支持每周重复 | 铃声最长约 27 秒，受系统通知策略影响 |
| 应用内响铃（后台） | App 的 AVAudioPlayer | 约 8 秒后收到备用通知 | **静音也响**（媒体音量） | 支持每周重复 | 需 App 留在后台、耗电、状态栏有音频标记 |
| 来电式（CallKit） | CallKit 来电界面 + 应用内音频 | 约 15 秒后收到备用通知 | 接听后用媒体音量，能绕过静音 | 支持每周重复 | 实验性；App 需在后台；App Store 会拒 |

## 使用注意事项（先看）

1. **不要上架 App Store**：来电式闹钟借用了 CallKit，后台保活也属于灰色用法；它们只适合自签、自己测试。
2. **后台模式必须让 App 活着**：应用内响铃、来电式都依赖后台音频保活。不要从多任务界面把 App 上滑关闭；手机重启后要重新打开一次 App。低电量模式、过热、内存紧张都可能让 iOS 限制后台。
3. **静音**：本地通知在静音模式下不会响；系统闹钟、应用内响铃、来电式接听后可以用音量响。只有 Critical Alerts 能让普通通知突破静音，但普通证书拿不到这个权限。
4. **快捷指令模式需要你点一下**：AI 只算出时间，App 通过 `shortcuts://run-shortcut` 打开快捷指令；真正写入时钟还需要你在快捷指令里确认。第一次使用前要按[这里](#快捷指令模式的一次性设置)创建快捷指令。
5. **AI 会理解错**：DeepSeek 负责把自然语言换算成时间，可能出错。设置完后请在首页下方或「设置 → 管理我的任务」里核对；快捷指令设置的闹钟要去系统「时钟」里核对。
6. **费用与隐私**：需求文本会发送给你配置的 Base URL（默认 DeepSeek），调用产生 token 费用。API Key 只存在手机钥匙串；仓库里不含任何 Key。
7. **不支持一句话取消/修改**：当前版本只能创建；修改、开启/关闭、重新运行、删除请到首页下方或「设置 → 管理我的任务」，快捷指令设置的闹钟请到系统「时钟」里删。
8. **切换提醒方式只影响之后新建的闹钟/计时**：已经排定的闹钟会保留原来的提醒方式。

## 在 Windows 上构建出 IPA

前提：有一个 GitHub 账号（免费）。不需要 Mac。

1. 在 GitHub 新建一个空仓库（public 或 private 都可以，**不要**勾选初始化 README/.gitignore）。
2. 把本目录（`shuoyiju-ios/`）里的**全部内容**上传/推送到仓库根目录。注意保持 `.github/` 目录存在，GitHub 才会识别工作流。命令行方式：
   ```powershell
   cd shuoyiju-ios
   git init
   git add .
   git commit -m "init"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
   也可以直接在 GitHub 网页上 **Add file → Upload files**，把本目录里的文件和 `.github` 文件夹一起拖进去（注意保留 `.github/workflows/ios.yml` 这个路径）。
3. 打开仓库的 **Actions** 页，选择 **Build iOS IPA**，点 **Run workflow**。推送到 `main` 或 `master` 也会自动触发。
4. 等任务完成，在该次运行的 **Artifacts** 区域下载 `ShuoYiJu-build`（GitHub 会再打包一次，下载后解压）。
5. 解压后得到两个文件：
   - `ShuoYiJu-unsigned.ipa`：给「全能签」/Sideloadly 签名用。
   - `ShuoYiJu-simulator.zip`：给 Appetize 浏览器预览用（里面是 `.app`，不是 IPA）。

工作流做两件事：用 XcodeGen 生成工程 → 用 Xcode 分别构建模拟器包和未签名设备包。若 `macos-15` 运行器不可用，把 `.github/workflows/ios.yml` 里的 `runs-on` 改成 `macos-latest`（或当时可用的版本）再跑。

> 首次构建可能因为权限/运行器版本报错。Actions 页面会显示完整 `xcodebuild` 日志；把失败日志贴出来即可继续排查。未签名 IPA 不需要 Apple 开发者账号，也不需要任何 Secrets。
>
> 私有仓库的 macOS runner 会按 GitHub 的计费倍率消耗分钟数；如果只是自己用，公开仓库更省事（代码里不含任何 Key）。

## 安装到 iPhone（全能签）

1. 把 `ShuoYiJu-unsigned.ipa` 传到手机（AirDrop 不行就微信文件传输、iCloud Drive 或本地 Web 服务）。
2. 在「全能签」中导入 IPA，选择你已有的证书进行签名并安装。
   - 如果提示 Bundle ID 冲突或证书不支持 `com.shuoyiju.app`，可以在「全能签」里改 Bundle ID，或者修改 `project.yml` 里的 `PRODUCT_BUNDLE_IDENTIFIER` 后重新构建。
3. 安装后如果打不开，到 **设置 → 通用 → VPN 与设备管理** 信任对应证书。
4. 企业证书可能被吊销；免费个人证书 7 天过期。到期后重新签名即可。不同证书的稳定性不一样，这属于签名侧问题，与 App 代码无关。
5. 首次打开会弹通知权限；在「设置」里填 DeepSeek API Key，然后选提醒方式。

也可以用 [Sideloadly](https://sideloadly.io/)（Windows）或 [AltStore](https://altstore.io/) 签名安装；免费 Apple ID 同样 7 天过期。

## 在电脑上预览/测试

### 方案 A：vphone-windows（Windows 上跑完整 iOS 虚拟机）

你说的「GitHub 上最近那个 iOS 模拟器」应该是 [atomsprout/vphone-windows](https://github.com/atomsprout/vphone-windows)：在 x86-64 Windows 上用 QEMU 跑一台虚拟 iPhone，支持安装**未加密 IPA**，并且有可选的越狱（Irisin）。它非常适合在 Windows 上安装我们构建出的 `ShuoYiJu-unsigned.ipa` 做界面和功能测试。

基于该项目 2026-12 的文档（v0.5.25），要点如下：

- **系统/硬件**：Windows 10/11 x64；建议 16 GB 以上内存（作者测试机 32 GB）；需要带 `VK_EXT_external_memory_host` 的 Vulkan 显卡，作者只在 NVIDIA RTX 4080 SUPER 上充分测试，AMD 目前不稳定。
- **磁盘与时间**：制作手机镜像建议预留 **150 GiB**，需要 WSL2，下载约 13.5 GB 固件（直接从 Apple 服务器下载），首次制作可能数小时。
- **没有现成的手机镜像**：项目不附带 iOS 镜像，需要你在自己电脑上生成；不要在网上下载别人分享的镜像。
- **安装 App**：启动虚拟手机后，用菜单 **Phone → Install app…**（Ctrl+I）选择 `ShuoYiJu-unsigned.ipa`，或直接把 IPA 拖到窗口上。它只支持未加密 IPA，这正好是我们的未签名包。
- **越狱**：菜单 **Phone → Jailbreak → Install Irisin…** 可装包管理器；测试本 App **不需要越狱**，未签名 IPA 本身就能安装。
- **注意事项**：项目文档明确说「安装成功不代表图形/输入一定正常」；OpenGL ES App 已知有问题，我们的 SwiftUI App 走系统渲染，理论上更稳，但仍建议以真机为准。通知、CallKit、音频在虚拟机里的表现也没有被项目明确验证过，可能需要多试几次。
- 参考：[项目 README](https://github.com/atomsprout/vphone-windows) · [要求](https://github.com/atomsprout/vphone-windows/blob/main/docs/guide/requirements.md) · [安装 App](https://github.com/atomsprout/vphone-windows/blob/main/docs/guide/install-apps.md)

> 重要：vphone-windows 是第三方开源项目，文档和要求可能变化；本文信息基于 2026-12 的版本。用它测试可以节省一台真机，但最终请以真机 + 你的签名证书为准。

### 方案 B：Appetize.io（浏览器里看界面）

Appetize 免费额度是每月 30 分钟、单次会话 3 分钟，只支持 **iOS 模拟器构建的 `.app`**，不支持 IPA（[官方文档](https://docs.appetize.io/platform/app-management/uploading-apps/ios)）。所以：

1. 下载构建产物里的 `ShuoYiJu-simulator.zip`。
2. 在 [Appetize.io](https://appetize.io/) 上传并启动。
3. 可以验证界面、输入、DeepSeek 调用和结果展示；**模拟器里没有真正的系统通知、后台音频和 CallKit**，到点响铃必须到真机或 vphone-windows 里测。

## 配置 DeepSeek

1. 到 [DeepSeek 开放平台](https://platform.deepseek.com/api_keys) 创建 API Key。
2. App → 设置 → 填入 API Key。Base URL 默认 `https://api.deepseek.com`，模型默认 `deepseek-chat`。
3. App 使用 JSON 输出模式（`response_format: {"type":"json_object"}`），系统提示词里包含当前时间和字段规则，所以「明早」「五分钟后」「工作日」这类相对时间会先被换算成具体时间。
4. 如果使用自建代理，填代理的根地址或 `/v1` 地址，App 会自动补 `/chat/completions`。出于安全考虑，Base URL 只允许 `https://`；本机代理可以用 `http://localhost`、`http://127.0.0.1` 或 `*.local`（Info.plist 已开启 `NSAllowsLocalNetworking`）。

## 快捷指令模式的一次性设置

1. 打开「快捷指令」App，新建快捷指令，命名为 **说一句设闹钟**（与 App 设置里的「快捷指令名称」保持一致；默认就是这个名字）。
2. 添加操作 **从输入中获取日期**（Get Dates from Input），把输入设为「快捷指令输入」。
3. 添加操作 **设定闹钟**，时间使用上一步得到的日期；标签可以写「说一句」；重复保持关闭。
4. 回到 App → 设置 → 提醒方式 → 选择「系统闹钟（快捷指令）」。
5. 在首页输入「5 点叫我起床」，点「让 DeepSeek 安排」，再点结果里的「用快捷指令设置」。系统会跳到快捷指令 App 并运行，首次可能需要允许。
6. 说明：
   - App 传入的是系统本地化的日期时间文本（例如 `2026年12月22日 05:00`），所以用「从输入中获取日期」。
   - 如果识别失败，可以在快捷指令里改成手动选时间，或者换用通知/应用内模式。
   - 快捷指令模式**只设下一次**；重复闹钟请用通知模式或应用内模式。
   - 系统闹钟保存在「时钟」App 里，本 App 无法查看/删除，请到「时钟」里管理。
   - 某些 iOS 版本在从其他 App 运行快捷指令时可能要求确认，这是系统安全机制，无法绕过。

## Critical Alerts 与静音

- 普通通知不能突破静音开关；能突破的是 Apple 的 **Critical Alerts** entitlement：`com.apple.developer.usernotifications.critical-alerts`（[Apple 文档](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts)）。
- 这个权限需要 Apple 审核批准（通常是医疗、安全、家庭照护类应用），并且要写进 App ID 的描述文件里。**「全能签」+ 普通证书并不会自动获得它**；描述文件里没有时，系统会忽略 App 的 criticalAlert 请求，设置页会显示「未启用」。
- 本项目 `ShuoYiJu/ShuoYiJu-CriticalAlerts.entitlements` 是模板。如果你拿到了批准：用包含该 entitlement 的描述文件签名，并把 `project.yml` 里 `CODE_SIGN_ENTITLEMENTS` 改为 `ShuoYiJu/ShuoYiJu-CriticalAlerts.entitlements`。不要往普通证书/App ID 上硬塞它，否则安装或启动会失败。
- 不依赖 Critical Alerts 的替代方案是「应用内响铃」或「来电式」：它们用媒体音频绕过静音，代价是 App 必须留在后台。
- **AlarmKit 说明（iOS 26+）**：Apple 从 iOS 26 开始提供官方 `AlarmKit`，可以安排真正的系统闹钟，穿透静音/专注模式，而且不需要 Critical Alerts。但它同样要求 Apple 单独审批的 `com.apple.developer.alarmkit` entitlement（可以通过 Apple 的 AlarmKit 申请入口提交用例）；普通证书和多数签名证书同样没有。本工程因此没有依赖 AlarmKit，而是用通知/后台音频/CallKit 实现了不依赖这两个审批权限的版本。如果你能拿到 AlarmKit 审批，可以作为第 5 种模式接入（需要 Xcode 26 / iOS 26 SDK）。参考 [AlarmKit 文档](https://developer.apple.com/documentation/alarmkit) 与 [Swift Crafted 的接入说明](https://swiftcrafted.dev/article/alarmkit-ios-26-schedule-alarms-countdown-timers-swiftui)。

## 项目结构

```
shuoyiju-ios/
├── .github/workflows/ios.yml      # GitHub Actions：构建 IPA + 模拟器包
├── project.yml                    # XcodeGen 工程描述
├── README.md
├── tools/generate_assets.py       # 生成图标/铃声的脚本
└── ShuoYiJu/
    ├── ShuoYiJuApp.swift          # App 入口、启动引擎
    ├── HomeView.swift             # 首页、结果展示、响铃全屏入口
    ├── HomeViewModel.swift        # 网络请求与执行流程
    ├── SettingsView.swift         # DeepSeek / 提醒方式 / 管理 / 说明
    ├── PendingView.swift          # 已设定的闹钟与提醒
    ├── GuideView.swift            # 四种方式使用事项
    ├── RingingView.swift          # 全屏响铃界面
    ├── AlarmEngine.swift          # 通知、后台保活、重复调度、响铃
    ├── CallKitManager.swift       # 来电式界面
    ├── DeepSeekClient.swift       # DeepSeek 调用 + JSON 解析
    ├── AppModels.swift            # 模式、AI 动作、结果模型
    ├── SettingsStore.swift        # 设置与 Keychain
    ├── Keychain.swift
    ├── Info.plist
    ├── ShuoYiJu.entitlements
    ├── ShuoYiJu-CriticalAlerts.entitlements
    ├── Assets.xcassets/           # App 图标、强调色
    └── Sounds/                    # alarm.wav（通知铃声）、keepalive.wav
```

## 本地开发（Mac）

```bash
brew install xcodegen
cd shuoyiju-ios
xcodegen generate
open ShuoYiJu.xcodeproj
```

在 Xcode 里选择自己的 Team 和真机/模拟器即可运行。项目最低 iOS 16，使用 SwiftUI；没有第三方依赖。

## 常见问题

**Actions 构建失败**：先看日志里第一个 `error:`。常见原因是 XcodeGen 语法或某平台 API 改名；本项目在 Xcode 16 / Swift 5 模式下编写，若你改用 Xcode 26，仍应向后兼容。若 `macos-15` 运行器不可用，改 `runs-on` 为 `macos-latest`。

**401 / 402**：API Key 无效或余额不足；在 DeepSeek 平台检查 Key 和余额。**429**：请求过于频繁，稍后重试。

**通知不响**：检查系统「设置 → 通知 → 说一句」；确认选的是通知模式而不是快捷指令模式；静音模式下普通通知不会响。可在 App 设置里点「请求通知权限」。

**后台响铃/来电式不触发**：确认 App 在后台保活列表里且没有被上滑关闭；手机重启后要重新打开 App；低电量模式会限制后台。App 被杀时只有备用通知（应用内约 8 秒后、来电式约 15 秒后）。

**CallKit 不弹**：确认 App 在后台运行，且系统没有把 App 杀掉。部分 iOS 版本/签名方式可能限制自签 App 上报来电；这属于实验性功能。App 被杀时只能等备用通知。

**快捷指令找不到**：确认名字与 App 设置里一致，并已创建「说一句设闹钟」；第一次运行时允许跳转。AI 不会自动帮你点确认。

**卸载/重装后闹钟还在吗**：系统通知会随 App 卸载被清除；快捷指令设进时钟的闹钟不会。

## 已知限制与说明

- 仅支持闹钟、计时、一次性提醒；不查天气、不控制其他 App。
- 不支持一句话取消/修改，也没有跨设备同步。
- 应用内响铃/来电式依赖后台音频保活，耗电和后台策略因系统而异；这不是 Apple 官方支持的闹钟方案。
- 快捷指令模式需要用户交互，无法真正「全自动写入系统闹钟」。
- Critical Alerts 无法通过普通证书/全能签获得。
- 来电式（CallKit）属于 VoIP 用途的框架，用来做闹钟不符合审核指南；本项目只面向自签/测试。
- 使用本项目产生的任何后果（闹钟没响、数据丢失、证书问题等）由使用者自行承担；重要闹钟请再用系统时钟 App 设一个。

## License

MIT
