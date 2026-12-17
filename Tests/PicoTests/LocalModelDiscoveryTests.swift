import XCTest

@testable import Pico

final class LocalModelDiscoveryTests: XCTestCase {
    func testSwitchingProvidersUpdatesOnlyTheDefaultAddress() {
        var model = LLMModelConfiguration(name: "", provider: .custom, baseURL: "", model: "")
        model.selectProvider(.deepSeek)
        XCTAssertEqual(model.baseURL, LLMProvider.deepSeek.defaultBaseURL)
        model.selectProvider(.anthropic)
        XCTAssertEqual(model.baseURL, LLMProvider.anthropic.defaultBaseURL)
        XCTAssertTrue(model.model.isEmpty)
        model.baseURL = "http://127.0.0.1:1234/v1"
        model.selectProvider(.openAICompatible)
        XCTAssertEqual(model.baseURL, "http://127.0.0.1:1234/v1")
    }

    func testParsesOpenAIModelList() throws {
        let data = Data(#"{"data":[{"id":"qwen2.5:7b"},{"id":"  "},{"id":"qwen2.5:7b"}]}"#.utf8)
        XCTAssertEqual(LocalModelListParser.modelIDs(in: data), ["qwen2.5:7b"])
    }

    func testParsesOllamaTags() throws {
        let data = Data(#"{"models":[{"name":"llama3.2:latest","model":"llama3.2:latest"}]}"#.utf8)
        XCTAssertEqual(LocalModelListParser.modelIDs(in: data), ["llama3.2:latest"])
    }

    func testParserRejectsNonJSON() {
        XCTAssertEqual(LocalModelListParser.modelIDs(in: Data("<html></html>".utf8)), [])
    }

    func testDefaultEndpointsStayOnThisMachine() {
        let endpoints = LocalModelEndpoint.defaults(environment: [
            "OPENAI_BASE_URL": "https://api.openai.com/v1",
            "OLLAMA_HOST": "127.0.0.1:11434",
        ])
        let lists = endpoints.map(\.listURL.absoluteString)
        XCTAssertEqual(lists, [
            "http://127.0.0.1:11434/api/tags",
            "http://127.0.0.1:1234/v1/models",
            "http://127.0.0.1:8080/v1/models",
        ])
        XCTAssertFalse(lists.contains { $0.contains("api.openai.com") })
    }

    func testRemoteOllamaHostFromEnvironmentIsProbed() {
        let endpoints = LocalModelEndpoint.defaults(environment: [
            "OLLAMA_HOST": "http://192.168.1.8:11434",
        ])
        XCTAssertEqual(endpoints.first?.listURL.absoluteString, "http://192.168.1.8:11434/api/tags")
        XCTAssertEqual(endpoints.first?.baseURL, "http://192.168.1.8:11434/v1")
    }

    func testLoopbackOpenAIBaseURLIsAdded() {
        let endpoints = LocalModelEndpoint.defaults(environment: [
            "OPENAI_BASE_URL": "http://127.0.0.1:9999/v1/models",
        ])
        XCTAssertTrue(endpoints.contains {
            $0.listURL.absoluteString == "http://127.0.0.1:9999/v1/models"
                && $0.baseURL == "http://127.0.0.1:9999/v1"
        })
    }

    func testDiscoverKeepsServerOrderAndSkipsFailures() async {
        let ollama = LocalModelEndpoint(
            listURL: URL(string: "http://127.0.0.1:11434/api/tags")!,
            baseURL: "http://127.0.0.1:11434/v1",
            order: 0)
        let studio = LocalModelEndpoint(
            listURL: URL(string: "http://127.0.0.1:1234/v1/models")!,
            baseURL: "http://127.0.0.1:1234/v1",
            order: 1)
        let discovery = LocalModelDiscovery(endpoints: [studio, ollama]) { url in
            if url.port == 1234 {
                return (Data(#"{"data":[{"id":"local-studio"}]}"#.utf8), 200)
            }
            if url.port == 11434 {
                throw URLError(.cannotConnectToHost)
            }
            return (Data(), 500)
        }
        let found = await discovery.discover()
        XCTAssertEqual(found.map(\.modelID), ["local-studio"])
        XCTAssertEqual(found.first?.baseURL, "http://127.0.0.1:1234/v1")
        guard let configuration = found.first?.configuration() else {
            XCTFail("expected one discovered model")
            return
        }
        XCTAssertEqual(configuration.model, "local-studio")
        XCTAssertEqual(configuration.name, "local-studio")
        XCTAssertNotEqual(configuration.model, "gpt-4.1-mini")
    }
}
