import CoreGraphics
import Foundation
import NocthlyCapture
import NocthlyCore

/// Numbers and dates of a capture as people read them.
nonisolated enum CaptureText {
    /// "0:07", "12:45", "1:02:03". Fractions are cut, so a clock never shows a second that has not passed.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds + 0.001)) : 0
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        let tail = (hours > 0 && minutes < 10 ? "0" : "") + "\(minutes):" + (rest < 10 ? "0" : "") + "\(rest)"
        return hours > 0 ? "\(hours):\(tail)" : tail
    }

    /// For a clock that follows a recording. The end only bounds how wide the text can get.
    static func elapsed(since start: Date) -> ClosedRange<Date> { start...start.addingTimeInterval(359_999) }

    /// "0:07.4", for the trim handles.
    static func preciseDuration(_ seconds: TimeInterval) -> String {
        let tenths = seconds.isFinite ? max(0, Int((seconds * 10).rounded(.down) + 0.001)) : 0
        let separator = AppLanguage.current == .portuguese ? "," : "."
        return duration(TimeInterval(tenths / 10)) + separator + "\(tenths % 10)"
    }

    /// The same duration for VoiceOver.
    static func spokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let rest = total % 60
        let secondsText = rest == 1 ? L("1 segundo", "1 second") : L("\(rest) segundos", "\(rest) seconds")
        guard minutes > 0 else { return secondsText }
        let minutesText = minutes == 1 ? L("1 minuto", "1 minute") : L("\(minutes) minutos", "\(minutes) minutes")
        return rest == 0 ? minutesText : minutesText + L(" e ", " and ") + secondsText
    }

    static func size(width: Int, height: Int) -> String { "\(width) × \(height)" }
    static func size(_ item: CaptureItem) -> String { size(width: item.pixelWidth, height: item.pixelHeight) }
    static func size(_ size: PixelSize) -> String { self.size(width: size.width, height: size.height) }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(AppLanguage.current.locale))
    }

    /// "Hoje", "Ontem", "Segunda-feira, 12 de maio".
    static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return L("Hoje", "Today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return L("Ontem", "Yesterday")
        }
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).locale(AppLanguage.current.locale)
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        let text = date.formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Hoje, 14:32"
    static func moment(_ date: Date, now: Date = Date()) -> String { "\(day(date, now: now)), \(time(date))" }

    static func kind(_ kind: CaptureItem.Kind) -> String {
        kind == .screenshot ? L("Imagem", "Image") : L("Vídeo", "Video")
    }

    /// Spoken by VoiceOver for a capture in the history.
    static func description(_ item: CaptureItem, now: Date = Date()) -> String {
        var parts = [kind(item.kind), moment(item.createdAt, now: now)]
        if let duration = item.duration { parts.append(spokenDuration(duration)) }
        return parts.joined(separator: ", ")
    }

    static func message(for error: any Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
