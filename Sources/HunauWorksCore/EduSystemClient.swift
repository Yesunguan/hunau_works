import Foundation

// MARK: - HTTP Session Abstraction

/// Value-type HTTP response returned by `EduHTTPSession`.
public struct EduHTTPResponse: Equatable, Sendable {
    public let url: URL
    public let statusCode: Int
    public let headers: [String: String]
    public let data: Data

    public init(
        url: URL,
        statusCode: Int,
        headers: [String: String] = [:],
        data: Data
    ) {
        self.url = url
        self.statusCode = statusCode
        self.headers = headers
        self.data = data
    }

    public func headerValue(for name: String) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.key.lowercased() == lower }?.value
    }

    /// Decodes response bytes as UTF-8, falling back to GB18030 for legacy Chinese portal pages.
    public var utf8String: String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gbkEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        return String(data: data, encoding: gbkEncoding) ?? String(decoding: data, as: UTF8.self)
    }
}

/// Abstract ephemeral HTTP transport with cookie management, enabling offline unit tests via mocks.
public protocol EduHTTPSession: Sendable {
    func send(_ request: URLRequest, followRedirects: Bool) async throws -> EduHTTPResponse
    func cookies(for url: URL) async -> [HTTPCookie]
    func resetCookies() async
}

/// Ephemeral `URLSession`-backed HTTP session with a dedicated isolated `HTTPCookieStorage`.
/// - Never shares cookies with Safari or `HTTPCookieStorage.shared`.
/// - Never writes caches or cookies to disk (`URLSessionConfiguration.ephemeral`).
/// - Never disables TLS verification.
/// - Preserves sticky cookies (`SERVERID`, `JSESSIONID`) across HTTPS -> HTTP redirects.
public final class EphemeralEduHTTPSession: EduHTTPSession, @unchecked Sendable {
    private static let defaultUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let maxRedirects = 12

    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    private let redirectDelegate: RedirectBlockerDelegate

    public init(timeoutSeconds: TimeInterval = 25) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds + 20
        config.httpCookieAcceptPolicy = .always
        // Manage cookies explicitly per hop in our isolated ephemeral storage so HTTPS -> HTTP
        // redirects preserve sticky cookies (`SERVERID`, `JSESSIONID`) deterministically.
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        // `URLSessionConfiguration.ephemeral` allocates a private in-memory `HTTPCookieStorage`
        // distinct from `HTTPCookieStorage.shared`.
        let isolatedStorage: HTTPCookieStorage
        if let ephemeralStorage = config.httpCookieStorage, ephemeralStorage !== HTTPCookieStorage.shared {
            isolatedStorage = ephemeralStorage
        } else {
            let fallback = HTTPCookieStorage.sharedCookieStorage(
                forGroupContainerIdentifier: "hunau.works.ephemeral.\(UUID().uuidString)"
            )
            config.httpCookieStorage = fallback
            isolatedStorage = fallback
        }

        let delegate = RedirectBlockerDelegate()
        self.cookieStorage = isolatedStorage
        self.redirectDelegate = delegate
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    public func send(_ request: URLRequest, followRedirects: Bool) async throws -> EduHTTPResponse {
        var currentRequest = request
        var redirectCount = 0

        while true {
            try Task.checkCancellation()

            if currentRequest.value(forHTTPHeaderField: "User-Agent") == nil {
                currentRequest.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
            }

            if let targetURL = currentRequest.url {
                let matchingCookies = cookieStorage.cookies(for: targetURL) ?? []
                if !matchingCookies.isEmpty {
                    let cookieHeaders = HTTPCookie.requestHeaderFields(with: matchingCookies)
                    for (headerKey, headerVal) in cookieHeaders {
                        currentRequest.setValue(headerVal, forHTTPHeaderField: headerKey)
                    }
                } else {
                    currentRequest.setValue(nil, forHTTPHeaderField: "Cookie")
                }
            }

            let (data, rawResponse) = try await session.data(for: currentRequest)
            guard let http = rawResponse as? HTTPURLResponse else {
                throw EduSyncError.networkError("服务器响应格式无效")
            }

            let responseURL = http.url ?? currentRequest.url ?? URL(string: "about:blank")!
            let stringHeaders = Self.extractStringHeaders(from: http)

            // Store all Set-Cookie headers from this hop (including 302 responses!)
            let parsedCookies = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: responseURL)
            if !parsedCookies.isEmpty {
                cookieStorage.setCookies(parsedCookies, for: responseURL, mainDocumentURL: responseURL)
            }

            let response = EduHTTPResponse(
                url: responseURL,
                statusCode: http.statusCode,
                headers: stringHeaders,
                data: data
            )

            guard followRedirects,
                  Self.isRedirectStatus(http.statusCode),
                  let location = response.headerValue(for: "Location"),
                  !location.isEmpty,
                  let nextURL = URL(string: location, relativeTo: responseURL)?.absoluteURL else {
                return response
            }

            redirectCount += 1
            if redirectCount > Self.maxRedirects {
                throw EduSyncError.networkError("重定向次数过多（超过 \(Self.maxRedirects) 次），请检查教务地址是否正确。")
            }

            var nextRequest = URLRequest(url: nextURL)
            nextRequest.timeoutInterval = currentRequest.timeoutInterval
            if let ua = currentRequest.value(forHTTPHeaderField: "User-Agent") {
                nextRequest.setValue(ua, forHTTPHeaderField: "User-Agent")
            }
            if let accept = currentRequest.value(forHTTPHeaderField: "Accept") {
                nextRequest.setValue(accept, forHTTPHeaderField: "Accept")
            }

            // RFC 7231: 301/302/303 convert POST to GET and drop body; 307/308 preserve method & body.
            if http.statusCode == 307 || http.statusCode == 308 {
                nextRequest.httpMethod = currentRequest.httpMethod
                nextRequest.httpBody = currentRequest.httpBody
                if let ct = currentRequest.value(forHTTPHeaderField: "Content-Type") {
                    nextRequest.setValue(ct, forHTTPHeaderField: "Content-Type")
                }
            } else {
                nextRequest.httpMethod = "GET"
            }

            currentRequest = nextRequest
        }
    }

    public func cookies(for url: URL) async -> [HTTPCookie] {
        cookieStorage.cookies(for: url) ?? []
    }

    public func resetCookies() async {
        for cookie in cookieStorage.cookies ?? [] {
            cookieStorage.deleteCookie(cookie)
        }
    }

    private static func isRedirectStatus(_ code: Int) -> Bool {
        code == 301 || code == 302 || code == 303 || code == 307 || code == 308
    }

    private static func extractStringHeaders(from response: HTTPURLResponse) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            out[String(describing: k)] = String(describing: v)
        }
        return out
    }
}

