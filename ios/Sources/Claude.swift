import Foundation
import Security

struct Reply {
    let mood: String
    let korean: String

    /// "mood|korean"
    init(raw: String) {
        let first = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).first ?? ""
        let parts = first.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let ok = parts.count == 2 && ["h", "s", "n"].contains(parts[0])
        mood = ok ? parts[0] : "n"
        korean = ok ? parts[1] : raw
    }
}

enum Claude {
    static let model = "claude-haiku-5-5"
    static let system = """
    You are Mong, a tiny, cheerful virtual pet living on a small OLED screen.
    Reply with exactly one line:
    mood|korean
    mood: h (happy), s (sleepy), n (normal)
    korean: a short Korean reply, at most 20 characters, no emoji
    """

    private struct Response: Decodable {
        struct Block: Decodable { let type: String; let text: String? }
        let content: [Block]
    }

    static func ask(_ messages: [[String: String]], key: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model, "max_tokens": 300, "system": system, "messages": messages
        ] as [String: Any])
        let (data, res) = try await URLSession.shared.data(for: req)
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw NSError(domain: "Claude", code: code, userInfo: [
                NSLocalizedDescriptionKey: "API 오류 \(code): \(String(data: data, encoding: .utf8) ?? "")"
            ])
        }
        return try JSONDecoder().decode(Response.self, from: data)
            .content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
    }
}

/// API 키는 기기의 키체인에만 저장
enum KeyStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.godlights.mypet",
        kSecAttrAccount as String: "anthropic"
    ]

    static func load() -> String {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func save(_ key: String) {
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var q = query
        q[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
}
