import Foundation

/// Non-secret educational portal sync preferences stored in `store.json` inside `ScheduleSettings`.
/// NEVER stores student credentials (which belong strictly in macOS Keychain).
public struct EduSyncConfig: Codable, Equatable, Sendable {
    public static let defaultPortalURLString = "http://jwxt.hunau.edu.cn/jsxsd/"

    public var portalURLString: String
    /// 强智学期代码 `YYYY-YYYY-T`（如 `2026-2027-1`），空字符串表示自动获取教务系统当前默认学期。
    public var semesterTerm: String
    public var lastSyncedAt: Date?

    public init(
        portalURLString: String = EduSyncConfig.defaultPortalURLString,
        semesterTerm: String = "",
        lastSyncedAt: Date? = nil
    ) {
        let trimmedPortal = portalURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        self.portalURLString = trimmedPortal.isEmpty ? Self.defaultPortalURLString : trimmedPortal
        self.semesterTerm = semesterTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastSyncedAt = lastSyncedAt
    }

    enum CodingKeys: String, CodingKey {
        case portalURLString
        case semesterTerm
        case lastSyncedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawPortal = try container.decodeIfPresent(String.self, forKey: .portalURLString)
            ?? Self.defaultPortalURLString
        let semesterTerm = try container.decodeIfPresent(String.self, forKey: .semesterTerm) ?? ""
        let lastSyncedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncedAt)
        self.init(
            portalURLString: rawPortal,
            semesterTerm: semesterTerm,
            lastSyncedAt: lastSyncedAt
        )
    }

    /// Generates suggested HUNAU 强智 semester options (`YYYY-YYYY-1` Fall / `YYYY-YYYY-2` Spring)
    /// centered around `reference`, ordered newest-first with the active term flagged `isCurrent = true`.
    public static func suggestedSemesterTerms(
        reference: Date = Date(),
        calendar: Calendar = .current
    ) -> [EduSemesterOption] {
        let year = calendar.component(.year, from: reference)
        let month = calendar.component(.month, from: reference)

        // HUNAU academic year: Fall (term 1) = Aug..Jan, Spring (term 2) = Feb..Jul
        let currentStartYear: Int
        let currentTerm: Int
        if month >= 8 {
            currentStartYear = year
            currentTerm = 1
        } else if month == 1 {
            currentStartYear = year - 1
            currentTerm = 1
        } else {
            currentStartYear = year - 1
            currentTerm = 2
        }

        // Compute ordered list: 1 upcoming term, current term, and 4 past terms (6 total)
        var pairs: [(startYear: Int, term: Int)] = []
        let nextPair: (Int, Int) = currentTerm == 1
            ? (currentStartYear, 2)
            : (currentStartYear + 1, 1)
        pairs.append(nextPair)
        pairs.append((currentStartYear, currentTerm))

        var cursorYear = currentStartYear
        var cursorTerm = currentTerm
        for _ in 0..<4 {
            if cursorTerm == 2 {
                cursorTerm = 1
            } else {
                cursorYear -= 1
                cursorTerm = 2
            }
            pairs.append((cursorYear, cursorTerm))
        }

        return pairs.map { pair in
            let id = "\(pair.startYear)-\(pair.startYear + 1)-\(pair.term)"
            let isCurrent = (pair.startYear == currentStartYear && pair.term == currentTerm)
            return EduSemesterOption(
                id: id,
                label: Self.semesterLabel(for: id),
                isCurrent: isCurrent
            )
        }
    }

    /// Formats a 强智 semester code (`2026-2027-1`) into a readable Chinese label.
    public static func semesterLabel(for termId: String) -> String {
        let trimmed = termId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "当前学期（自动）" }
        let parts = trimmed.split(separator: "-")
        if parts.count == 3, let termNum = Int(parts[2]) {
            let season = termNum == 1 ? "秋" : (termNum == 2 ? "春" : "第\(termNum)学期")
            if termNum == 1 || termNum == 2 {
                return "\(parts[0])-\(parts[1]) 第\(termNum)学期（\(season)）"
            }
            return "\(parts[0])-\(parts[1]) 第\(termNum)学期"
        }
        return trimmed
    }
}

/// Ephemeral in-memory credentials for HUNAU SSO/Edu login.
/// Intentionally NOT `Codable` so credentials can never be serialized into `store.json` or backups.
public struct EduCredentials: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public var studentId: String
    public var password: String

    public init(studentId: String, password: String) {
        self.studentId = studentId
        self.password = password
    }

    public var description: String {
        "EduCredentials(studentId: <redacted>, password: <redacted>)"
    }

    public var debugDescription: String {
        description
    }
}

