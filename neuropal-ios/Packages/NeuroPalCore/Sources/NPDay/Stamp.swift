import Foundation

/// A moment as the day contract writes it (docs/DAY-SYNC.md §4): ISO-8601 in
/// UTC with milliseconds, `2026-11-19T17:20:00.000Z`. Kept as whole
/// milliseconds, so comparing two, "one later" and writing one out are exact.
public struct Stamp: Hashable, Comparable, Sendable {
    /// Milliseconds since 1970.
    public let ms: Int64

    public init(ms: Int64) { self.ms = ms }

    public init(_ date: Date) { ms = Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    public var date: Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    public static func < (a: Stamp, b: Stamp) -> Bool { a.ms < b.ms }

    /// What a starter nobody touched carries on every client, so the
    /// starters of all devices merge into one copy (§8).
    public static let epoch = Stamp(ms: 0)

    /// `now`, but always after every stamp in `previous`: an edit, a tick or a
    /// deletion made here has to win over the version this device is looking
    /// at, even when another device's clock ran ahead.
    public static func later(_ now: Date, than previous: Stamp?...) -> Stamp {
        previous.reduce(Stamp(now)) { t, p in p.map { Stamp(ms: max(t.ms, $0.ms + 1)) } ?? t }
    }

    // MARK: Text

    public var iso: String {
        let day = Self.floorDiv(ms, 86_400_000)
        let rest = Int(ms - day * 86_400_000)
        let (y, m, d) = Self.civil(day)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", y, m, d, rest / 3_600_000, rest / 60_000 % 60,
                      rest / 1000 % 60, rest % 1000)
    }

    /// `2026-11-19T17:20:00.000Z`, or with an offset (`+01:00`), with or
    /// without the fraction. nil for a time without a zone and for a date or
    /// time that doesn't exist.
    public init?(iso: String) {
        var u = ArraySlice(iso.utf8)
        func digits(_ n: Int) -> Int? {
            guard u.count >= n else { return nil }
            var v = 0
            for b in u.prefix(n) {
                guard b >= 0x30, b <= 0x39 else { return nil }
                v = v * 10 + Int(b - 0x30)
            }
            u = u.dropFirst(n)
            return v
        }
        func skip(_ c: Character) -> Bool {
            guard u.first == c.asciiValue else { return false }
            u = u.dropFirst()
            return true
        }
        guard let y = digits(4), skip("-"), let mo = digits(2), skip("-"), let d = digits(2), skip("T"),
              let h = digits(2), skip(":"), let mi = digits(2),
              (1...12).contains(mo), d >= 1, d <= Self.daysIn(month: mo, year: y), h < 24, mi < 60
        else { return nil }
        var s = 0
        var milli = 0
        if skip(":") {
            guard let v = digits(2), v < 60 else { return nil }
            s = v
            if skip(".") {
                let fraction = u.prefix { $0 >= 0x30 && $0 <= 0x39 }
                guard !fraction.isEmpty, fraction.count <= 9 else { return nil }
                for i in 0..<3 {
                    milli = milli * 10 + (i < fraction.count ? Int(fraction[fraction.startIndex + i] - 0x30) : 0)
                }
                u = u.dropFirst(fraction.count)
            }
        }
        var offset = 0
        if !skip("Z") {
            let east = skip("+")
            guard east || skip("-"), let oh = digits(2) else { return nil }
            _ = skip(":")
            guard let om = digits(2), oh < 24, om < 60 else { return nil }
            offset = (oh * 60 + om) * (east ? 1 : -1)
        }
        guard u.isEmpty else { return nil }
        let minutes = Self.days(y, mo, d) * 1440 + Int64(h * 60 + mi - offset)
        ms = minutes * 60_000 + Int64(s * 1000 + milli)
    }

    // MARK: The calendar (proleptic Gregorian, whatever calendar the phone uses)

    static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 { a >= 0 ? a / b : -((-a + b - 1) / b) }

    /// Days since 1970 → year, month, day.
    static func civil(_ days: Int64) -> (Int, Int, Int) {
        let z = days + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = Int(mp < 10 ? mp + 3 : mp - 9)
        return (Int(yoe + era * 400) + (month <= 2 ? 1 : 0), month, Int(doy - (153 * mp + 2) / 5 + 1))
    }

    /// Year, month, day → days since 1970.
    static func days(_ year: Int, _ month: Int, _ day: Int) -> Int64 {
        let y = Int64(month <= 2 ? year - 1 : year)
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let mp = Int64(month > 2 ? month - 3 : month + 9)
        let doy = (153 * mp + 2) / 5 + Int64(day) - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    static func daysIn(month: Int, year: Int) -> Int {
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        return month == 2 ? (leap ? 29 : 28) : [4, 6, 9, 11].contains(month) ? 30 : 31
    }
}

/// A local calendar date as the contract names it: `2026-11-19`. Always the
/// Gregorian date, also on a phone set to the Buddhist or Japanese calendar.
public enum DayName {
    public static func of(_ date: Date, zone: TimeZone = .current) -> String {
        let local = Stamp(date).ms + Int64(zone.secondsFromGMT(for: date)) * 1000
        let (y, m, d) = Stamp.civil(Stamp.floorDiv(local, 86_400_000))
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// `text` when it has the shape of a day's name.
    static func checked(_ text: String?) -> String? {
        guard let text, text.utf8.count == 10 else { return nil }
        for (i, b) in text.utf8.enumerated() {
            guard i == 4 || i == 7 ? b == 0x2D : (b >= 0x30 && b <= 0x39) else { return nil }
        }
        return text
    }
}
