import SwiftUI

struct RingingView: View {
    let alarm: ScheduledAlarm
    @EnvironmentObject private var engine: AlarmEngine

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.42, green: 0.06, blue: 0.10),
                    Color(red: 0.12, green: 0.02, blue: 0.05)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                Spacer()

                Image(systemName: alarm.mode == .callkit ? "phone.fill" : "alarm.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.white)

                Text("闹钟")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))

                Text(timeText)
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)

                Text(alarm.label)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(alarm.mode == .callkit ? "接听后进入响铃 · 点下方按钮关闭" : "点下方按钮关闭或稍后再响")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))

                Spacer()

                Button {
                    engine.stopRinging(snooze: false)
                } label: {
                    Text("关闭闹钟")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)

                Button {
                    engine.stopRinging(snooze: true)
                } label: {
                    Text("5 分钟后再响")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 30)
        }
        .interactiveDismissDisabled(true)
        .preferredColorScheme(.dark)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: alarm.date)
    }
}
