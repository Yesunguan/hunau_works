import Foundation

// MARK: - CIMS / CAS Wire Models

/// Flexible JSON status code decoder accepting either `"1000"` (String) or `1000` (Int),
/// as HUNAU CIMS returns String in `getqrcode` and Int in `othertype`/`checkAuthcode`.
public struct FlexibleStatusCode: Decodable, Equatable, Sendable {
    public let stringValue: String

    public var intValue: Int? {
        Int(stringValue)
    }

    public init(_ stringValue: String) {
        self.stringValue = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public init(_ intValue: Int) {
        self.stringValue = String(intValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self.stringValue = String(intVal)
        } else if let strVal = try? container.decode(String.self) {
            self.stringValue = strVal.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let doubleVal = try? container.decode(Double.self) {
            self.stringValue = String(Int(doubleVal))
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected CIMS status as Int or String"
                )
            )
        }
    }
}

/// Parsed configuration scraped from `https://sso.hunau.edu.cn/cas/login` (`#cims_form` + `CIMS.init({...})`).
public struct CIMSLoginPageConfig: Equatable, Sendable {
    public let execution: String
    public let eventId: String
    public let geolocation: String
    public let formUsername: String
    public let cimsHost: String
    public let postAction: String
    public let postArgument: String
    public let cimsSig: String
    public let appSig: String

    public init(
        execution: String,
        eventId: String,
        geolocation: String,
        formUsername: String,
        cimsHost: String,
        postAction: String,
        postArgument: String,
        cimsSig: String,
        appSig: String
    ) {
        self.execution = execution
        self.eventId = eventId
        self.geolocation = geolocation
        self.formUsername = formUsername
        self.cimsHost = cimsHost
        self.postAction = postAction
        self.postArgument = postArgument
        self.cimsSig = cimsSig
        self.appSig = appSig
    }
}

/// Response payload from `GET /authn/api/verify/getqrcode`.
public struct CIMSQRCodeResponse: Decodable, Equatable, Sendable {
    public let status: FlexibleStatusCode
    public let msg: String?
    public let policy: String?
    public let authtypes: String?
    public let token: String?

    enum CodingKeys: String, CodingKey {
        case status
        case msg
        case policy
        case authtypes
        case token
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try c.decode(FlexibleStatusCode.self, forKey: .status)
        self.msg = try? c.decodeIfPresent(String.self, forKey: .msg)
        if let strPolicy = try? c.decodeIfPresent(String.self, forKey: .policy) {
            self.policy = strPolicy
        } else if let intPolicy = try? c.decodeIfPresent(Int.self, forKey: .policy) {
            self.policy = String(intPolicy)
        } else {
            self.policy = nil
        }
        self.authtypes = try? c.decodeIfPresent(String.self, forKey: .authtypes)
        self.token = try? c.decodeIfPresent(String.self, forKey: .token)
    }
}

/// Response payload from `POST /authn/api/verify/othertype`.
public struct CIMSOtherTypeResponse: Decodable, Equatable, Sendable {
    public struct Body: Decodable, Equatable, Sendable {
        public let serialNumber: String?
        public let encryptor: String?
        public let publicKey: String?
        public let token: String?
    }

    public let status: FlexibleStatusCode
    public let msg: String?
    public let responseBody: Body?

    enum CodingKeys: String, CodingKey {
        case status
        case msg
        case responseBody = "response_body"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try c.decode(FlexibleStatusCode.self, forKey: .status)
        self.msg = try? c.decodeIfPresent(String.self, forKey: .msg)
        // Error responses may encode "response_body": "" or null; decode defensively.
        self.responseBody = try? c.decodeIfPresent(Body.self, forKey: .responseBody)
    }
}

/// Response payload from `POST /authn/api/verify/checkAuthcode`.
public struct CIMSCheckAuthcodeResponse: Decodable, Equatable, Sendable {
    public struct Body: Decodable, Equatable, Sendable {
        public let usersign: String?
        public let userSign: String?

        public var effectiveUserSign: String? {
            if let s = usersign, !s.isEmpty { return s }
            if let s = userSign, !s.isEmpty { return s }
            return nil
        }
    }

    public let status: FlexibleStatusCode
    public let msg: String?
    public let responseBody: Body?

    enum CodingKeys: String, CodingKey {
        case status
        case msg
        case responseBody = "response_body"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try c.decode(FlexibleStatusCode.self, forKey: .status)
        self.msg = try? c.decodeIfPresent(String.self, forKey: .msg)
        // Error responses (e.g. 90091, 9011, 9052) may encode "response_body": "" or null.
        self.responseBody = try? c.decodeIfPresent(Body.self, forKey: .responseBody)
    }
}

/// Parsed week segment from 强智 `周次(节次)` text.
public struct ParsedWeekSegment: Equatable, Sendable {
    public let startWeek: Int
    public let endWeek: Int
    public let parity: WeekParity

    public init(startWeek: Int, endWeek: Int, parity: WeekParity) {
        self.startWeek = startWeek
        self.endWeek = endWeek
        self.parity = parity
    }
}

/// Parses HUNAU SSO (Apereo CAS + Trusfort CIMS 2.x) HTML/JSON responses and
/// 强智 `/jsxsd/xskb/xskb_list.do` `#kbtable` HTML timetables.
public enum EduTimetableParser {

    // MARK: - CIMS / CAS Login Page Scraping

