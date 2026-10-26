import XCTest

@testable import Pico

/// 翻译失败原本只写进诊断日志，用户那边就是「打了字什么也没发生」：
/// API Key 填错、语言包没装、服务商报错，表现完全一样。协调器现在把原因
/// 带回来，由界面决定说不说。
final class TranslationFailureTests: XCTestCase {
    private struct FailingEngine: TranslationEngine {
        let error: Error
        func translate(_ text: String, from: Language, to: Language) async throws -> String {
            throw error
        }
    }

    private struct EchoEngine: TranslationEngine {
        func translate(_ text: String, from: Language, to: Language) async throws -> String {
            "translated:\(text)"
        }
    }

    func testFailureCarriesTheReason() async {
        let error = LLMTranslationError.httpStatus(model: "GLM", statusCode: 401, message: "invalid api key")
        let coordinator = TranslationCoordinator(engine: FailingEngine(error: error))

        let outcome = await coordinator.attempt("你好")

        guard case let .failed(message) = outcome else {
            return XCTFail("应当报告失败，实际是 \(outcome)")
        }
        XCTAssertTrue(message.contains("401"))
        XCTAssertTrue(message.contains("invalid api key"))
    }

    func testMissingLanguagePackReadsAsAnExplanationNotAnErrorCode() async {
        let coordinator = TranslationCoordinator(engine: FailingEngine(error: TranslationSessionError.unavailable))

        let outcome = await coordinator.attempt("你好")

        guard case let .failed(message) = outcome else {
            return XCTFail("应当报告失败，实际是 \(outcome)")
        }
        XCTAssertTrue(message.contains("language pack"), "给用户看的是人话，不是 error 0：\(message)")
    }

    func testLongServerErrorsAreTruncatedToOneLine() {
        let noisy = NSError(
            domain: "test", code: 1,
            userInfo: [NSLocalizedDescriptionKey: String(repeating: "长", count: 400) + "\n第二行"])

        let message = TranslationCoordinator.failureMessage(for: noisy)

        XCTAssertLessThanOrEqual(message.count, 161)
        XCTAssertFalse(message.contains("\n"))
    }

    func testCancellationStaysSilent() async {
        let coordinator = TranslationCoordinator(engine: FailingEngine(error: CancellationError()))

        let outcome = await coordinator.attempt("你好")

        // 新句子顶掉旧请求是常态，弹提示只会碍事
        XCTAssertEqual(outcome, .superseded)
    }

    func testSuccessStillReturnsTheTranslation() async {
        let coordinator = TranslationCoordinator(engine: EchoEngine())

        let outcome = await coordinator.attempt("你好")

        XCTAssertEqual(outcome, .translated("translated:你好"))
        // 旧的 Optional 接口保持原行为
        let legacy = await coordinator.translate("你好")
        XCTAssertEqual(legacy, "translated:你好")
    }
}
