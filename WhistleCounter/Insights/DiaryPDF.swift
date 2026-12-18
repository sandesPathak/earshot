import UIKit

/// A plain, printable sound diary: a title, the period covered, then one line per time the sound
/// was heard, grouped by day. Laid out for A4, which prints fine on US Letter too.
enum DiaryPDF {
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 48

    static func render(entries: [DiaryEntry], soundName: String, from: Date, to: Date,
                       createdAt: Date = Date()) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format(soundName))
        return renderer.pdfData { context in
            var y = startPage(context)
            y = draw("Sound diary: \(soundName)", font: .boldSystemFont(ofSize: 22), at: y)
            let period = "\(from.formatted(date: .long, time: .omitted)) to \(to.formatted(date: .long, time: .omitted))"
            y = draw(period, font: .systemFont(ofSize: 13), at: y + 4)
            y = draw(totalLine(entries), font: .systemFont(ofSize: 13), at: y + 2)
            y = draw("Recorded by Earshot, which recognises sounds on the phone as they happen. "
                     + "No audio was recorded. Made \(createdAt.formatted(date: .long, time: .shortened)).",
                     font: .systemFont(ofSize: 10), color: .darkGray, at: y + 8)
            y += 14

            var day: Date?
            for entry in entries {
                let entryDay = Calendar.current.startOfDay(for: entry.start)
                if y > page.height - margin - 40 { y = startPage(context) }
                if entryDay != day {
                    day = entryDay
                    y = draw(entry.start.formatted(date: .complete, time: .omitted), font: .boldSystemFont(ofSize: 13),
                             at: y + 10)
                    y += 2
                }
                y = draw(line(entry), font: .monospacedDigitSystemFont(ofSize: 12, weight: .regular), at: y + 2)
            }
            if entries.isEmpty {
                _ = draw("Not heard in this period.", font: .italicSystemFont(ofSize: 13), at: y + 10)
            }
        }
    }

    /// "10:05:03 PM – 10:05:15 PM   12 s"
    static func line(_ entry: DiaryEntry) -> String {
        guard let duration = entry.duration else { return "\(timeRange(entry))   (end time not kept)" }
        return "\(timeRange(entry))   \(durationText(duration))"
    }

    /// "10:05:03 PM – 10:05:15 PM", or just the start when the end wasn't kept.
    static func timeRange(_ entry: DiaryEntry) -> String {
        let start = entry.start.formatted(date: .omitted, time: .standard)
        guard let end = entry.end else { return start }
        return "\(start) – \(end.formatted(date: .omitted, time: .standard))"
    }

    /// "Heard 23 times, 14 min in total."
    static func totalLine(_ entries: [DiaryEntry]) -> String {
        let total = entries.compactMap(\.duration).reduce(0, +)
        let times = entries.count == 1 ? "once" : "\(entries.count) times"
        return "Heard \(times), \(durationText(total)) in total."
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(Int(seconds.rounded())) s" : SessionSummary.duration(seconds)
    }

    private static func format(_ soundName: String) -> UIGraphicsPDFRendererFormat {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Sound diary: \(soundName)",
                               kCGPDFContextCreator as String: "Earshot"]
        return format
    }

    private static func startPage(_ context: UIGraphicsPDFRendererContext) -> CGFloat {
        context.beginPage()
        return margin
    }

    /// Draws wrapped text and returns the y below it.
    private static func draw(_ text: String, font: UIFont, color: UIColor = .black, at y: CGFloat) -> CGFloat {
        let width = page.width - margin * 2
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let string = NSAttributedString(string: text, attributes: attributes)
        let height = ceil(string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                              options: .usesLineFragmentOrigin, context: nil).height)
        string.draw(with: CGRect(x: margin, y: y, width: width, height: height), options: .usesLineFragmentOrigin,
                    context: nil)
        return y + height
    }
}