private final class RedirectBlockerDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

// MARK: - HUNAU EduSystemClient

/// Stateful actor managing the ephemeral HUNAU SSO (Apereo CAS + Trusfort CIMS 2.x) -> 强智 `/jsxsd`
/// login flow, manual CAPTCHA challenge/refresh/retry, and semester timetable switching.
public actor EduSystemClient {
    private struct PortalEndpoints: Equatable {
        let normalizedPortalKey: String
        let serviceURLString: String
        let serviceURL: URL
        let jsxsdRootURL: URL
        let timetableURL: URL
    }

    private struct PendingAuthState {
        let portalKey: String
        let endpoints: PortalEndpoints
        let serviceURLString: String
        let casPageURL: URL
        let casConfig: CIMSLoginPageConfig?
        var captchaUUID: String?
        let isDirectQiangzhi: Bool
        let directLoginActionURL: URL?
        let directCaptchaURL: URL?
    }

    private let session: any EduHTTPSession
    private var pendingAuth: PendingAuthState?
    private var activePortalKey: String?
    private var activeTimetableURL: URL?

    public init(session: any EduHTTPSession = EphemeralEduHTTPSession()) {
        self.session = session
    }

    /// Authenticates against HUNAU SSO (CIMS/CAS -> 强智 `/jsxsd`) or a custom direct 强智 portal
    /// and fetches the requested semester timetable.
    ///
    /// - Note: Retains the ephemeral session + CAPTCHA UUID when `.captchaRequired` is thrown so
    ///   re-calling `syncTimetable(config:credentials:captchaCode:)` with user-entered digits
    ///   completes authentication on the same session without bypassing CAPTCHA gates.
    public func syncTimetable(
        config: EduSyncConfig,
        credentials: EduCredentials,
        captchaCode: String? = nil
    ) async throws -> EduTimetableResult {
        let endpoints = try Self.resolvePortalEndpoints(from: config.portalURLString)

        let studentId = credentials.studentId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !studentId.isEmpty, !credentials.password.isEmpty else {
            throw EduSyncError.emptyCredentials
        }

        let trimmedCaptcha = captchaCode?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCaptchaAttempt = trimmedCaptcha.map { !$0.isEmpty } ?? false

        // Resume existing ephemeral session if retrying after a CAPTCHA challenge on the same portal
        if hasCaptchaAttempt,
           let pending = pendingAuth,
           pending.portalKey == endpoints.normalizedPortalKey {
            if pending.isDirectQiangzhi {
                try await completeDirectQiangzhiLogin(
                    pending: pending,
                    studentId: studentId,
                    password: credentials.password,
                    captchaCode: trimmedCaptcha
                )
            } else {
                try await completeCIMSLogin(
                    pending: pending,
                    studentId: studentId,
                    password: credentials.password,
                    captchaCode: trimmedCaptcha
                )
            }

            pendingAuth = nil
            activePortalKey = endpoints.normalizedPortalKey
            activeTimetableURL = endpoints.timetableURL
            return try await fetchTimetableFromSession(
                timetableURL: endpoints.timetableURL,
                semesterTerm: config.semesterTerm
            )
        }

        // Fresh login: clear prior ephemeral cookies & pending auth state
        pendingAuth = nil
        activePortalKey = nil
        activeTimetableURL = nil
        await session.resetCookies()

        // Step 1: Enter portal (`GET http://jwxt.hunau.edu.cn/jsxsd/`) to acquire sticky cookies
        // (`SERVERID`, `JSESSIONID`) and discover CAS/CIMS entry (or direct 强智 login).
        let entryResult = try await establishAuthEntry(endpoints: endpoints)

        switch entryResult {
        case let .alreadyAuthenticated(timetableHTML):
            activePortalKey = endpoints.normalizedPortalKey
            activeTimetableURL = endpoints.timetableURL
            let parsed = try EduTimetableParser.parseQiangzhiTimetableHTML(
                timetableHTML,
                requestedSemester: config.semesterTerm
            )
            if parsed.entries.isEmpty {
                throw EduSyncError.emptyTimetable(
                    semester: parsed.semesterTerm.isEmpty ? config.semesterTerm : parsed.semesterTerm
                )
            }
            return parsed

        case let .cims(state):
            pendingAuth = state
            try await completeCIMSLogin(
                pending: state,
                studentId: studentId,
                password: credentials.password,
                captchaCode: nil
            )
            pendingAuth = nil
            activePortalKey = endpoints.normalizedPortalKey
            activeTimetableURL = endpoints.timetableURL
            return try await fetchTimetableFromSession(
                timetableURL: endpoints.timetableURL,
                semesterTerm: config.semesterTerm
            )

        case let .directQiangzhi(state):
            pendingAuth = state
            try await completeDirectQiangzhiLogin(
                pending: state,
                studentId: studentId,
                password: credentials.password,
                captchaCode: nil
            )
            pendingAuth = nil
            activePortalKey = endpoints.normalizedPortalKey
            activeTimetableURL = endpoints.timetableURL
            return try await fetchTimetableFromSession(
                timetableURL: endpoints.timetableURL,
                semesterTerm: config.semesterTerm
            )
        }
    }

    /// Fetches a fresh CAPTCHA image on the current ephemeral session (updating stored `uuid`).
    public func refreshCaptcha(config: EduSyncConfig) async throws -> EduCaptchaChallenge {
        let endpoints = try Self.resolvePortalEndpoints(from: config.portalURLString)

        if pendingAuth == nil || pendingAuth?.portalKey != endpoints.normalizedPortalKey {
            await session.resetCookies()
            let entry = try await establishAuthEntry(endpoints: endpoints)
            switch entry {
            case let .cims(state):
                pendingAuth = state
            case let .directQiangzhi(state):
                pendingAuth = state
            case .alreadyAuthenticated:
                throw EduSyncError.sessionExpired
            }
        }

        guard var pending = pendingAuth else {
            throw EduSyncError.sessionExpired
        }

        if pending.isDirectQiangzhi {
            guard let baseCaptchaURL = pending.directCaptchaURL else {
                throw EduSyncError.parseError("无法获取教务验证码地址。")
            }
            let imageData = try await fetchDirectCaptchaImage(baseURL: baseCaptchaURL)
            return EduCaptchaChallenge(imageData: imageData, prompt: "请输入图形验证码")
        }

        guard let casConfig = pending.casConfig else {
            throw EduSyncError.sessionExpired
        }
        let (uuid, challenge) = try await fetchCIMSCaptcha(
            cimsHost: casConfig.cimsHost,
            referer: pending.casPageURL.absoluteString,
            prompt: "请输入图形验证码"
        )
        pending.captchaUUID = uuid
        pendingAuth = pending
        return challenge
    }

    /// Switches to another semester (`YYYY-YYYY-T`) on the active authenticated session without re-logging in.
    public func fetchSemesterTimetable(
        config: EduSyncConfig,
        semesterTerm: String
    ) async throws -> EduTimetableResult {
        let endpoints = try Self.resolvePortalEndpoints(from: config.portalURLString)
        let targetURL = (activePortalKey == endpoints.normalizedPortalKey ? activeTimetableURL : nil)
            ?? endpoints.timetableURL
        return try await fetchTimetableFromSession(
            timetableURL: targetURL,
            semesterTerm: semesterTerm
        )
    }

    /// Clears all ephemeral cookies and pending login/CAPTCHA state.
    public func resetSession() async {
        pendingAuth = nil
        activePortalKey = nil
        activeTimetableURL = nil
        await session.resetCookies()
    }

    // MARK: - Step 1: Portal Entry Discovery

    private enum AuthEntryOutcome {
        case alreadyAuthenticated(String)
        case cims(PendingAuthState)
        case directQiangzhi(PendingAuthState)
    }

    private func establishAuthEntry(endpoints: PortalEndpoints) async throws -> AuthEntryOutcome {
        let portalResponse = try await performGET(
            url: endpoints.serviceURL,
            accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        )
        try Self.ensureSuccessHTTP(portalResponse)

        if Self.isWebVPNURL(portalResponse.url) {
            throw EduSyncError.campusNetworkRequired(
                "当前地址触发了 WebVPN 跳转，请使用默认教务地址 \(EduSyncConfig.defaultPortalURLString) 或检查网络连接。"
            )
        }

        var authResponse = portalResponse
        var authHTML = portalResponse.utf8String

        // Follow up to 3 top-level JS redirects (e.g. `/jsxsd/` -> `https://sso.hunau.edu.cn/cas/login?service=...`)
        for _ in 0..<3 {
            if let jsRedirectURL = EduTimetableParser.extractTopLevelJSRedirectURL(
                from: authHTML,
                baseURL: authResponse.url
            ) {
                if Self.isWebVPNURL(jsRedirectURL) {
                    throw EduSyncError.campusNetworkRequired(
                        "当前地址触发了 WebVPN 跳转，请使用默认教务地址 \(EduSyncConfig.defaultPortalURLString) 或检查网络连接。"
                    )
                }
                authResponse = try await performGET(
                    url: jsRedirectURL,
                    accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
                )
                try Self.ensureSuccessHTTP(authResponse)
                authHTML = authResponse.utf8String
            } else {
                break
            }
        }

        // Already on timetable page?
        if authHTML.contains("id=\"kbtable\"") || authHTML.contains("id='kbtable'") {
            return .alreadyAuthenticated(authHTML)
        }

        // Primary HUNAU SSO: Apereo CAS + Trusfort CIMS 2.x
        let lowerHTML = authHTML.lowercased()
        if lowerHTML.contains("cims.init") || lowerHTML.contains("cims_form") {
            let casConfig = try EduTimetableParser.parseCIMSLoginPage(
                html: authHTML,
                pageURL: authResponse.url
            )
            let logicalServiceURL = Self.extractLogicalServiceURL(
                fromCASURL: authResponse.url,
                fallback: endpoints.serviceURLString
            )

            // Step 2: GET policy check (`getqrcode`)
            try await verifyCIMSPolicy(
                casConfig: casConfig,
                serviceURL: logicalServiceURL,
                referer: authResponse.url.absoluteString
            )

            return .cims(
                PendingAuthState(
                    portalKey: endpoints.normalizedPortalKey,
                    endpoints: endpoints,
                    serviceURLString: logicalServiceURL,
                    casPageURL: authResponse.url,
                    casConfig: casConfig,
                    captchaUUID: nil,
                    isDirectQiangzhi: false,
                    directLoginActionURL: nil,
                    directCaptchaURL: nil
                )
            )
        }

        // Optional fallback: Direct 强智 `/jsxsd/xk/LoginToXk` login page (for custom non-SSO portals)
        if lowerHTML.contains("logintoxk") || lowerHTML.contains("useraccount") || lowerHTML.contains("encoded") {
            let actionURL = endpoints.jsxsdRootURL.appendingPathComponent("xk/LoginToXk")
            let captchaURL = endpoints.jsxsdRootURL.appendingPathComponent("verifycode.servlet")
            return .directQiangzhi(
                PendingAuthState(
                    portalKey: endpoints.normalizedPortalKey,
                    endpoints: endpoints,
                    serviceURLString: endpoints.serviceURLString,
                    casPageURL: authResponse.url,
                    casConfig: nil,
                    captchaUUID: nil,
                    isDirectQiangzhi: true,
                    directLoginActionURL: actionURL,
                    directCaptchaURL: captchaURL
                )
            )
        }

        throw EduSyncError.parseError("未能识别教务登录页面结构，请检查教务系统地址是否为湖南农业大学教务系统。")
    }

    // MARK: - Steps 2-5: CIMS / CAS Auth Flow

    private func verifyCIMSPolicy(
        casConfig: CIMSLoginPageConfig,
        serviceURL: String,
        referer: String
    ) async throws {
        let query = Self.encodeFormPairs([
            ("type", "0"),
            ("sign", casConfig.cimsSig),
            ("urlCode", serviceURL)
        ])
        guard let url = URL(string: "\(casConfig.cimsHost)/api/verify/getqrcode?\(query)") else {
            throw EduSyncError.invalidURL(casConfig.cimsHost)
        }

        let response = try await performGET(
            url: url,
            accept: "application/json, text/plain, */*",
            referer: referer,
            isAjax: true
        )
        try Self.ensureSuccessHTTP(response)

        let decoded: CIMSQRCodeResponse
        do {
            decoded = try JSONDecoder().decode(CIMSQRCodeResponse.self, from: response.data)
        } catch {
            throw EduSyncError.parseError("解析统一身份认证策略响应（getqrcode）失败。")
        }

        guard decoded.status.stringValue == "1000" else {
            throw Self.mapCIMSNonSuccessStatus(decoded.status.stringValue, message: decoded.msg)
        }

        if decoded.policy == "2" {
            throw EduSyncError.unsupportedAuthChallenge(
                "统一身份认证开启了多因素认证（MFA），暂不支持纯账号密码自动同步，请改用 .ics 课表导入。"
            )
        }

        if let authtypes = decoded.authtypes, !authtypes.isEmpty {
            let allowed = authtypes
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if !allowed.contains("8") {
                throw EduSyncError.unsupportedAuthChallenge(
                    "当前统一身份认证策略未开放密码登录（authtypes=\(authtypes)），请改用 .ics 课表导入。"
                )
            }
        }
    }

    private func completeCIMSLogin(
        pending: PendingAuthState,
        studentId: String,
        password: String,
        captchaCode: String?
    ) async throws {
        guard let casConfig = pending.casConfig else {
            throw EduSyncError.sessionExpired
        }

        let referer = pending.casPageURL.absoluteString

        // Step 3: POST challenge & RSA public key (`othertype`)
        guard let otherTypeURL = URL(string: "\(casConfig.cimsHost)/api/verify/othertype") else {
            throw EduSyncError.invalidURL(casConfig.cimsHost)
        }
        let otherTypeBody = Self.encodeFormPairs([
            ("sign", casConfig.cimsSig),
            ("username", studentId),
            ("type", "8"),
            ("appUrl", pending.serviceURLString)
        ])
        let otherTypeResp = try await performFormPOST(
            url: otherTypeURL,
            encodedBody: otherTypeBody,
            accept: "application/json, text/plain, */*",
            referer: referer,
            isAjax: true,
            followRedirects: true
        )
        try Self.ensureSuccessHTTP(otherTypeResp)

        let challenge: CIMSOtherTypeResponse
        do {
            challenge = try JSONDecoder().decode(CIMSOtherTypeResponse.self, from: otherTypeResp.data)
        } catch {
            throw EduSyncError.parseError("解析认证公钥响应（othertype）失败。")
        }

        guard challenge.status.stringValue == "1000" else {
            throw Self.mapCIMSNonSuccessStatus(challenge.status.stringValue, message: challenge.msg)
        }

        guard let body = challenge.responseBody else {
            throw EduSyncError.parseError("认证服务未返回加密挑战内容（response_body 为空）。")
        }

        if let encryptor = body.encryptor?.uppercased(), encryptor == "NATIONAL" {
            throw EduSyncError.unsupportedAuthChallenge(
                "统一身份认证要求国密（SM2）加密方式，暂不支持自动登录，请改用 .ics 课表导入。"
            )
        }

        guard let publicKeyBase64 = body.publicKey, !publicKeyBase64.isEmpty,
              let authToken = body.token, !authToken.isEmpty else {
            throw EduSyncError.parseError("认证服务缺少有效的 RSA 公钥或动态令牌。")
        }

        // Step 4: RSA-1024 PKCS#1 v1.5 encrypt `"\(password)|\(authToken)"` and POST `checkAuthcode`
        let encryptedAuthCode = try EduCrypto.encryptCIMSPassword(
            password: password,
            token: authToken,
            publicKeyBase64: publicKeyBase64
        )

        guard let checkURL = URL(string: "\(casConfig.cimsHost)/api/verify/checkAuthcode") else {
            throw EduSyncError.invalidURL(casConfig.cimsHost)
        }
        let checkBody = Self.encodeFormPairs([
            ("sign", casConfig.cimsSig),
            ("token", authToken),
            ("authcode", encryptedAuthCode),
            ("type", "8"),
            ("username", studentId),
            ("vericode", ""),
            ("verificationcode", captchaCode ?? ""),
            ("uuid", pending.captchaUUID ?? ""),
            ("appUrl", pending.serviceURLString)
        ])
        let checkResp = try await performFormPOST(
            url: checkURL,
            encodedBody: checkBody,
            accept: "application/json, text/plain, */*",
            referer: referer,
            isAjax: true,
            followRedirects: true
        )
        try Self.ensureSuccessHTTP(checkResp)

        let checkDecoded: CIMSCheckAuthcodeResponse
        do {
            checkDecoded = try JSONDecoder().decode(CIMSCheckAuthcodeResponse.self, from: checkResp.data)
        } catch {
            throw EduSyncError.parseError("解析密码校验响应（checkAuthcode）失败。")
        }

        let statusStr = checkDecoded.status.stringValue
        switch statusStr {
        case "1000":
            break

        case "90091":
            // CAPTCHA required dynamically by CIMS risk control — never bypass; fetch image for user.
            let (newUUID, captchaChallenge) = try await fetchCIMSCaptcha(
                cimsHost: casConfig.cimsHost,
                referer: referer,
                prompt: "统一身份认证需要图形验证码，请输入后继续"
            )
            var updated = pending
            updated.captchaUUID = newUUID
            pendingAuth = updated
            throw EduSyncError.captchaRequired(captchaChallenge)

        case "9011":
            let lowerMsg = (checkDecoded.msg ?? "").lowercased()
            if lowerMsg.contains("verification code") || lowerMsg.contains("captcha") || lowerMsg.contains("验证码") {
                let (newUUID, captchaChallenge) = try await fetchCIMSCaptcha(
                    cimsHost: casConfig.cimsHost,
                    referer: referer,
                    prompt: "图形验证码错误，请重新输入"
                )
                var updated = pending
                updated.captchaUUID = newUUID
                pendingAuth = updated
                throw EduSyncError.captchaRequired(captchaChallenge)
            }
            throw EduSyncError.invalidCredentials("学号或密码错误，请核对后重试。")

        default:
            if statusStr == "9001" || statusStr == "9009" || statusStr == "9999" {
                pendingAuth = nil
            }
            throw Self.mapCIMSNonSuccessStatus(statusStr, message: checkDecoded.msg)
        }

        guard let userSign = checkDecoded.responseBody?.effectiveUserSign, !userSign.isEmpty else {
            throw EduSyncError.parseError("统一身份认证未返回有效的用户签名（usersign）。")
        }

        // Step 5: POST CAS ticket exchange -> follow 302 & JS redirects into `/jsxsd`
        guard let postActionURL = URL(string: casConfig.postAction, relativeTo: pending.casPageURL)?.absoluteURL else {
            throw EduSyncError.invalidURL(casConfig.postAction)
        }

        let signedResponse = "\(userSign):\(casConfig.appSig)"
        let casBody = Self.encodeFormPairs([
            ("execution", casConfig.execution),
            ("_eventId", casConfig.eventId),
            ("geolocation", casConfig.geolocation),
            ("username", casConfig.formUsername),
            (casConfig.postArgument, signedResponse)
        ])

        var casExchangeResp = try await performFormPOST(
            url: postActionURL,
            encodedBody: casBody,
            accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            referer: referer,
            isAjax: false,
            followRedirects: true
        )
        try Self.ensureSuccessHTTP(casExchangeResp)

        // Follow any post-ticket JS redirects within the portal domain (e.g. `/jsxsd/` -> `/jsxsd/framework/xsMain.jsp`)
        for _ in 0..<3 {
            let html = casExchangeResp.utf8String
            guard let nextURL = EduTimetableParser.extractTopLevelJSRedirectURL(
                from: html,
                baseURL: casExchangeResp.url
            ) else {
                break
            }
            if Self.isCASLoginURL(nextURL) {
                throw EduSyncError.invalidCredentials("统一身份认证票据校验未通过，请重新登录。")
            }
            casExchangeResp = try await performGET(
                url: nextURL,
                accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
            )
            try Self.ensureSuccessHTTP(casExchangeResp)
        }

        let finalHTML = casExchangeResp.utf8String
        if Self.isCASLoginURL(casExchangeResp.url)
            || finalHTML.lowercased().contains("id=\"cims_form\"")
            || finalHTML.lowercased().contains("cims.init(") {
            throw EduSyncError.invalidCredentials("统一身份认证未成功建立教务会话，请检查账号状态后重试。")
        }
    }

    private func fetchCIMSCaptcha(
        cimsHost: String,
        referer: String,
        prompt: String
    ) async throws -> (uuid: String, challenge: EduCaptchaChallenge) {
        let uuid = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard let url = URL(string: "\(cimsHost)/api/verify/getcode?timestamp=\(timestampMs)&uuid=\(uuid)") else {
            throw EduSyncError.invalidURL(cimsHost)
        }

        let response = try await performGET(
            url: url,
            accept: "image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
            referer: referer
        )
        try Self.ensureSuccessHTTP(response)
        guard !response.data.isEmpty else {
            throw EduSyncError.parseError("未能获取到图形验证码图片数据。")
        }
        return (uuid, EduCaptchaChallenge(imageData: response.data, prompt: prompt))
    }

    // MARK: - Optional Direct 强智 Fallback (Custom Non-SSO Portals)

    private func completeDirectQiangzhiLogin(
        pending: PendingAuthState,
        studentId: String,
        password: String,
        captchaCode: String?
    ) async throws {
        guard let actionURL = pending.directLoginActionURL else {
            throw EduSyncError.sessionExpired
        }
        let encoded = EduCrypto.encodeQiangzhiJsxsdCredentials(account: studentId, password: password)
        var fields: [(String, String)] = [
            ("userAccount", studentId),
            ("userPassword", ""),
            ("encoded", encoded)
        ]
        if let code = captchaCode, !code.isEmpty {
            fields.append(("RANDOMCODE", code))
        }

        let resp = try await performFormPOST(
            url: actionURL,
            encodedBody: Self.encodeFormPairs(fields),
            accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            referer: pending.casPageURL.absoluteString,
            isAjax: false,
            followRedirects: true
        )
        try Self.ensureSuccessHTTP(resp)

        let html = resp.utf8String
        if html.contains("验证码错误") || html.contains("请输入验证码") {
            if let captchaURL = pending.directCaptchaURL {
                let imageData = try await fetchDirectCaptchaImage(baseURL: captchaURL)
                throw EduSyncError.captchaRequired(
                    EduCaptchaChallenge(
                        imageData: imageData,
                        prompt: html.contains("验证码错误") ? "验证码错误，请重新输入" : "请输入教务图形验证码"
                    )
                )
            }
            throw EduSyncError.parseError("教务系统要求验证码，但未能获取验证码图片。")
        }
        if html.contains("用户名或密码错误") || html.contains("密码错误") || html.contains("账号不存在") {
            throw EduSyncError.invalidCredentials("学号或密码错误，请核对后重试。")
        }
    }

    private func fetchDirectCaptchaImage(baseURL: URL) async throws -> Data {
        let timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: true) else {
            throw EduSyncError.invalidURL(baseURL.absoluteString)
        }
        comps.queryItems = [URLQueryItem(name: "t", value: String(timestampMs))]
        guard let url = comps.url else {
            throw EduSyncError.invalidURL(baseURL.absoluteString)
        }
        let resp = try await performGET(url: url, accept: "image/*,*/*;q=0.8")
        try Self.ensureSuccessHTTP(resp)
        guard !resp.data.isEmpty else {
            throw EduSyncError.parseError("未能获取验证码图片。")
        }
        return resp.data
    }

    // MARK: - Step 6: Timetable Fetch

    private func fetchTimetableFromSession(
        timetableURL: URL,
        semesterTerm: String
    ) async throws -> EduTimetableResult {
        let trimmedSemester = semesterTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        let response: EduHTTPResponse
        if trimmedSemester.isEmpty {
            response = try await performGET(
                url: timetableURL,
                accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
            )
        } else {
            let body = Self.encodeFormPairs([
                ("xnxq01id", trimmedSemester),
                ("zc", "")
            ])
            response = try await performFormPOST(
                url: timetableURL,
                encodedBody: body,
                accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                referer: timetableURL.absoluteString,
                isAjax: false,
                followRedirects: true
            )
        }

        try Self.ensureSuccessHTTP(response)

        if Self.isCASLoginURL(response.url) {
            throw EduSyncError.sessionExpired
        }

        let html = response.utf8String
        let parsed = try EduTimetableParser.parseQiangzhiTimetableHTML(
            html,
            requestedSemester: trimmedSemester
        )

        if parsed.entries.isEmpty {
            let termDisplay = parsed.semesterTerm.isEmpty
                ? (trimmedSemester.isEmpty ? "当前学期" : trimmedSemester)
                : parsed.semesterTerm
            throw EduSyncError.emptyTimetable(semester: termDisplay)
        }

        return parsed
    }

    // MARK: - Low-Level Request & Error Mapping Helpers

    private func performGET(
        url: URL,
        accept: String,
        referer: String? = nil,
        isAjax: Bool = false,
        followRedirects: Bool = true
    ) async throws -> EduHTTPResponse {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(accept, forHTTPHeaderField: "Accept")
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        if isAjax {
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        }
        return try await sendMapped(req, followRedirects: followRedirects)
    }

    private func performFormPOST(
        url: URL,
        encodedBody: String,
        accept: String,
        referer: String? = nil,
        isAjax: Bool = false,
        followRedirects: Bool = true
    ) async throws -> EduHTTPResponse {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        if isAjax {
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        }
        req.httpBody = Data(encodedBody.utf8)
        return try await sendMapped(req, followRedirects: followRedirects)
    }

    private func sendMapped(
        _ request: URLRequest,
        followRedirects: Bool
    ) async throws -> EduHTTPResponse {
        try Task.checkCancellation()
        do {
            return try await session.send(request, followRedirects: followRedirects)
        } catch is CancellationError {
            throw CancellationError()
        } catch let eduError as EduSyncError {
            throw eduError
        } catch let urlError as URLError {
            switch urlError.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
                throw EduSyncError.campusNetworkRequired(
                    "连接教务系统超时或无法访问服务器，请确认网络畅通或已接入校园网后重试。"
                )
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                throw EduSyncError.networkError("当前网络连接不可用，请检查网络设置后重试。")
            case .secureConnectionFailed,
                 .serverCertificateUntrusted,
                 .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid,
                 .serverCertificateHasUnknownRoot:
                throw EduSyncError.networkError("安全连接（TLS）校验失败，请检查系统时间或网络代理设置。")
            default:
                throw EduSyncError.networkError(urlError.localizedDescription)
            }
        } catch {
            throw EduSyncError.networkError(error.localizedDescription)
        }
    }

    private static func ensureSuccessHTTP(_ response: EduHTTPResponse) throws {
        guard (200...299).contains(response.statusCode) else {
            let statusText = HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw EduSyncError.httpError(statusCode: response.statusCode, message: statusText)
        }
    }

    private static func mapCIMSNonSuccessStatus(_ status: String, message: String?) -> EduSyncError {
        let cleanMsg = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch status {
        case "9011":
            return .invalidCredentials("学号或密码错误，请核对后重试。")
        case "9052":
            return .invalidCredentials("账号或密码错误，请核对后重试。")
        case "9002":
            return .invalidCredentials("账号不存在或认证令牌已过期，请核对学号后重试。")
        case "9019", "9032", "9029", "9030", "9401":
            return .invalidCredentials("账号状态异常（已停用、密码过期或未初始化），请先在网页端统一身份认证处理。")
        case "9005":
            return .invalidCredentials("登录尝试过于频繁，请稍后再试。")
        case "9001", "9009", "9999":
            return .sessionExpired
        default:
            let detail = cleanMsg.isEmpty ? "统一身份认证返回异常状态码 \(status)" : cleanMsg
            return .httpError(statusCode: Int(status) ?? 0, message: detail)
        }
    }

    // MARK: - URL Normalization & RFC 3986 Single-Encoding Helpers

    private static func resolvePortalEndpoints(from rawURLString: String) throws -> PortalEndpoints {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            throw EduSyncError.invalidURL(rawURLString)
        }

        let portPart = url.port.map { ":\($0)" } ?? ""
        let origin = "\(scheme)://\(host)\(portPart)"
        let path = url.path

        let jsxsdRootString: String
        let timetableURLString: String

        if let range = path.range(of: "/jsxsd", options: .caseInsensitive) {
            let prefix = String(path[..<range.upperBound])
            jsxsdRootString = "\(origin)\(prefix)/"
            timetableURLString = "\(jsxsdRootString)xskb/xskb_list.do"
        } else {
            let normalizedPath: String
            if path.isEmpty || path == "/" {
                normalizedPath = "/"
            } else if path.hasSuffix("/") {
                normalizedPath = path
            } else {
                normalizedPath = "\(path)/"
            }
            jsxsdRootString = "\(origin)\(normalizedPath)"
            timetableURLString = "\(jsxsdRootString)xskb/xskb_list.do"
        }

        guard let serviceURL = URL(string: jsxsdRootString),
              let timetableURL = URL(string: timetableURLString) else {
            throw EduSyncError.invalidURL(rawURLString)
        }

        return PortalEndpoints(
            normalizedPortalKey: jsxsdRootString.lowercased(),
            serviceURLString: jsxsdRootString,
            serviceURL: serviceURL,
            jsxsdRootURL: serviceURL,
            timetableURL: timetableURL
        )
    }

    /// Extracts the raw (unencoded) logical `service` URL from a CAS login URL, ensuring it is NEVER double-encoded.
    private static func extractLogicalServiceURL(fromCASURL casURL: URL, fallback: String) -> String {
        guard let comps = URLComponents(url: casURL, resolvingAgainstBaseURL: true),
              let rawService = comps.queryItems?.first(where: { $0.name == "service" })?.value,
              !rawService.isEmpty else {
            return fallback
        }
        // Defensively decode once if an upstream redirect double-encoded the service query item
        if rawService.lowercased().hasPrefix("http%3a") || rawService.lowercased().hasPrefix("https%3a"),
           let decoded = rawService.removingPercentEncoding,
           decoded.lowercased().hasPrefix("http://") || decoded.lowercased().hasPrefix("https://") {
            return decoded
        }
        return rawService
    }

    private static func isCASLoginURL(_ url: URL) -> Bool {
        let lower = url.absoluteString.lowercased()
        return lower.contains("/cas/login") || (url.host?.lowercased() == "sso.hunau.edu.cn" && lower.contains("login"))
    }

    private static func isWebVPNURL(_ url: URL) -> Bool {
        url.host?.lowercased().contains("webvpn") == true
    }

    /// Encodes `application/x-www-form-urlencoded` key/value pairs using strict RFC 3986 unreserved
    /// characters so Base64 `+`, `/`, `=` and raw URLs (`http://...`) are each percent-encoded cleanly ONCE.
    public static func encodeFormPairs(_ pairs: [(String, String)]) -> String {
        pairs.map { key, value in
            "\(percentEncodeFormComponent(key))=\(percentEncodeFormComponent(value))"
        }.joined(separator: "&")
    }

    private static let formUnreservedCharacterSet: CharacterSet = {
        var set = CharacterSet()
        set.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return set
    }()

    private static func percentEncodeFormComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: formUnreservedCharacterSet) ?? value
    }
}
