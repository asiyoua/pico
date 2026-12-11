import Foundation

enum LocalModelProbeState: Equatable, Sendable {
    case idle
    case running
    case finished
}

/// A model id returned by a server already running on this machine.
struct DiscoveredLocalModel: Equatable, Sendable, Identifiable {
    var modelID: String
    var baseURL: String

    var id: String { baseURL + "\n" + modelID }

    var endpointLabel: String {
        guard let url = URL(string: baseURL), let host = url.host else { return baseURL }
        if let port = url.port { return "\(host):\(port)" }
        return host
    }

    func configuration() -> LLMModelConfiguration {
        LLMModelConfiguration(
            name: modelID,
            provider: .openAICompatible,
            baseURL: baseURL,
            model: modelID,
            timeoutSeconds: 0)
    }
}

struct LocalModelEndpoint: Equatable, Sendable {
    var listURL: URL
    var baseURL: String
    var order: Int

    /// Where to look. Ports identify local servers; model names come from
    /// those servers' own responses. `OLLAMA_HOST` is included even off
    /// loopback because the user pointed Pico at that Ollama. `OPENAI_BASE_URL`
    /// is included only when it already points at this machine.
    static func defaults(environment: [String: String]) -> [LocalModelEndpoint] {
        var specs: [(list: String, base: String)] = []
        if let host = environment["OLLAMA_HOST"], let ollama = ollama(host) {
            specs.append(ollama)
        }
        if let local = ollama("127.0.0.1:11434") { specs.append(local) }
        if let studio = openAICompatible("http://127.0.0.1:1234/v1") { specs.append(studio) }
        if let llama = openAICompatible("http://127.0.0.1:8080/v1") { specs.append(llama) }
        if let raw = environment["OPENAI_BASE_URL"],
            let endpoint = openAICompatible(raw),
            isLoopback(endpoint.base) {
            specs.append(endpoint)
        }

        var seen = Set<String>()
        var result: [LocalModelEndpoint] = []
        for (index, spec) in specs.enumerated() {
            guard seen.insert(spec.list).inserted, let url = URL(string: spec.list) else { continue }
            result.append(LocalModelEndpoint(listURL: url, baseURL: spec.base, order: index))
        }
        return result
    }

    static func ollama(_ raw: String) -> (list: String, base: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard var components = URLComponents(string: withScheme),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.host, !host.isEmpty
        else { return nil }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let origin = components.string else { return nil }
        let root = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        return (list: root + "/api/tags", base: root + "/v1")
    }

    static func openAICompatible(_ raw: String) -> (list: String, base: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = components.host, !host.isEmpty
        else { return nil }
        var path = components.path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if path.lowercased().hasSuffix("/models") {
            path = String(path.dropLast("/models".count))
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        }
        if path.isEmpty || path == "/" { path = "/v1" }
        components.path = path
        components.query = nil
        components.fragment = nil
        guard let base = components.string else { return nil }
        let normalized = base.hasSuffix("/") ? String(base.dropLast()) : base
        return (list: normalized + "/models", base: normalized)
    }

    static func isLoopback(_ raw: String) -> Bool {
        guard let host = URL(string: raw)?.host?.lowercased() else { return false }
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return bare == "localhost" || bare == "127.0.0.1" || bare == "::1"
            || bare.hasSuffix(".localhost") || bare.hasSuffix(".local")
    }
}

enum LocalModelListParser {
    static func modelIDs(in data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var ids: [String] = []
        if let rows = object["data"] as? [[String: Any]] {
            for row in rows {
                if let id = row["id"] as? String { append(id, to: &ids) }
            }
        }
        if let models = object["models"] as? [Any] {
            for item in models {
                if let name = item as? String {
                    append(name, to: &ids)
                } else if let row = item as? [String: Any] {
                    let name = (row["name"] as? String) ?? (row["model"] as? String)
                    if let name { append(name, to: &ids) }
                }
            }
        }
        return ids
    }

    private static func append(_ raw: String, to ids: inout [String]) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !ids.contains(name) else { return }
        ids.append(name)
    }
}

struct LocalModelDiscovery: Sendable {
    var endpoints: [LocalModelEndpoint]
    var fetch: @Sendable (URL) async throws -> (Data, Int)

    static func live(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> LocalModelDiscovery {
        LocalModelDiscovery(endpoints: LocalModelEndpoint.defaults(environment: environment), fetch: urlSessionFetch)
    }

    func discover() async -> [DiscoveredLocalModel] {
        await withTaskGroup(of: (Int, [DiscoveredLocalModel]).self) { group in
            for endpoint in endpoints {
                group.addTask {
                    let models = await self.models(at: endpoint)
                    return (endpoint.order, models)
                }
            }
            var batches: [(Int, [DiscoveredLocalModel])] = []
            for await batch in group { batches.append(batch) }
            batches.sort { $0.0 < $1.0 }
            var merged: [DiscoveredLocalModel] = []
            for batch in batches {
                for model in batch.1 where !merged.contains(where: { $0.id == model.id }) {
                    merged.append(model)
                }
            }
            return merged
        }
    }

    private func models(at endpoint: LocalModelEndpoint) async -> [DiscoveredLocalModel] {
        do {
            let (data, status) = try await fetch(endpoint.listURL)
            guard (200..<300).contains(status) else { return [] }
            return LocalModelListParser.modelIDs(in: data).map {
                DiscoveredLocalModel(modelID: $0, baseURL: endpoint.baseURL)
            }
        } catch {
            return []
        }
    }

    private static let urlSessionFetch: @Sendable (URL) async throws -> (Data, Int) = { url in
        var request = URLRequest(url: url, timeoutInterval: 0.8)
        request.httpMethod = "GET"
        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, status)
    }
}
