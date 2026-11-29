import Foundation

public struct ICSImportResult: Sendable {
    public let entries: [ScheduleEntry]
    public let skippedEvents: Int

    public init(entries: [ScheduleEntry], skippedEvents: Int = 0) {
        self.entries = entries
        self.skippedEvents = skippedEvents
    }
}

/// Parses RFC 5545 iCalendar (`.ics`) timetable exports (including WakeUp 课程表 and university 教务处 exports).
public enum ICSParser {
    private struct RawEvent {
        var summary: String = ""
        var location: String = ""
        var description: String = ""
        var dtStartRaw: String = ""
        var dtStartTZID: String? = nil
        var dtEndRaw: String = ""
        var dtEndTZID: String? = nil
        var rrule: String? = nil
    }

    private struct GroupingKey: Hashable {
        let courseName: String
        let location: String
        let teacher: String
        let weekday: Weekday
        let startPeriod: Int
        let endPeriod: Int
    }

    public static func parse(
        icsString: String,
        settings: ScheduleSettings,
        calendar: Calendar = .current
    ) -> ICSImportResult {
        let unfoldedLines = unfoldLines(icsString)
        let rawEvents = extractEvents(from: unfoldedLines)

        var groupedWeeks: [GroupingKey: Set<Int>] = [:]
        var groupedNotes: [GroupingKey: String] = [:]
        var skipped = 0

        for event in rawEvents {
            let summary = unescapeICS(event.summary).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !summary.isEmpty,
                  let startDate = parseICSDate(event.dtStartRaw, tzid: event.dtStartTZID, calendar: calendar) else {
                skipped += 1
                continue
            }
            let endDate = parseICSDate(event.dtEndRaw, tzid: event.dtEndTZID, calendar: calendar)
                ?? startDate.addingTimeInterval(45 * 60)

            let weekday = Weekday.from(date: startDate, calendar: calendar)
            let startComps = calendar.dateComponents([.hour, .minute], from: startDate)
            let endComps = calendar.dateComponents([.hour, .minute], from: endDate)
            let startMins = (startComps.hour ?? 8) * 60 + (startComps.minute ?? 0)
            let endMins = max(startMins + 30, (endComps.hour ?? 9) * 60 + (endComps.minute ?? 0))

            let (startPeriod, endPeriod) = mapMinutesToPeriods(
                startMinutes: startMins,
                endMinutes: endMins,
                slots: settings.periodSlots
            )

            let location = unescapeICS(event.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = unescapeICS(event.description).trimmingCharacters(in: .whitespacesAndNewlines)
            let teacher = extractTeacher(from: desc)

            let key = GroupingKey(
                courseName: summary,
                location: location,
                teacher: teacher,
                weekday: weekday,
                startPeriod: startPeriod,
                endPeriod: endPeriod
            )

            let weeks = resolveWeeks(
                startDate: startDate,
                rrule: event.rrule,
                settings: settings,
                calendar: calendar
            )
            groupedWeeks[key, default: []].formUnion(weeks)
            if groupedNotes[key] == nil, !desc.isEmpty {
                groupedNotes[key] = desc
            }
        }

        let uniqueNames = Array(Set(groupedWeeks.keys.map(\.courseName))).sorted()
        var colorMap: [String: String] = [:]
        for (idx, name) in uniqueNames.enumerated() {
            colorMap[name] = Course.paletteHexes[idx % Course.paletteHexes.count]
        }

        var entries: [ScheduleEntry] = []
        for (key, weekSet) in groupedWeeks {
            let sortedWeeks = weekSet.sorted()
            let startWeek = sortedWeeks.first ?? 1
            let endWeek = sortedWeeks.last ?? 16
            let parity = inferParity(weeks: sortedWeeks)

            entries.append(
                ScheduleEntry(
                    courseName: key.courseName,
                    location: key.location,
                    teacher: key.teacher,
                    weekday: key.weekday,
                    startPeriod: key.startPeriod,
                    endPeriod: key.endPeriod,
                    startWeek: startWeek,
                    endWeek: endWeek,
                    weekParity: parity,
                    colorHex: colorMap[key.courseName] ?? Course.paletteHexes[0],
                    notes: groupedNotes[key] ?? ""
                )
            )
        }

        entries.sort {
            if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
            if $0.startPeriod != $1.startPeriod { return $0.startPeriod < $1.startPeriod }
            return $0.courseName < $1.courseName
        }

        return ICSImportResult(entries: entries, skippedEvents: skipped)
    }

    // MARK: - Internals

    private static func unfoldLines(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result: [String] = []
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !result.isEmpty {
                result[result.count - 1].append(String(line.dropFirst()))
            } else {
                result.append(line)
            }
        }
        return result
    }

