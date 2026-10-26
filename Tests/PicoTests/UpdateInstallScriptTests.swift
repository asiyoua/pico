import XCTest

@testable import Pico

/// 换装脚本跑在应用退出之后，没人看得到它的输出，出错也没有第二次机会。
/// 这些断言盯住它的三条性质：路径不内插、换装前验签、先拷后换。
final class UpdateInstallScriptTests: XCTestCase {
    private var script: String { AutoUpdateController.updateScript }

    func testScriptTakesPathsAsPositionalArguments() {
        // 应用可以装在用户起名的任何目录下，而 sh 的双引号里 $(…) 和反引号
        // 照样展开——路径一旦内插进脚本正文，目录名就成了可执行代码
        XCTAssertTrue(script.contains("DMG=\"$1\""))
        XCTAssertTrue(script.contains("TARGET=\"$2\""))
        XCTAssertTrue(script.contains("PARENT=\"$3\""))
        XCTAssertFalse(script.contains("/Applications/Pico.app"), "具体路径不该出现在脚本正文里")
        XCTAssertFalse(script.contains(".dmg"), "具体包名不该出现在脚本正文里")
    }

    func testScriptVerifiesSignatureBeforeTouchingTheInstalledApp() throws {
        let verifyIndex = try XCTUnwrap(script.range(of: "codesign --verify --strict"))
        let authorityCompare = try XCTUnwrap(script.range(of: "[ \"$CURRENT_AUTHORITY\" = \"$NEW_AUTHORITY\" ]"))
        let removeTarget = try XCTUnwrap(script.range(of: "rm -rf \"$TARGET\""))

        XCTAssertTrue(verifyIndex.lowerBound < removeTarget.lowerBound, "验签要在动现役版本之前")
        XCTAssertTrue(authorityCompare.lowerBound < removeTarget.lowerBound, "比对签发者要在动现役版本之前")
    }

    func testScriptStagesTheNewBundleBeforeRemovingTheOldOne() throws {
        let copy = try XCTUnwrap(script.range(of: "cp -R \"$NEW\" \"$STAGE\""))
        let removeTarget = try XCTUnwrap(script.range(of: "rm -rf \"$TARGET\""))
        let move = try XCTUnwrap(script.range(of: "mv \"$STAGE\" \"$TARGET\""))

        // 先删后拷的旧写法下，cp 失败（盘满、映像损坏）用户就没有 Pico 了
        XCTAssertTrue(copy.lowerBound < removeTarget.lowerBound)
        XCTAssertTrue(removeTarget.lowerBound < move.lowerBound)
    }

    func testScriptRelaunchesEvenWhenItBailsOut() {
        // 校验不通过时应用已经退出了，退出钩子负责把原版本拉回来
        XCTAssertTrue(script.contains("trap finish EXIT"))
        XCTAssertTrue(script.contains("open \"$TARGET\""))
    }

    func testTranslocatedBundleUpdatesIntoApplications() {
        let translocated = "/private/var/folders/ab/AppTranslocation/XYZ/d/Pico.app"
        XCTAssertEqual(AutoUpdateController.updateTargetPath(bundlePath: translocated), "/Applications/Pico.app")
        XCTAssertEqual(
            AutoUpdateController.updateTargetPath(bundlePath: "/Users/me/Apps/Pico.app"),
            "/Users/me/Apps/Pico.app")
    }

    func testRelaunchHelperAlsoTakesItsPathAsAnArgument() {
        XCTAssertTrue(InstallHealer.relaunchScript.contains("open \"$1\""))
        XCTAssertFalse(InstallHealer.relaunchScript.contains("Pico.app"))
    }
}
