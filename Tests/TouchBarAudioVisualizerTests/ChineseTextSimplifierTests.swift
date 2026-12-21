import XCTest
@testable import TouchBarAudioVisualizer

final class ChineseTextSimplifierTests: XCTestCase {
    func testTraditionalChineseIsConvertedToSimplified() {
        XCTAssertEqual(
            ChineseTextSimplifier.convert("遙遠了 清晰了愛"),
            "遥远了 清晰了爱"
        )
    }

    func testEnglishLyricsRemainUnchanged() {
        let english = "Because I'm so open / You're so golden"
        XCTAssertEqual(ChineseTextSimplifier.convert(english), english)
    }
}