    /// Scrapes `#cims_form` hidden inputs and `CIMS.init({...})` parameters from CAS login HTML.
    public static func parseCIMSLoginPage(
        html: String,
        pageURL: URL? = nil
    ) throws -> CIMSLoginPageConfig {
        let formScope = extractFormHTML(from: html, id: "cims_form") ?? html
        let formInputs = extractInputValues(from: formScope)

        guard let execution = formInputs["execution"], !execution.isEmpty else {
            throw EduSyncError.parseError("未能从统一身份认证页面提取 execution 令牌。")
        }
        let eventId = formInputs["_eventId"].flatMap { $0.isEmpty ? nil : $0 } ?? "login"
        let geolocation = formInputs["geolocation"] ?? ""
        let formUsername = formInputs["username"] ?? "aaaaaaa"

        guard let initObjectRaw = extractCIMSInitObjectLiteral(from: html) else {
            throw EduSyncError.parseError("未能从统一身份认证页面提取 CIMS.init 配置。")
        }

        let initMap = parseJSObjectStringFields(from: initObjectRaw)
        guard let rawHost = initMap["host"], !rawHost.isEmpty else {
            throw EduSyncError.parseError("CIMS 配置缺少认证主机地址（host）。")
        }
        guard let sigRequest = initMap["sig_request"], !sigRequest.isEmpty else {
            throw EduSyncError.parseError("CIMS 配置缺少签名请求（sig_request）。")
        }

        let sigParts = sigRequest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard sigParts.count == 2, !sigParts[0].isEmpty, !sigParts[1].isEmpty else {
            throw EduSyncError.parseError("CIMS 签名格式（sig_request）无效。")
        }

        let normalizedHost = rawHost.hasSuffix("/") ? String(rawHost.dropLast()) : rawHost
        let postAction = initMap["postaction"].flatMap { $0.isEmpty ? nil : $0 }
            ?? pageURL?.absoluteString
            ?? "https://sso.hunau.edu.cn/cas/login"
        let postArgument = initMap["postArgument"].flatMap { $0.isEmpty ? nil : $0 }
            ?? "signedCimsResponse"

        return CIMSLoginPageConfig(
            execution: execution,
            eventId: eventId,
            geolocation: geolocation,
            formUsername: formUsername,
            cimsHost: normalizedHost,
            postAction: postAction,
            postArgument: postArgument,
            cimsSig: String(sigParts[0]),
            appSig: String(sigParts[1])
        )
    }

    // MARK: - Redirect & Session-Expired Detection

    /// Extracts an automatic JavaScript or `<meta http-equiv="refresh">` redirect URL when the HTML
    /// represents a redirect stub rather than a rendered timetable page.
    public static func extractTopLevelJSRedirectURL(from html: String, baseURL: URL? = nil) -> URL? {
        if containsTimetableTable(html) {
            return nil
        }

        // 1. Check `<script>...</script>` blocks for direct location assignments
        let scriptPattern = #"(?is)<script\b[^>]*>(.*?)</script>"#
        if let regex = try? NSRegularExpression(pattern: scriptPattern) {
            let nsHTML = html as NSString
            let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
            for match in matches {
                guard match.numberOfRanges >= 2 else { continue }
                let scriptBody = nsHTML.substring(with: match.range(at: 1))
                // Skip large scripts with function definitions unless there's a clear top-level redirect
                if scriptBody.count > 1200 && scriptBody.range(of: "function ", options: .caseInsensitive) != nil {
                    continue
                }
                if let rawTarget = matchJSLocationTarget(in: scriptBody) {
                    let unescaped = decodeHTMLEntities(rawTarget).trimmingCharacters(in: .whitespacesAndNewlines)
                    if let resolved = resolveURL(unescaped, relativeTo: baseURL) {
                        return resolved
                    }
                }
            }
        }

        // 2. Check `<meta http-equiv="refresh" content="0;url=...">`
        let metaPattern = #"(?i)<meta\b[^>]*http-equiv\s*=\s*['"]?refresh['"]?[^>]*content\s*=\s*['"][^'"]*url\s*=\s*([^'">\s]+)['"][^>]*>"#
        if let regex = try? NSRegularExpression(pattern: metaPattern),
           let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
           match.numberOfRanges >= 2 {
            let raw = (html as NSString).substring(with: match.range(at: 1))
            let unescaped = decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if let resolved = resolveURL(unescaped, relativeTo: baseURL) {
                return resolved
            }
        }

        return nil
    }

    /// Detects whether an HTML response from `/jsxsd` indicates an unauthenticated or expired session.
    public static func isSessionExpiredHTML(_ html: String) -> Bool {
        if containsTimetableTable(html) {
            return false
        }

        let expiredMarkers = [
            "用户没有登录",
            "请先登录",
            "登录超时",
            "会话已过期",
            "您的账号已在别处登录"
        ]
        for marker in expiredMarkers where html.contains(marker) {
            return true
        }

        if let redirectURL = extractTopLevelJSRedirectURL(from: html) {
            let lower = redirectURL.absoluteString.lowercased()
            if lower.contains("/cas/login")
                || lower.contains("sso.hunau.edu.cn")
                || lower.contains("logintoxk")
                || lower.contains("logon.do") {
                return true
            }
        }

        let lowerHTML = html.lowercased()
        if lowerHTML.contains("id=\"cims_form\"")
            || lowerHTML.contains("id='cims_form'")
            || lowerHTML.contains("cims.init(")
            || lowerHTML.contains("xk/logintoxk") {
            return true
        }

        return false
    }

    // MARK: - 强智 `/jsxsd/xskb/xskb_list.do` HTML Timetable Parser

