import Foundation
import HunauWorksCore
import Security

public enum KeychainError: Error, LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "钥匙串操作失败：\(message) (\(status))"
            }
            return "钥匙串操作失败（状态码 \(status)）"
        }
    }
}

public enum KeychainService {
    // DeepSeek API Key (kept strictly separate from HUNAU credentials)
    private static let deepSeekService = "com.hunau.works.deepseek"
    private static let deepSeekAccount = "deepseek-api-key"

    // HUNAU Educational Portal Credentials
    private static let eduService = "com.hunau.works.edu"
    private static let eduStudentIdAccount = "hunau-edu-student-id"
    private static let eduPasswordAccount = "hunau-edu-password"

    // MARK: - DeepSeek API Key

    /// Lightweight metadata check (avoids reading secret payload when unnecessary).
    public static func hasAPIKey() -> Bool {
        hasItem(service: deepSeekService, account: deepSeekAccount)
    }

    public static func loadAPIKey() -> String? {
        loadString(service: deepSeekService, account: deepSeekAccount, trimWhitespace: true)
    }

    public static func saveAPIKey(_ apiKey: String) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try deleteAPIKey()
            return
        }
        try saveString(
            trimmed,
            service: deepSeekService,
            account: deepSeekAccount,
            label: "湘农作业 DeepSeek API Key"
        )
    }

    public static func deleteAPIKey() throws {
        try deleteItem(service: deepSeekService, account: deepSeekAccount)
    }

    // MARK: - HUNAU Educational Portal Credentials

    /// Lightweight metadata-only check via `kSecReturnAttributes` (avoids Keychain secret prompts when unused).
    public static func hasEduCredentials() -> Bool {
        hasItem(service: eduService, account: eduStudentIdAccount)
            && hasItem(service: eduService, account: eduPasswordAccount)
    }

    public static func loadEduCredentials() -> EduCredentials? {
        guard let studentId = loadString(service: eduService, account: eduStudentIdAccount, trimWhitespace: true),
              let password = loadString(service: eduService, account: eduPasswordAccount, trimWhitespace: false) else {
            return nil
        }
        return EduCredentials(studentId: studentId, password: password)
    }

    public static func saveEduCredentials(_ credentials: EduCredentials) throws {
        let trimmedStudentId = credentials.studentId.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPassword = credentials.password
        guard !trimmedStudentId.isEmpty, !rawPassword.isEmpty else {
            try deleteEduCredentials()
            return
        }

        try saveString(
            trimmedStudentId,
            service: eduService,
            account: eduStudentIdAccount,
            label: "湘农作业 教务系统学号"
        )
        do {
            try saveString(
                rawPassword,
                service: eduService,
                account: eduPasswordAccount,
                label: "湘农作业 教务系统密码"
            )
        } catch {
            // Avoid leaving half-written credentials if the second write fails
            try? deleteItem(service: eduService, account: eduStudentIdAccount)
            throw error
        }
    }

    public static func deleteEduCredentials() throws {
        var firstError: Error?
        do {
            try deleteItem(service: eduService, account: eduStudentIdAccount)
        } catch {
            firstError = error
        }
        do {
            try deleteItem(service: eduService, account: eduPasswordAccount)
        } catch {
            if firstError == nil {
                firstError = error
            }
        }
        if let firstError {
            throw firstError
        }
    }

    // MARK: - Shared Keychain CRUD Helpers

    private static func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func hasItem(service: String, account: String) -> Bool {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return status == errSecSuccess
    }

    private static func loadString(service: String, account: String, trimWhitespace: Bool) -> String? {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        let processed = trimWhitespace ? value.trimmingCharacters(in: .whitespacesAndNewlines) : value
        return processed.isEmpty ? nil : processed
    }

    private static func saveString(
        _ value: String,
        service: String,
        account: String,
        label: String
    ) throws {
        guard let data = value.data(using: .utf8) else {
            try deleteItem(service: service, account: account)
            return
        }

        let query = baseQuery(service: service, account: account)
        // Delete existing item first so updated binary signatures own the entry cleanly without stale ACLs
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrLabel as String] = label

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private static func deleteItem(service: String, account: String) throws {
        let status = SecItemDelete(baseQuery(service: service, account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
