import Foundation
import CallKit
import AVFoundation

/// 用 CallKit 弹出系统「来电」界面。
///
/// 说明：CallKit 的本意是给 VoIP 电话用；这里借它实现「来电式闹钟」。
/// 只要 App 还在运行（由后台音频保活），就能从后台上报来电。App 被系统杀掉后
/// 只能靠备用本地通知兜底。自签自用没问题，上架 App Store 会被审核拒绝。
final class CallKitManager: NSObject, CXProviderDelegate {
    static let shared = CallKitManager()

    /// 用户点了「接听」。
    var onAnswer: ((ScheduledAlarm) -> Void)?
    /// 用户在接听前挂断/拒绝，或系统结束来电。
    var onEnd: ((ScheduledAlarm) -> Void)?

    private var provider: CXProvider?
    private var currentAlarm: ScheduledAlarm?
    private var callUUID: UUID?

    /// 是否有一通尚未结束的来电（含已接听）。
    var hasActiveCall: Bool { callUUID != nil }

    private func makeProvider() -> CXProvider {
        if let provider = provider { return provider }

        let configuration = CXProviderConfiguration(localizedName: "说一句")
        configuration.supportsVideo = false
        configuration.maximumCallsPerCallGroup = 1
        configuration.maximumCallGroups = 1
        configuration.supportedHandleTypes = [.generic]
        configuration.ringtoneSound = "alarm.wav"
        configuration.includesCallsInRecents = false

        let newProvider = CXProvider(configuration: configuration)
        newProvider.setDelegate(self, queue: .main)
        provider = newProvider
        return newProvider
    }

    func reportIncomingCall(for alarm: ScheduledAlarm, completion: @escaping (Bool) -> Void) {
        // 已有一通来电时不覆盖 CallKit 状态，由 AlarmEngine 负责排队。
        guard callUUID == nil else {
            completion(false)
            return
        }

        let newUUID = UUID()
        callUUID = newUUID
        currentAlarm = alarm

        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: "说一句闹钟")
        update.localizedCallerName = "闹钟 · \(alarm.label)"
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        update.supportsVideo = false
        update.hasVideo = false

        makeProvider().reportNewIncomingCall(with: newUUID, update: update) { [weak self] error in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if error != nil {
                    if self.callUUID == newUUID {
                        self.callUUID = nil
                        self.currentAlarm = nil
                    }
                    completion(false)
                } else {
                    completion(true)
                }
            }
        }
    }

    /// 主动结束/撤下来电界面。对尚未接听的来电同样有效。
    func endActiveCall() {
        guard let provider = provider, let uuid = callUUID else { return }
        provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
        callUUID = nil
        currentAlarm = nil
    }

    // MARK: - CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        callUUID = nil
        currentAlarm = nil
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        let alarm = currentAlarm
        action.fulfill()
        if let alarm = alarm {
            onAnswer?(alarm)
        }
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        let alarm = currentAlarm
        callUUID = nil
        currentAlarm = nil
        action.fulfill()
        if let alarm = alarm {
            onEnd?(alarm)
        }
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetGroupCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXPlayDTMFCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        // 音频会话由系统接管；音频播放由 AlarmEngine 负责。
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        // 无需处理。
    }
}
