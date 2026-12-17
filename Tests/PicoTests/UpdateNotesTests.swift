import XCTest

@testable import Pico

final class UpdateNotesTests: XCTestCase {
    func testUpgradeIconJumpsSettleWithinCard() {
        let first = UpgradeBounce(seconds: 0.36)
        let second = UpgradeBounce(seconds: 0.87)
        XCTAssertGreaterThan(first.lift, second.lift)
        XCTAssertGreaterThan(second.lift, 0)
        XCTAssertLessThan(UpgradeBounce(seconds: 0.65).stretch, 0.9)
        for frame in 0...150 {
            let pose = UpgradeBounce(seconds: Double(frame) / 60)
            XCTAssertTrue((0...18).contains(pose.lift))
            XCTAssertTrue((0.8...1.1).contains(pose.stretch))
        }
        for time in [0.0, 1.25, 7.0] {
            let pose = UpgradeBounce(seconds: time)
            XCTAssertEqual(pose.lift, 0)
            XCTAssertEqual(pose.stretch, 1)
            XCTAssertEqual(pose.tilt, 0)
        }
    }

    func testFeatureUpdatesCelebrateOnceAndIgnorePatchesAndRollbacks() {
        let name = "Pico.upgrade." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        func launch(_ version: String) -> Bool {
            UpgradeCelebration.recordLaunch(version: version, onboarded: true, defaults: defaults)
        }
        XCTAssertFalse(launch("invalid"))
        XCTAssertFalse(launch("1.0.10"))
        XCTAssertTrue(launch("1.1.0"))
        XCTAssertFalse(launch("1.1.0"))
        XCTAssertFalse(launch("1.1.1"))
        XCTAssertFalse(launch("1.0.9"))
        XCTAssertFalse(launch("1.1.2"))
        XCTAssertTrue(launch("1.10.2"))
        XCTAssertTrue(launch("2.0.0"))
    }

    func testBlockedUpgradeCanRetryExactlyOnce() {
        let name = "Pico.upgrade." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        func launch(_ ready: Bool) -> Bool {
            UpgradeCelebration.recordLaunch(version: "1.1.0", onboarded: true, canPresent: ready, defaults: defaults)
        }
        XCTAssertFalse(launch(false))
        XCTAssertFalse(launch(false))
        XCTAssertTrue(launch(true))
        XCTAssertFalse(launch(true))
    }

    func testFirstLaunchFromDiskImageDoesNotCelebrateAfterMove() {
        let name = "Pico.upgrade." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(UpgradeCelebration.recordLaunch(
            version: "1.1.0", onboarded: false, canPresent: false, defaults: defaults))
        XCTAssertFalse(UpgradeCelebration.recordLaunch(version: "1.1.0", onboarded: true, defaults: defaults))
    }

    func testFirstInstallStaysQuietButLegacyUpgradeCelebrates() {
        let name = "Pico.upgrade." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(UpgradeCelebration.recordLaunch(version: "1.1.0", onboarded: true, defaults: defaults))
        defaults.removePersistentDomain(forName: name)
        XCTAssertFalse(UpgradeCelebration.recordLaunch(version: "1.1.0", onboarded: false, defaults: defaults))
        XCTAssertFalse(UpgradeCelebration.recordLaunch(version: "1.1.0", onboarded: true, defaults: defaults))
        XCTAssertFalse(UpgradeCelebration.recordLaunch(version: "1.1.1", onboarded: true, defaults: defaults))
    }

    func testParsesBulletsAndHeaders() {
        let body = """
        ### 本次更新
        - 拖动手感全面修复
        - **菜单栏**图标更稳

        ### 安装提示
        * 覆盖安装保留授权与设置
        """
        let lines = AutoUpdateController.parseReleaseNotes(body)
        XCTAssertEqual(lines, [
            ReleaseNoteLine(isHeader: true, text: "本次更新"),
            ReleaseNoteLine(isHeader: false, text: "拖动手感全面修复"),
            ReleaseNoteLine(isHeader: false, text: "菜单栏图标更稳"),
            ReleaseNoteLine(isHeader: true, text: "安装提示"),
            ReleaseNoteLine(isHeader: false, text: "覆盖安装保留授权与设置"),
        ])
    }

    func testStripsInlineCodeBackticks() {
        let lines = AutoUpdateController.parseReleaseNotes("遇到 `Sign in` 提示时自动重试")
        XCTAssertEqual(lines, [ReleaseNoteLine(isHeader: false, text: "遇到 Sign in 提示时自动重试")])
    }

    func testSkipsBlankLinesAndBulletOnlyLines() {
        let lines = AutoUpdateController.parseReleaseNotes("第一行\n\n- \n\n第二行")
        XCTAssertEqual(lines, [
            ReleaseNoteLine(isHeader: false, text: "第一行"),
            ReleaseNoteLine(isHeader: false, text: "第二行"),
        ])
    }

    func testPlainParagraphHasNoBulletMarker() {
        let lines = AutoUpdateController.parseReleaseNotes("普通段落没有列表符号")
        XCTAssertEqual(lines, [ReleaseNoteLine(isHeader: false, text: "普通段落没有列表符号")])
    }
}
