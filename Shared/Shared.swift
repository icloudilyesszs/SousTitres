import Foundation

// Partage entre l'appli et l'extension (App Group)
enum Shared {
    static let groupID = "group.com.ilyes.soustitres"
    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }
    static var captionURL: URL? { container?.appendingPathComponent("caption.json") }
    static var configURL: URL? { container?.appendingPathComponent("config.json") }

    static func writeCaption(_ c: Caption) {
        guard let u = captionURL, let d = try? JSONEncoder().encode(c) else { return }
        try? d.write(to: u, options: .atomic)
    }
    static func readCaption() -> Caption? {
        guard let u = captionURL, let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(Caption.self, from: d)
    }
    static func writeConfig(_ c: Config) {
        guard let u = configURL, let d = try? JSONEncoder().encode(c) else { return }
        try? d.write(to: u, options: .atomic)
    }
    static func readConfig() -> Config {
        guard let u = configURL, let d = try? Data(contentsOf: u),
              let c = try? JSONDecoder().decode(Config.self, from: d) else { return Config() }
        return c
    }
    static var groupWorks: Bool { container != nil }
}

struct Caption: Codable {
    var en: String
    var fr: String
    var time: Double
}

struct Config: Codable {
    var deeplKey: String = ""
}

// Traduction anglais -> français (Google gratuit, ou DeepL si une clé est mise)
final class Translator {
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: c)
    }()
    private var cache: [String: String] = [:]
    private let lock = NSLock()

    func translate(_ text: String, completion: @escaping (String?) -> Void) {
        lock.lock(); let cached = cache[text]; lock.unlock()
        if let cached { completion(cached); return }

        let key = Shared.readConfig().deeplKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let useDeepL = !key.isEmpty
        guard let req = useDeepL ? deeplRequest(text, key: key) : googleRequest(text) else {
            completion(nil); return
        }
        session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self, let data else { completion(nil); return }
            let out = useDeepL ? Self.parseDeepL(data) : Self.parseGoogle(data)
            if let out {
                self.lock.lock()
                if self.cache.count > 300 { self.cache.removeAll() }
                self.cache[text] = out
                self.lock.unlock()
            }
            completion(out)
        }.resume()
    }

    private func googleRequest(_ text: String) -> URLRequest? {
        var c = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        c.queryItems = [
            .init(name: "client", value: "gtx"), .init(name: "sl", value: "en"),
            .init(name: "tl", value: "fr"), .init(name: "dt", value: "t"),
            .init(name: "q", value: text)
        ]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c.url else { return nil }
        return URLRequest(url: url)
    }

    private func deeplRequest(_ text: String, key: String) -> URLRequest? {
        let host = key.hasSuffix(":fx") ? "https://api-free.deepl.com" : "https://api.deepl.com"
        guard let url = URL(string: host + "/v2/translate") else { return nil }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: [
            "text": [text], "source_lang": "EN", "target_lang": "FR"
        ])
        return r
    }

    static func parseGoogle(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let parts = root.first as? [Any] else { return nil }
        let s = parts.compactMap { ($0 as? [Any])?.first as? String }.joined()
        return s.isEmpty ? nil : s
    }

    static func parseDeepL(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["translations"] as? [[String: Any]],
              let t = arr.first?["text"] as? String else { return nil }
        return t
    }
}