    /// Parses 强智 `/jsxsd/xskb/xskb_list.do` HTML into `EduTimetableResult`.
    /// Reads `.kbcontent` ONLY and ignores `.kbcontent1` to prevent duplicate courses.
    public static func parseQiangzhiTimetableHTML(
        _ html: String,
        requestedSemester: String = "",
        fetchedAt: Date = Date()
    ) throws -> EduTimetableResult {
        if isSessionExpiredHTML(html) {
            throw EduSyncError.sessionExpired
        }

        guard let tableHTML = extractTimetableTableHTML(from: html) else {
            throw EduSyncError.parseError("未在教务页面中找到课表表格（#kbtable），请确认账号已正确登录。")
        }

        let semesters = parseSemesterOptions(from: html)
        let activeSemesterTerm: String = {
            if let current = semesters.first(where: \.isCurrent), !current.id.isEmpty {
                return current.id
            }
            let req = requestedSemester.trimmingCharacters(in: .whitespacesAndNewlines)
            if !req.isEmpty {
                return req
            }
            if let first = semesters.first, !first.id.isEmpty {
                return first.id
            }
            return EduSyncConfig.suggestedSemesterTerms(reference: fetchedAt)
                .first(where: \.isCurrent)?.id ?? ""
        }()

        let semesterLabel: String = {
            if let matched = semesters.first(where: { $0.id == activeSemesterTerm }) {
                return matched.label
            }
            return EduSyncConfig.semesterLabel(for: activeSemesterTerm)
        }()

        let studentName = extractStudentName(from: html)
        var warnings: [String] = []

        struct RawCourseEntry {
            let courseName: String
            let location: String
            let teacher: String
            let weekday: Weekday
            let startPeriod: Int
            let endPeriod: Int
            let startWeek: Int
            let endWeek: Int
            let weekParity: WeekParity
        }

        struct DedupKey: Hashable {
            let courseName: String
            let location: String
            let teacher: String
            let weekday: Weekday
            let startPeriod: Int
            let endPeriod: Int
            let startWeek: Int
            let endWeek: Int
            let weekParity: WeekParity
        }

        let rows = extractTagBlocks(named: "tr", in: tableHTML)
        var rawEntries: [RawCourseEntry] = []
        var seenKeys: Set<DedupKey> = []
        var dataRowIndex = 0

        for rowHTML in rows {
            let cells = extractRowCells(from: rowHTML)
            guard !cells.isEmpty else { continue }

            // Header row check: row with 星期一..星期日 or all <th> cells
            let rowPlainText = stripHTMLTags(rowHTML)
            if rowPlainText.contains("星期一") && rowPlainText.contains("星期二") {
                continue
            }
            if cells.allSatisfy({ $0.tag == "th" }) {
                continue
            }

            let rowHeaderText = decodeHTMLEntities(stripHTMLTags(cells[0].innerHTML))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            // Ignore trailing 备注 / 说明 row
            if rowHeaderText.contains("备注") || rowHeaderText.contains("说明") {
                continue
            }

            // Must have weekday cells after the period header column
            let dayCells = Array(cells.dropFirst())
            guard !dayCells.isEmpty else { continue }

            dataRowIndex += 1
            let defaultPeriods = parseRowDefaultPeriods(
                rowHeaderText: rowHeaderText,
                fallbackRowIndex: dataRowIndex
            )

            for (dayOffset, cell) in dayCells.prefix(7).enumerated() {
                guard let weekday = Weekday(rawValue: dayOffset + 1) else { continue }
                let contentBlocks = extractKBContentBlocks(from: cell.innerHTML)
                for contentHTML in contentBlocks {
                    let courseChunks = splitMultiCourseCell(contentHTML)
                    for chunk in courseChunks {
                        guard let parsed = parseCourseBlock(
                            chunkHTML: chunk,
                            defaultStartPeriod: defaultPeriods.start,
                            defaultEndPeriod: defaultPeriods.end,
                            warnings: &warnings
                        ) else {
                            continue
                        }

                        for seg in parsed.weekSegments {
                            let dedupKey = DedupKey(
                                courseName: parsed.courseName,
                                location: parsed.location,
                                teacher: parsed.teacher,
                                weekday: weekday,
                                startPeriod: parsed.startPeriod,
                                endPeriod: parsed.endPeriod,
                                startWeek: seg.startWeek,
                                endWeek: seg.endWeek,
                                weekParity: seg.parity
                            )
                            if seenKeys.insert(dedupKey).inserted {
                                rawEntries.append(
                                    RawCourseEntry(
                                        courseName: parsed.courseName,
                                        location: parsed.location,
                                        teacher: parsed.teacher,
                                        weekday: weekday,
                                        startPeriod: parsed.startPeriod,
                                        endPeriod: parsed.endPeriod,
                                        startWeek: seg.startWeek,
                                        endWeek: seg.endWeek,
                                        weekParity: seg.parity
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }

        // Deterministic color mapping per courseName (consistent across all discontinuous segments)
        let uniqueNames = Array(Set(rawEntries.map(\.courseName))).sorted()
        var colorMap: [String: String] = [:]
        for (idx, name) in uniqueNames.enumerated() {
            colorMap[name] = Course.paletteHexes[idx % Course.paletteHexes.count]
        }

        var entries = rawEntries.map { item in
            ScheduleEntry(
                courseName: item.courseName,
                location: item.location,
                teacher: item.teacher,
                weekday: item.weekday,
                startPeriod: item.startPeriod,
                endPeriod: item.endPeriod,
                startWeek: item.startWeek,
                endWeek: item.endWeek,
                weekParity: item.weekParity,
                colorHex: colorMap[item.courseName] ?? Course.paletteHexes[0],
                notes: ""
            )
        }

        entries.sort { lhs, rhs in
            if lhs.weekday != rhs.weekday { return lhs.weekday < rhs.weekday }
            if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
            if lhs.endPeriod != rhs.endPeriod { return lhs.endPeriod < rhs.endPeriod }
            if lhs.startWeek != rhs.startWeek { return lhs.startWeek < rhs.startWeek }
            if lhs.endWeek != rhs.endWeek { return lhs.endWeek < rhs.endWeek }
            return lhs.courseName < rhs.courseName
        }

        return EduTimetableResult(
            entries: entries,
            semesterTerm: activeSemesterTerm,
            semesterLabel: semesterLabel,
            studentName: studentName,
            availableSemesters: semesters,
            warnings: warnings,
            fetchedAt: fetchedAt
        )
    }

    // MARK: - Week & Period Spec Parser (Public for Unit Tests)

    /// Parses 强智 `周次(节次)` text (e.g. `1-4,6-16(周)[01-02节]`, `1-15(单周)[03-04节]`,
    /// `2-16(双)[05-06节]`, `5(周)[09-10节]`, `1-16周[01-02-03-04节]`, `01020304`).
    public static func parseWeekAndPeriodSpec(
        _ raw: String,
        explicitPeriod: String? = nil,
        defaultStartPeriod: Int,
        defaultEndPeriod: Int
    ) -> (segments: [ParsedWeekSegment], startPeriod: Int, endPeriod: Int, parsedWeeksExplicitly: Bool) {
        let normalized = normalizePunctuation(raw)

        // 1. Extract bracketed period specification `[...]`
        var bracketPeriodText: String? = nil
        var weekPart = normalized
        if let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]"#) {
            let ns = normalized as NSString
            let matches = regex.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
            for match in matches {
                if match.numberOfRanges >= 2 {
                    let content = ns.substring(with: match.range(at: 1))
                    if content.contains("节") || content.rangeOfCharacter(from: .decimalDigits) != nil {
                        bracketPeriodText = content
                    }
                }
            }
            weekPart = regex.stringByReplacingMatches(
                in: normalized,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: ""
            )
        }

        // 2. Parse periods (explicit bracketed -> explicitPeriod tag -> row default)
        let (startPeriod, endPeriod): (Int, Int) = {
            if let bp = bracketPeriodText, let parsed = parsePeriodRange(from: bp) {
                return parsed
            }
            if let ep = explicitPeriod, let parsed = parsePeriodRange(from: normalizePunctuation(ep)) {
                return parsed
            }
            let s = max(1, min(12, defaultStartPeriod))
            let e = max(s, min(12, defaultEndPeriod))
            return (s, e)
        }()

        // 3. Parse comma-separated week segments with parity
        let segments = parseWeekSegments(from: weekPart)
        if segments.isEmpty {
            return (
                [ParsedWeekSegment(startWeek: 1, endWeek: 16, parity: .all)],
                startPeriod,
                endPeriod,
                false
            )
        }
        return (segments, startPeriod, endPeriod, true)
    }

    /// Parses a period expression such as `01-02节`, `01-02-03-04节`, `01020304`, `11-12`, `3-4节`, `第5节`.
    public static func parsePeriodRange(from raw: String) -> (start: Int, end: Int)? {
        let cleaned = normalizePunctuation(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // Check for pure concatenated 2-digit period codes like "01020304" or "0102"
        let strippedUnit = cleaned
            .replacingOccurrences(of: "第", with: "")
            .replacingOccurrences(of: "节", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if strippedUnit.count >= 4,
           strippedUnit.count % 2 == 0,
           strippedUnit.allSatisfy(\.isASCII),
           strippedUnit.allSatisfy(\.isNumber) {
            var pairs: [Int] = []
            var idx = strippedUnit.startIndex
            while idx < strippedUnit.endIndex {
                let next = strippedUnit.index(idx, offsetBy: 2)
                if let val = Int(strippedUnit[idx..<next]), val >= 1 && val <= 16 {
                    pairs.append(val)
                }
                idx = next
            }
            if let minP = pairs.min(), let maxP = pairs.max() {
                let clampedStart = max(1, min(12, minP))
                let clampedEnd = max(clampedStart, min(12, maxP))
                return (clampedStart, clampedEnd)
            }
        }

        // General digit extraction (`01-02节`, `01-02-03-04节`, `1-2`, `11-12`)
        let nums = extractIntegers(from: cleaned).filter { $0 >= 1 && $0 <= 16 }
        guard let minP = nums.min(), let maxP = nums.max() else { return nil }
        let clampedStart = max(1, min(12, minP))
        let clampedEnd = max(clampedStart, min(12, maxP))
        return (clampedStart, clampedEnd)
    }

    // MARK: - Private Week Segment Parsing

    private static func parseWeekSegments(from weekText: String) -> [ParsedWeekSegment] {
        let trimmed = weekText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let rawTokens = trimmed
            .split(whereSeparator: { $0 == "," || $0 == "、" || $0 == ";" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !rawTokens.isEmpty else { return [] }

        // Detect shared trailing parity on the last token when earlier tokens are bare numbers/ranges
        // e.g. "1-4,6-14(双周)" -> shared parity `.even`; whereas "1-7(单周),8-16(双周)" -> per-token parity.
        let sharedTrailingParity: WeekParity = {
            guard rawTokens.count > 1, let last = rawTokens.last else { return .all }
            let earlierHaveMarkers = rawTokens.dropLast().contains {
                $0.contains("单") || $0.contains("双") || $0.contains("周")
            }
            guard !earlierHaveMarkers else { return .all }
            if last.contains("单") { return .odd }
            if last.contains("双") { return .even }
            return .all
        }()

        var segments: [ParsedWeekSegment] = []
        for token in rawTokens {
            let tokenParity: WeekParity
            if token.contains("单") {
                tokenParity = .odd
            } else if token.contains("双") {
                tokenParity = .even
            } else if token.contains("周") {
                tokenParity = .all
            } else {
                tokenParity = sharedTrailingParity
            }

            let nums = extractIntegers(from: token).filter { $0 >= 1 && $0 <= 30 }
            guard !nums.isEmpty else { continue }

            let startW: Int
            let endW: Int
            if nums.count >= 2 && (token.contains("-") || token.contains("至")) {
                startW = min(nums[0], nums[1])
                endW = max(nums[0], nums[1])
            } else {
                startW = nums[0]
                endW = nums[0]
            }

            let effectiveParity: WeekParity = (startW == endW) ? .all : tokenParity
            segments.append(
                ParsedWeekSegment(
                    startWeek: startW,
                    endWeek: endW,
                    parity: effectiveParity
                )
            )
        }

        return segments
    }

    // MARK: - Private Course Block & Cell Parsing

    private struct ParsedCourseBlock {
        let courseName: String
        let teacher: String
        let location: String
        let startPeriod: Int
        let endPeriod: Int
        let weekSegments: [ParsedWeekSegment]
    }

    private static func parseCourseBlock(
        chunkHTML: String,
        defaultStartPeriod: Int,
        defaultEndPeriod: Int,
        warnings: inout [String]
    ) -> ParsedCourseBlock? {
        // Strip HTML comments
        let withoutComments = chunkHTML.replacingOccurrences(
            of: #"<!--[\s\S]*?-->"#,
            with: "",
            options: .regularExpression
        )

        // Strip leading `<br>` tags, whitespace, and `&nbsp;`
        var trimmed = withoutComments
        let leadingNoisePattern = #"^(?:\s|&nbsp;|&#160;|<br\b[^>]*\/?>)+"#
        if let regex = try? NSRegularExpression(pattern: leadingNoisePattern, options: .caseInsensitive) {
            let range = NSRange(location: 0, length: (trimmed as NSString).length)
            trimmed = regex.stringByReplacingMatches(in: trimmed, range: range, withTemplate: "")
        }

        let plainAll = cleanInlineText(stripHTMLTags(trimmed))
        guard !plainAll.isEmpty else { return nil }

        // Extract `<font title="...">...</font>` tagged metadata
        var teacher = ""
        var location = ""
        var weekPeriodRaw: String? = nil
        var explicitPeriodRaw: String? = nil

        let fontPattern = #"(?is)<font\b([^>]*)>(.*?)</font>"#
        if let regex = try? NSRegularExpression(pattern: fontPattern) {
            let ns = trimmed as NSString
            let matches = regex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            for match in matches {
                guard match.numberOfRanges >= 3 else { continue }
                let attrsRaw = ns.substring(with: match.range(at: 1))
                let innerRaw = ns.substring(with: match.range(at: 2))
                let attrs = parseHTMLAttributes(attrsRaw)
                let title = (attrs["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let value = cleanInlineText(stripHTMLTags(innerRaw))
                guard !value.isEmpty else { continue }

                switch title {
                case "老师", "教师", "任课教师":
                    if teacher.isEmpty { teacher = value }
                case "教室", "上课地点", "地点", "教学场地":
                    if location.isEmpty { location = value }
                case "周次(节次)", "周次（节次）", "周次", "上课周次":
                    if weekPeriodRaw == nil { weekPeriodRaw = value }
                case "节次", "上课节次":
                    if explicitPeriodRaw == nil { explicitPeriodRaw = value }
                default:
                    if title.contains("周次") && weekPeriodRaw == nil {
                        weekPeriodRaw = value
                    } else if (title.contains("教室") || title.contains("地点")) && location.isEmpty {
                        location = value
                    } else if (title.contains("老师") || title.contains("教师")) && teacher.isEmpty {
                        teacher = value
                    }
                }
            }
        }

        // Course name: leading text before the first `<br` or `<font`
        let courseName: String = {
            let splitPattern = #"(?i)<(?:br|font)\b"#
            if let regex = try? NSRegularExpression(pattern: splitPattern),
               let firstTag = regex.firstMatch(
                   in: trimmed,
                   range: NSRange(location: 0, length: (trimmed as NSString).length)
               ) {
                let prefix = (trimmed as NSString).substring(to: firstTag.range.location)
                return cleanInlineText(stripHTMLTags(prefix))
            }
            return plainAll
        }()

        guard !courseName.isEmpty else { return nil }
        // Guard against stray separator-only fragments
        let nonHyphenChars = courseName.trimmingCharacters(in: CharacterSet(charactersIn: "-—–_* "))
        guard !nonHyphenChars.isEmpty else { return nil }

        // Fallback if `<font title="周次(节次)">` was missing: check `<br>`-separated lines for a week pattern
        if weekPeriodRaw == nil {
            let lines = splitByBreakTags(trimmed)
                .map { cleanInlineText(stripHTMLTags($0)) }
                .filter { !$0.isEmpty }
            for line in lines.dropFirst() {
                if line.contains("周") && line.rangeOfCharacter(from: .decimalDigits) != nil {
                    weekPeriodRaw = line
                    break
                }
            }
        }

        let specResult = parseWeekAndPeriodSpec(
            weekPeriodRaw ?? "",
            explicitPeriod: explicitPeriodRaw,
            defaultStartPeriod: defaultStartPeriod,
            defaultEndPeriod: defaultEndPeriod
        )
        if weekPeriodRaw != nil && !specResult.parsedWeeksExplicitly {
            warnings.append("课程「\(courseName)」周次格式未完全识别，已按 1–16 周处理。")
        }

        return ParsedCourseBlock(
            courseName: courseName,
            teacher: teacher,
            location: location,
            startPeriod: specResult.startPeriod,
            endPeriod: specResult.endPeriod,
            weekSegments: specResult.segments
        )
    }

    private static func splitMultiCourseCell(_ html: String) -> [String] {
        // Split on `<hr>`, `<hr/>`, or 5+ consecutive hyphens (`----------`)
        let pattern = #"(?i)(?:<hr\b[^>]*\/?>|-{5,})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [html]
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return [html] }

        var parts: [String] = []
        var cursor = 0
        for match in matches {
            if match.range.location >= cursor {
                let slice = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                parts.append(slice)
            }
            cursor = match.range.location + match.range.length
        }
        if cursor <= ns.length {
            parts.append(ns.substring(from: cursor))
        }
        return parts
    }

    /// Extracts `.kbcontent` divs ONLY, explicitly ignoring `.kbcontent1` divs.
    private static func extractKBContentBlocks(from cellInnerHTML: String) -> [String] {
        let divElements = extractElementsWithAttrs(named: "div", in: cellInnerHTML)
        var kbContentDivs: [String] = []
        var sawKBContent1 = false

        for div in divElements {
            let classes = (div.attributes["class"] ?? "")
                .lowercased()
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
            if classes.contains("kbcontent") {
                kbContentDivs.append(div.innerHTML)
            } else if classes.contains("kbcontent1") {
                sawKBContent1 = true
            }
        }

        if !kbContentDivs.isEmpty {
            return kbContentDivs
        }
        if sawKBContent1 {
            // Cell only contained hidden/abbreviated `.kbcontent1`; do NOT parse it.
            return []
        }

        // Minimal fallback for stripped HTML tables without `.kbcontent` wrapper
        if cellInnerHTML.range(of: "<font", options: .caseInsensitive) != nil {
            return [cellInnerHTML]
        }
        return []
    }

    private static func parseRowDefaultPeriods(
        rowHeaderText: String,
        fallbackRowIndex: Int
    ) -> (start: Int, end: Int) {
        let normalized = normalizePunctuation(rowHeaderText)

        // Check Chinese big-period titles first (before digit patterns, which could collide with "08:00-09:40")
        let chineseBigPeriods: [(String, Int, Int)] = [
            ("第一大节", 1, 2), ("第1大节", 1, 2),
            ("第二大节", 3, 4), ("第2大节", 3, 4),
            ("第三大节", 5, 6), ("第3大节", 5, 6),
            ("第四大节", 7, 8), ("第4大节", 7, 8),
            ("第五大节", 9, 10), ("第5大节", 9, 10),
            ("第六大节", 11, 12), ("第6大节", 11, 12)
        ]
        for (label, s, e) in chineseBigPeriods where normalized.contains(label) {
            return (s, e)
        }

        // Strip clock time ranges (e.g. "08:00-09:40") before matching explicit period numbers
        let withoutClockTimes = normalized.replacingOccurrences(
            of: #"\b\d{1,2}\s*:\s*\d{2}\s*[-~]\s*\d{1,2}\s*:\s*\d{2}\b"#,
            with: " ",
            options: .regularExpression
        )

        // Look for explicit period codes like "0102", "1-2节", "03-04"
        let explicitCodePattern = #"\b(0[1-9]|1[0-2])(?:(0[1-9]|1[0-2]))+\b|\b(\d{1,2})\s*-\s*(\d{1,2})\b"#
        if let regex = try? NSRegularExpression(pattern: explicitCodePattern),
           let match = regex.firstMatch(in: withoutClockTimes, range: NSRange(location: 0, length: (withoutClockTimes as NSString).length)) {
            let matched = (withoutClockTimes as NSString).substring(with: match.range)
            if let parsed = parsePeriodRange(from: matched) {
                return parsed
            }
        }

        let start = max(1, min(11, (fallbackRowIndex - 1) * 2 + 1))
        let end = max(start, min(12, fallbackRowIndex * 2))
        return (start, end)
    }

    // MARK: - Semester Selector & Student Name Scraping

    private static func parseSemesterOptions(from html: String) -> [EduSemesterOption] {
        let selects = extractElementsWithAttrs(named: "select", in: html)
        guard let semesterSelect = selects.first(where: { el in
            let id = el.attributes["id"]?.lowercased()
            let name = el.attributes["name"]?.lowercased()
            return id == "xnxq01id" || name == "xnxq01id"
        }) else {
            return []
        }

        let options = extractElementsWithAttrs(named: "option", in: semesterSelect.innerHTML)
        var result: [EduSemesterOption] = []
        var seenIds: Set<String> = []

        for opt in options {
            let rawValue = (opt.attributes["value"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawValue.isEmpty, seenIds.insert(rawValue).inserted else { continue }
            let rawText = cleanInlineText(stripHTMLTags(opt.innerHTML))
            let isSelected = opt.attributes.keys.contains("selected")
            let label: String
            if rawText.isEmpty || rawText == rawValue {
                label = EduSyncConfig.semesterLabel(for: rawValue)
            } else {
                label = rawText
            }
            result.append(EduSemesterOption(id: rawValue, label: label, isCurrent: isSelected))
        }
        return result
    }

    private static func extractStudentName(from html: String) -> String? {
        // 1. `#Top1_divLoginName` -> e.g. `张三(202340123456)`
        let divs = extractElementsWithAttrs(named: "div", in: html)
        if let loginDiv = divs.first(where: {
            $0.attributes["id"]?.caseInsensitiveCompare("Top1_divLoginName") == .orderedSame
                || ($0.attributes["class"]?.contains("Nsb_top_menu_nc") == true)
        }) {
            let cleaned = stripParenthesizedID(from: cleanInlineText(stripHTMLTags(loginDiv.innerHTML)))
            if !cleaned.isEmpty {
                return cleaned
            }
        }

        // 2. Fallback: inline label `姓名：张三` or `学生姓名：张三`
        let pattern = #"(?:学生)?姓名\s*[：:]\s*([^\s<（(]{2,16})"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
           match.numberOfRanges >= 2 {
            let name = cleanInlineText((html as NSString).substring(with: match.range(at: 1)))
            if !name.isEmpty {
                return name
            }
        }

        return nil
    }

    private static func stripParenthesizedID(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = text.firstIndex(where: { $0 == "(" || $0 == "（" }) {
            text = String(text[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    // MARK: - HTML Element & Attribute Scanners (Balanced Tags)

    private struct HTMLElement {
        let tag: String
        let attributes: [String: String]
        let innerHTML: String
    }

    private static func containsTimetableTable(_ html: String) -> Bool {
        extractTimetableTableHTML(from: html) != nil
    }

    private static func extractTimetableTableHTML(from html: String) -> String? {
        let tables = extractElementsWithAttrs(named: "table", in: html)
        if let byId = tables.first(where: {
            guard let id = $0.attributes["id"]?.lowercased() else { return false }
            return id == "kbtable" || id == "timetable"
        }) {
            return byId.innerHTML
        }
        if let byClass = tables.first(where: { el in
            let classes = (el.attributes["class"] ?? "")
                .lowercased()
                .split(whereSeparator: \.isWhitespace)
            return classes.contains("kb_table") || classes.contains("kbtable")
        }) {
            return byClass.innerHTML
        }
        if let byContent = tables.first(where: { el in
            el.innerHTML.contains("星期一") && el.innerHTML.localizedCaseInsensitiveContains("kbcontent")
        }) {
            return byContent.innerHTML
        }
        return nil
    }

    private static func extractFormHTML(from html: String, id targetId: String) -> String? {
        let forms = extractElementsWithAttrs(named: "form", in: html)
        return forms.first(where: {
            $0.attributes["id"]?.caseInsensitiveCompare(targetId) == .orderedSame
        })?.innerHTML
    }

    private static func extractInputValues(from html: String) -> [String: String] {
        var values: [String: String] = [:]
        let pattern = #"(?is)<input\b([^>]*)\/?>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return values }
        let ns = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges >= 2 else { continue }
            let attrs = parseHTMLAttributes(ns.substring(with: match.range(at: 1)))
            if let name = attrs["name"], !name.isEmpty {
                values[name] = attrs["value"] ?? ""
            }
        }
        return values
    }

    /// Extracts occurrences of `<tagName ...>...</tagName>` using balanced open/close counting.
    /// Pass `topLevelOnly: true` for structural table rows (`<tr>`), or `false` (default) to find
    /// nested elements such as `#kbtable`, `#Top1_divLoginName`, or `.kbcontent`.
    private static func extractElementsWithAttrs(
        named tagName: String,
        in html: String,
        topLevelOnly: Bool = false
    ) -> [HTMLElement] {
        let lowerTag = tagName.lowercased()
        let pattern = #"(?is)<(\/)?"# + NSRegularExpression.escapedPattern(for: lowerTag) + #"\b([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))

        var results: [HTMLElement] = []
        var stack: [(attrs: [String: String], contentStart: Int)] = []

        for match in matches {
            let isClosing = match.range(at: 1).location != NSNotFound
            let attrRaw = match.range(at: 2).location != NSNotFound ? ns.substring(with: match.range(at: 2)) : ""
            let isSelfClosing = !isClosing && attrRaw.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("/")

            if !isClosing {
                if isSelfClosing {
                    if !topLevelOnly || stack.isEmpty {
                        results.append(HTMLElement(tag: lowerTag, attributes: parseHTMLAttributes(attrRaw), innerHTML: ""))
                    }
                    continue
                }
                let contentStart = match.range.location + match.range.length
                stack.append((parseHTMLAttributes(attrRaw), contentStart))
            } else if let opened = stack.popLast() {
                if !topLevelOnly || stack.isEmpty {
                    let innerLen = max(0, match.range.location - opened.contentStart)
                    let inner = ns.substring(with: NSRange(location: opened.contentStart, length: innerLen))
                    results.append(HTMLElement(tag: lowerTag, attributes: opened.attrs, innerHTML: inner))
                }
            }
        }

        // Handle unclosed elements gracefully (e.g. `<option value="x">label` without `</option>`)
        if results.isEmpty, let first = stack.first {
            let inner = ns.substring(from: first.contentStart)
            results.append(HTMLElement(tag: lowerTag, attributes: first.attrs, innerHTML: inner))
        }

        return results
    }

    private static func extractTagBlocks(named tagName: String, in html: String) -> [String] {
        extractElementsWithAttrs(named: tagName, in: html, topLevelOnly: true).map(\.innerHTML)
    }

    /// Extracts direct `<th>` and `<td>` cells of a `<tr>` in document order.
    private static func extractRowCells(from rowHTML: String) -> [HTMLElement] {
        let pattern = #"(?is)<(\/)?(td|th)\b([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = rowHTML as NSString
        let matches = regex.matches(in: rowHTML, range: NSRange(location: 0, length: ns.length))

        var cells: [HTMLElement] = []
        var stack: [(tag: String, attrs: [String: String], contentStart: Int)] = []

        for match in matches {
            let isClosing = match.range(at: 1).location != NSNotFound
            let tag = ns.substring(with: match.range(at: 2)).lowercased()
            let attrRaw = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : ""
            if !isClosing {
                let start = match.range.location + match.range.length
                stack.append((tag, parseHTMLAttributes(attrRaw), start))
            } else if let opened = stack.popLast() {
                if stack.isEmpty {
                    let innerLen = max(0, match.range.location - opened.contentStart)
                    let inner = ns.substring(with: NSRange(location: opened.contentStart, length: innerLen))
                    cells.append(HTMLElement(tag: opened.tag, attributes: opened.attrs, innerHTML: inner))
                }
            }
        }
        return cells
    }

    private static func parseHTMLAttributes(_ raw: String) -> [String: String] {
        var attrs: [String: String] = [:]
        // Matches: name="val", name='val', name=val, or boolean attribute name
        let pattern = #"([a-zA-Z_:][a-zA-Z0-9_.:-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`\/]+)))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return attrs }
        let ns = raw as NSString
        for match in regex.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            let value: String
            if match.range(at: 2).location != NSNotFound {
                value = decodeHTMLEntities(ns.substring(with: match.range(at: 2)))
            } else if match.range(at: 3).location != NSNotFound {
                value = decodeHTMLEntities(ns.substring(with: match.range(at: 3)))
            } else if match.range(at: 4).location != NSNotFound {
                value = decodeHTMLEntities(ns.substring(with: match.range(at: 4)))
            } else {
                value = ""
            }
            attrs[key] = value
        }
        return attrs
    }

    // MARK: - CIMS.init({...}) JS Object Extraction

    private static func extractCIMSInitObjectLiteral(from html: String) -> String? {
        guard let initRange = html.range(of: #"CIMS\s*\.\s*init\s*\("#, options: .regularExpression) else {
            return nil
        }
        var idx = initRange.upperBound
        while idx < html.endIndex && html[idx].isWhitespace {
            idx = html.index(after: idx)
        }
        guard idx < html.endIndex, html[idx] == "{" else { return nil }

        let startIdx = idx
        var depth = 0
        var inSingleQuote = false
        var inDoubleQuote = false
        var escaped = false

        while idx < html.endIndex {
            let ch = html[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" && (inSingleQuote || inDoubleQuote) {
                escaped = true
            } else if inSingleQuote {
                if ch == "'" { inSingleQuote = false }
            } else if inDoubleQuote {
                if ch == "\"" { inDoubleQuote = false }
            } else {
                if ch == "'" {
                    inSingleQuote = true
                } else if ch == "\"" {
                    inDoubleQuote = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[startIdx...idx])
                    }
                }
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    /// Parses string fields from a JSON or JS object literal (`{ 'host': 'https:\/\/...', "sig_request": "..." }`).
    private static func parseJSObjectStringFields(from literal: String) -> [String: String] {
        // Fast path: valid JSON object (handles `\/` unescaping natively)
        if let data = literal.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var map: [String: String] = [:]
            for (k, v) in obj {
                if let s = v as? String {
                    map[k] = s
                } else if let n = v as? NSNumber {
                    map[k] = n.stringValue
                }
            }
            if !map.isEmpty {
                return map
            }
        }

        // General JS object literal key: 'value' / "value" fallback
        var map: [String: String] = [:]
        let pattern = #"(?:["']([A-Za-z0-9_$-]+)["']|\b([A-Za-z0-9_$-]+)\b)\s*:\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return map }
        let ns = literal as NSString
        for match in regex.matches(in: literal, range: NSRange(location: 0, length: ns.length)) {
            let key: String
            if match.range(at: 1).location != NSNotFound {
                key = ns.substring(with: match.range(at: 1))
            } else if match.range(at: 2).location != NSNotFound {
                key = ns.substring(with: match.range(at: 2))
            } else {
                continue
            }

            let rawVal: String
            if match.range(at: 3).location != NSNotFound {
                rawVal = ns.substring(with: match.range(at: 3))
            } else if match.range(at: 4).location != NSNotFound {
                rawVal = ns.substring(with: match.range(at: 4))
            } else {
                continue
            }
            map[key] = unescapeJSString(rawVal)
        }
        return map
    }

    private static func unescapeJSString(_ raw: String) -> String {
        var result = ""
        result.reserveCapacity(raw.count)
        var idx = raw.startIndex
        while idx < raw.endIndex {
            let ch = raw[idx]
            if ch == "\\", raw.index(after: idx) < raw.endIndex {
                let nextIdx = raw.index(after: idx)
                let next = raw[nextIdx]
                switch next {
                case "/": result.append("/")
                case "\"": result.append("\"")
                case "'": result.append("'")
                case "\\": result.append("\\")
                case "n": result.append("\n")
                case "r": result.append("\r")
                case "t": result.append("\t")
                default: result.append(next)
                }
                idx = raw.index(after: nextIdx)
            } else {
                result.append(ch)
                idx = raw.index(after: idx)
            }
        }
        return result
    }

    private static func matchJSLocationTarget(in script: String) -> String? {
        let patterns = [
            #"(?:window\.|top\.|self\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]"#,
            #"(?:window\.|top\.|self\.)?location\.replace\(\s*['"]([^'"]+)['"]\s*\)"#
        ]
        let ns = script as NSString
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: script, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                return ns.substring(with: match.range(at: 1))
            }
        }
        return nil
    }

    private static func resolveURL(_ raw: String, relativeTo baseURL: URL?) -> URL? {
        guard !raw.isEmpty else { return nil }
        if let baseURL {
            return URL(string: raw, relativeTo: baseURL)?.absoluteURL
        }
        return URL(string: raw)
    }

    // MARK: - Text & Entity Helpers

    private static func splitByBreakTags(_ html: String) -> [String] {
        let pattern = #"(?i)<br\b[^>]*\/?>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [html] }
        let ns = html as NSString
        let replaced = regex.stringByReplacingMatches(
            in: html,
            range: NSRange(location: 0, length: ns.length),
            withTemplate: "\n"
        )
        return replaced.split(separator: "\n").map(String.init)
    }

    private static func stripHTMLTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    }

    private static func cleanInlineText(_ raw: String) -> String {
        decodeHTMLEntities(raw)
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        var out = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#160;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")

        // Numeric entities &#1234; / &#x1A2B;
        if out.contains("&#"),
           let regex = try? NSRegularExpression(pattern: #"&#(?:x([0-9a-fA-F]+)|(\d+));"#) {
            let ns = out as NSString
            let matches = regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed()
            var mutable = out
            for match in matches {
                var scalarVal: UInt32? = nil
                if match.range(at: 1).location != NSNotFound {
                    scalarVal = UInt32(ns.substring(with: match.range(at: 1)), radix: 16)
                } else if match.range(at: 2).location != NSNotFound {
                    scalarVal = UInt32(ns.substring(with: match.range(at: 2)), radix: 10)
                }
                if let val = scalarVal, let scalar = UnicodeScalar(val),
                   let swiftRange = Range(match.range, in: mutable) {
                    mutable.replaceSubrange(swiftRange, with: String(Character(scalar)))
                }
            }
            out = mutable
        }

        return out
    }

    private static func normalizePunctuation(_ text: String) -> String {
        text
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: "【", with: "[")
            .replacingOccurrences(of: "】", with: "]")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "；", with: ";")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
    }

    private static func extractIntegers(from text: String) -> [Int] {
        guard let regex = try? NSRegularExpression(pattern: #"\d+"#) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { Int(ns.substring(with: $0.range)) }
    }
}
