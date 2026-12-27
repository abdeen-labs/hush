import Foundation

/// Spoken form of the countdown. VoiceOver reads "24:59" as a clock time;
/// this gives "24 minutes, 59 seconds remaining".
enum TimerSpeech {
    static func remaining(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        "\(duration(seconds, locale: locale)) remaining"
    }

    static func duration(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        // Whole seconds, floored, to match the on-screen `displayTime`.
        let whole = TimeInterval(Int(max(0, seconds)))
        return formatter.string(from: whole) ?? "\(Int(whole)) seconds"
    }
}