/// Manual graphical CAPTCHA challenge surfaced to the user when the portal requests verification.
public struct EduCaptchaChallenge: Equatable, Sendable {
    public let imageData: Data
    public let prompt: String

    public init(imageData: Data, prompt: String = "请输入图形验证码") {
        self.imageData = imageData
        self.prompt = prompt
    }
}

/// Selectable semester option (`xnxq01id`) from 强智教务 or local suggestion.
public struct EduSemesterOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let isCurrent: Bool

    public init(id: String, label: String, isCurrent: Bool = false) {
        self.id = id
        self.label = label
        self.isCurrent = isCurrent
    }
}

/// Parsed timetable sync payload ready for preview and import into `HomeworkStore`.
public struct EduTimetableResult: Equatable, Sendable {
    public let entries: [ScheduleEntry]
    public let semesterTerm: String
    public let semesterLabel: String
    public let studentName: String?
    public let availableSemesters: [EduSemesterOption]
    public let warnings: [String]
    public let fetchedAt: Date

    public init(
        entries: [ScheduleEntry],
        semesterTerm: String,
        semesterLabel: String,
        studentName: String? = nil,
        availableSemesters: [EduSemesterOption] = [],
        warnings: [String] = [],
        fetchedAt: Date = Date()
    ) {
        self.entries = entries
        self.semesterTerm = semesterTerm
        self.semesterLabel = semesterLabel
        self.studentName = studentName
        self.availableSemesters = availableSemesters
        self.warnings = warnings
        self.fetchedAt = fetchedAt
    }
}

/// Structured errors for HUNAU educational portal authentication and timetable parsing.
public enum EduSyncError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case emptyCredentials
    case captchaRequired(EduCaptchaChallenge)
    case invalidCredentials(String)
    case campusNetworkRequired(String)
    case unsupportedAuthChallenge(String)
    case sessionExpired
    case httpError(statusCode: Int, message: String)
    case cryptoError(String)
    case parseError(String)
    case emptyTimetable(semester: String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "教务系统地址不能为空，请填写有效的 http:// 或 https:// 地址。"
            }
            return "教务系统地址无效（\(trimmed)），请填写以 http:// 或 https:// 开头的完整地址。"
        case .emptyCredentials:
            return "请输入学号和密码后再同步课表。"
        case let .captchaRequired(challenge):
            return challenge.prompt.isEmpty ? "需要输入图形验证码后继续登录。" : challenge.prompt
        case let .invalidCredentials(detail):
            return detail.isEmpty ? "学号或密码错误，请核对后重试。" : detail
        case let .campusNetworkRequired(detail):
            return detail.isEmpty
                ? "无法连接教务系统服务器，请检查网络连接或校园网环境后重试。"
                : detail
        case let .unsupportedAuthChallenge(detail):
            return detail.isEmpty
                ? "当前账号触发了暂不支持的验证方式（如多因素认证或滑块验证），建议改用 .ics 课表导入。"
                : detail
        case .sessionExpired:
            return "教务系统登录会话已失效，请重新验证登录。"
        case let .httpError(statusCode, message):
            let clean = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if statusCode > 0 {
                return clean.isEmpty
                    ? "教务系统返回异常状态（HTTP \(statusCode)），请稍后重试。"
                    : "教务系统返回错误（\(statusCode)）：\(clean)"
            }
            return clean.isEmpty ? "教务系统返回异常响应，请稍后重试。" : clean
        case let .cryptoError(detail):
            return detail.isEmpty ? "密码加密过程失败，请重试。" : "密码加密失败：\(detail)"
        case let .parseError(detail):
            return detail.isEmpty ? "无法解析教务系统返回的页面数据，请稍后重试或改用 .ics 导入。" : "页面解析失败：\(detail)"
        case let .emptyTimetable(semester):
            let label = semester.trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty {
                return "当前学期暂无可同步的课程记录，可尝试切换其他学期。"
            }
            return "学期「\(label)」暂无可同步的课程记录，可尝试切换其他学期。"
        case let .networkError(detail):
            return detail.isEmpty ? "网络连接异常，请检查网络后重试。" : "网络请求失败：\(detail)"
        }
    }
}
