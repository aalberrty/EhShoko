import Foundation

// MARK: Pure-Integer UTC Date Parsing

enum DateFormat {
    static let publish = "yyyy-MM-dd HH:mm"
    static let torrent = "yyyy-MM-dd HH:mm"
    static let comment = "dd MMMM yyyy, HH:mm"
    static let github = "yyyy-MM-dd'T'HH:mm:ss'Z'"
}

enum DateParse {
    private static let months: [String: Int] = [
        "January": 1, "February": 2, "March": 3, "April": 4, "May": 5, "June": 6,
        "July": 7, "August": 8, "September": 9, "October": 10, "November": 11, "December": 12
    ]

    static func publishDate(_ slice: HTMLSlice) -> Date? {
        let trimmed = slice.trimmedASCII()
        let base = trimmed.start
        guard trimmed.count == 16,
              trimmed[base + 4] == 0x2D && trimmed[base + 7] == 0x2D
                  && trimmed[base + 10] == 0x20 && trimmed[base + 13] == 0x3A,
              let year = trimmed.digits(base, 4), let month = trimmed.digits(base + 5, 2),
              let day = trimmed.digits(base + 8, 2), let hour = trimmed.digits(base + 11, 2),
              let minute = trimmed.digits(base + 14, 2)
        else { return nil }
        return utcEpoch(year: year, month: month, day: day, hour: hour, minute: minute)
    }

    static func publishDate(_ time: String) -> Date? {
        var copy = time
        return copy.withUTF8 { publishDate(HTMLSlice(raw: UnsafeRawBufferPointer($0), start: 0, end: $0.count)) }
    }

    static func commentDate(_ time: String) -> Date? {
        let parts = time.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 4, parts[2].hasSuffix(","),
              let day = asciiDigits(parts[0], maxLen: 2), let month = months[String(parts[1])],
              let year = asciiDigits(parts[2].dropLast(), maxLen: 4)
        else { return nil }
        let clock = parts[3].split(separator: ":")
        guard clock.count == 2,
              let hour = asciiDigits(clock[0], maxLen: 2), let minute = asciiDigits(clock[1], maxLen: 2)
        else { return nil }
        return utcEpoch(year: year, month: month, day: day, hour: hour, minute: minute)
    }

    private static func asciiDigits(_ text: Substring, maxLen: Int) -> Int? {
        let bytes = text.utf8
        guard !bytes.isEmpty, bytes.count <= maxLen else { return nil }
        var total = 0
        for byte in bytes {
            guard byte >= 0x30 && byte <= 0x39 else { return nil }
            total = total * 10 + Int(byte - 0x30)
        }
        return total
    }

    static func githubDate(_ time: String) -> Date? {
        var copy = time
        return copy.withUTF8 { buf in
            let slice = HTMLSlice(raw: UnsafeRawBufferPointer(buf), start: 0, end: buf.count)
            guard slice.count == 20, hasISO8601Marks(slice),
                  let year = slice.digits(0, 4), let month = slice.digits(5, 2),
                  let day = slice.digits(8, 2), let hour = slice.digits(11, 2),
                  let minute = slice.digits(14, 2), let second = slice.digits(17, 2)
            else { return nil }
            return utcEpoch(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        }
    }

    private static func hasISO8601Marks(_ slice: HTMLSlice) -> Bool {
        slice[4] == 0x2D && slice[7] == 0x2D && slice[10] == 0x54
            && slice[13] == 0x3A && slice[16] == 0x3A && slice[19] == 0x5A
    }

    /// Howard Hinnant's `days_from_civil` converting UTC civil date/time to Unix epoch.
    static func utcEpoch(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0) -> Date? {
        // Bound year to 1...9999 so untrusted huge years never overflow the epoch arithmetic.
        guard (1...9999).contains(year), (1...12).contains(month), (0...23).contains(hour),
              (0...59).contains(minute), (0...59).contains(second),
              (1...daysInMonth(year: year, month: month)).contains(day)
        else { return nil }
        let adjYear = month <= 2 ? year - 1 : year
        let era = (adjYear >= 0 ? adjYear : adjYear - 399) / 400
        let yoe = adjYear - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let secs = (era * 146_097 + doe - 719_468) * 86_400 + hour * 3600 + minute * 60 + second
        return Date(timeIntervalSince1970: TimeInterval(secs))
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}
