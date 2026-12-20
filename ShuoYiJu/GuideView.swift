import SwiftUI

struct GuideSection: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index])
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct GuideView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("四种方式使用事项")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .padding(.top, 8)

                    GuideSection(title: "先看结论", lines: [
                        "• 只是想用一句话设闹钟、并且要最可靠：选「系统闹钟（快捷指令）」，它会真正写进系统时钟 App。",
                        "• 不想建快捷指令、能接受静音模式下不响：选「本地通知铃声」。App 被关掉也会触发。",
                        "• 想要响铃穿透静音、锁屏也持续响：选「应用内响铃」或「来电式」，但必须让 App 留在后台，会比较耗电。",
                        "• 只有 Critical Alerts 能让普通通知突破静音；它需要 Apple 单独批准，普通证书和全能签都带不了。"
                    ])

                    GuideSection(title: "四种提醒方式", lines: [
                        "• 系统闹钟（快捷指令）：App 只负责解析时间，真正设定在系统「时钟」里。每次都要点结果里的按钮，并在快捷指令中确认；重复闹钟只会设定下一次。系统闹钟不受静音开关影响，但受铃声音量影响。要取消，请到系统时钟 App 里删。",
                        "• 本地通知铃声：到点弹通知并播放自定义的 alarm.wav（约 27 秒）。App 被关闭也会触发；支持每周重复，也支持通知上的「5 分钟后再提醒」。静音/专注模式下可能只震动或显示横幅。可在首页下方或「设置 → 管理我的任务」中编辑、关闭或删除。",
                        "• 应用内响铃（后台）：需要在设置里打开「后台保活」。App 会循环播放一段几乎无声的音频保持存活，到点用 AVAudioPlayer 循环响铃，静音开关也挡不住。状态栏会出现音频播放标记，耗电明显；App 被上滑关闭后，约 8 秒会收到一条备用通知（静音下可能不响）。",
                        "• 来电式（CallKit）：到点从后台弹出系统「来电」全屏界面，铃声用 alarm.wav。点「接听」后会进入应用内响铃并显示关闭界面；点「拒绝/挂断」则关闭。若 15 秒内没有人处理，会补一条备用通知。App 被杀掉时无法弹来电界面，只能靠备用通知。CallKit 原本是给网络电话用的，上架 App Store 会被拒，只适合自签/测试。"
                    ])

                    GuideSection(title: "任务管理", lines: [
                        "• 首页下方会按「闹钟 / 定时 / 提醒」分类列出所有任务；顶部分类筛选可以切换「全部 / 闹钟 / 定时 / 提醒」。",
                        "• 每行右侧的开关用来开启或关闭任务；点「⋯」可以编辑时间/名称/重复/时长、重新运行、删除。",
                        "• 「重新运行」：定时会从现在重新开始倒计时；闹钟会重新排到下一次；提醒如果已经过期，会排到下一次同一时刻。",
                        "• 关闭任务会撤销对应的通知或应用内排定；应用内/来电式任务关闭后不会再在后台保活中触发。",
                        "• 快捷指令闹钟在系统时钟里，App 无法开启/关闭它；列表里只能「运行快捷指令」重新设一次，或删除记录后到时钟 App 里手动删除。"
                    ])

                    GuideSection(title: "快捷指令的一次性设置", lines: [
                        "1. 打开系统「快捷指令」App，新建一个快捷指令，命名为「说一句设闹钟」（要和 App 设置里的名称一致）。",
                        "2. 添加操作「从输入中获取日期」（Get Dates from Input），把输入设为「快捷指令输入」。",
                        "3. 添加操作「设定闹钟」，时间使用上一步得到的日期，标签可以写「说一句」，重复保持关闭。",
                        "4. 回到 App 的「设置 → 提醒方式」，选择「系统闹钟（快捷指令）」。",
                        "5. 在首页输入「5 点叫我起床」，点「让 DeepSeek 安排」，再点结果里的「用快捷指令设置」。系统会跳到快捷指令 App，首次运行可能需要你允许。",
                        "• App 传入的是系统本地化的日期时间文本（例如「2026年12月22日 05:00」）。如果「从输入中获取日期」识别失败，可以改成自己手动选择时间的快捷指令，或换用通知/应用内模式。",
                        "• App 无法在后台自动完成系统闹钟设置，AI 只能算时间，不能替你点确认。"
                    ])

                    Button {
                        openShortcutsApp()
                    } label: {
                        Label("打开快捷指令 App", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)

                    GuideSection(title: "Critical Alerts 与静音", lines: [
                        "• Critical Alerts 是 Apple 给医疗、安全、家庭照护等场景的特殊权限，需要在 App ID 上申请并通过审核，然后把 com.apple.developer.usernotifications.critical-alerts 写进描述文件。",
                        "• 只有证书或「全能签」并不会自动获得这个权限。描述文件里没有该 entitlement 时，系统会忽略 App 的 criticalAlert 请求，设置页会显示「未启用」。",
                        "• 仓库附带了 ShuoYiJu-CriticalAlerts.entitlements 模板。拿到批准后，可以把 project.yml 里的 CODE_SIGN_ENTITLEMENTS 指向它，并用包含该权限的描述文件重新签名。",
                        "• 不要在普通 App ID 或普通证书上硬塞这个 entitlement，否则安装或启动会失败。",
                        "• 不想等审核的话，用「应用内响铃」或「来电式」也能绕过静音开关，代价是 App 必须活着。",
                        "• iOS 26 起 Apple 提供了官方的 AlarmKit（系统闹钟，能穿透静音/专注），但它也需要 Apple 单独审批的 entitlement，普通证书和全能签同样没有，所以本 App 没有依赖它。"
                    ])

                    GuideSection(title: "后台保活与可靠性", lines: [
                        "• 后台保活靠持续播放音频实现，会明显耗电；不需要时可以把提醒方式换成通知或快捷指令。",
                        "• 不要让 App 从多任务界面被上滑关闭；手机重启后要重新打开一次 App，应用内/来电式闹钟才会重新排定。",
                        "• 低电量模式、过热、系统内存紧张都可能让 iOS 限制后台；备用本地通知是最后一道保险。",
                        "• 响铃时请确认铃声音量不是最低。通知的响度由系统铃声音量决定，应用内响铃使用媒体音量。",
                        "• 重复闹钟在通知/应用内模式下会每周循环；快捷指令模式只设下一次。",
                        "• 在设置里切换提醒方式，只影响之后新建的闹钟/计时；已经排定的不会改变。"
                    ])

                    GuideSection(title: "隐私、费用与已知限制", lines: [
                        "• DeepSeek API Key 只保存在本机钥匙串；你的需求文本会直接发送给设置的 Base URL（默认 DeepSeek），不经过其他服务器。",
                        "• 调用 DeepSeek 会产生 token 费用；可以在平台查看用量或换成自己的兼容代理。",
                        "• 当前版本不支持用一句话取消或修改已有闹钟，请到首页下方或「设置 → 管理我的任务」里修改/删除；快捷指令设置的闹钟请到系统时钟里删。",
                        "• 当前只支持闹钟、计时和一次性提醒，不会查天气或控制其他 App。",
                        "• 来电式属于实验性功能，不同 iOS 版本、不同签名方式下表现可能不同；请以真机测试为准。"
                    ])
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("使用说明")
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }

    private func openShortcutsApp() {
        if let url = URL(string: "shortcuts://") {
            openURL(url)
        }
    }
}