    private static func extractEvents(from lines: [String]) -> [RawEvent] {
        var events: [RawEvent] = []
        var current: RawEvent? = nil

        for line in lines {
            if line == "BEGIN:VEVENT" {
                current = RawEvent()
                continue
            }
            if line == "END:VEVENT" {
                if let ev = current {
                    events.append(ev)
                }
                current = nil
                continue
            }
            guard current != nil, let colonIdx = line.firstIndex(of: ":") else { continue }
            let left = String(line[..<colonIdx])
            let value = String(line[line.index(after: colonIdx)...])
            let parts = left.split(separator: ";")
            let propName = parts.first.map { String($0).uppercased() } ?? ""
            var tzid: String? = nil
            for param in parts.dropFirst() {
                if param.uppercased().hasPrefix("TZID=") {
                    tzid = String(param.dropFirst(5))
                }
            }

            switch propName {
            case "SUMMARY": current?.summary = value
            case "LOCATION": current?.location = value
            case "DESCRIPTION": current?.description = value
            case "DTSTART":
                current?.dtStartRaw = value
                current?.dtStartTZID = tzid
            case "DTEND":
                current?.dtEndRaw = value
                current?.dtEndTZID = tzid
            case "RRULE": current?.rrule = value
            default: break
            }
        }
        return events
    }

    private static func parseICSDate(_ raw: String, tzid: String?, calendar: Calendar) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 8 else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if cleaned.hasSuffix("Z") {
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return formatter.date(from: cleaned)
        }

        if let tzid, let tz = TimeZone(identifier: tzid) {
            formatter.timeZone = tz
        } else {
            formatter.timeZone = calendar.timeZone
        }

        if cleaned.contains("T") {
            formatter.dateFormat = "yyyyMMdd'T'HHmmss"
            return formatter.date(from: cleaned)
        } else {
            formatter.dateFormat = "yyyyMMdd"
            return formatter.date(from: cleaned)
        }
    }

    private static func mapMinutesToPeriods(
        startMinutes: Int,
        endMinutes: Int,
        slots: [PeriodSlot]
    ) -> (Int, Int) {
        let sorted = slots.sorted { $0.period < $1.period }
        guard !sorted.isEmpty else { return (1, 2) }

        let startSlot = sorted.min {
            abs($0.startMinutes - startMinutes) < abs($1.startMinutes - startMinutes)
        } ?? sorted[0]

        let endSlot = sorted.min {
            abs($0.endMinutes - endMinutes) < abs($1.endMinutes - endMinutes)
        } ?? startSlot

        let s = startSlot.period
        let e = max(s, endSlot.period)
        return (s, e)
    }

    private static func resolveWeeks(
        startDate: Date,
        rrule: String?,
        settings: ScheduleSettings,
        calendar: Calendar
    ) -> [Int] {
        let baseWeek = max(1, min(settings.totalWeeks, ScheduleCalculator.rawWeekNumber(
            for: startDate,
            settings: settings,
            calendar: calendar
        )))

        guard let rrule, !rrule.isEmpty else {
            return [baseWeek]
        }

        var params: [String: String] = [:]
        for kv in rrule.split(separator: ";") {
            let pair = kv.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                params[String(pair[0]).uppercased()] = String(pair[1]).uppercased()
            }
        }

        guard params["FREQ"] == "WEEKLY" else {
            return [baseWeek]
        }

        let interval = max(1, Int(params["INTERVAL"] ?? "1") ?? 1)
        var weeks: [Int] = []

        if let countStr = params["COUNT"], let count = Int(countStr), count > 0 {
            for i in 0..<count {
                let w = baseWeek + i * interval
                if w <= settings.totalWeeks {
                    weeks.append(w)
                }
            }
        } else if let untilStr = params["UNTIL"],
                  let untilDate = parseICSDate(untilStr, tzid: nil, calendar: calendar) {
            let endWeek = max(baseWeek, min(settings.totalWeeks, ScheduleCalculator.rawWeekNumber(
                for: untilDate,
                settings: settings,
                calendar: calendar
            )))
            var w = baseWeek
            while w <= endWeek {
                weeks.append(w)
                w += interval
            }
        } else {
            var w = baseWeek
            while w <= min(16, settings.totalWeeks) {
                weeks.append(w)
                w += interval
            }
        }

        return weeks.isEmpty ? [baseWeek] : weeks
    }

    private static func inferParity(weeks: [Int]) -> WeekParity {
        guard weeks.count >= 2 else { return .all }
        let allOdd = weeks.allSatisfy { $0 % 2 == 1 }
        if allOdd { return .odd }
        let allEven = weeks.allSatisfy { $0 % 2 == 0 }
        if allEven { return .even }
        return .all
    }

    private static func extractTeacher(from description: String) -> String {
        guard !description.isEmpty else { return "" }
        let patterns = ["教师：", "教师:", "老师：", "老师:", "任课教师：", "任课教师:"]
        for line in description.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            for p in patterns {
                if let range = trimmed.range(of: p) {
                    let after = trimmed[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    let token = after.split(whereSeparator: { $0 == " " || $0 == "，" || $0 == "," || $0 == ";" }).first
                    if let token, !token.isEmpty {
                        return String(token)
                    }
                }
            }
        }
        return ""
    }

    private static func unescapeICS(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
