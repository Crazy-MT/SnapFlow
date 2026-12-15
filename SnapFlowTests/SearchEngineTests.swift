import XCTest

final class SearchEngineTests: XCTestCase {
	func testActionPreviewMatchesSearchDestinationAndCalculation() {
		XCTAssertEqual(SearchEngine.google.actionPreview(for: "pub  dio").title, "在 pub.dev 搜索“dio”")
		XCTAssertEqual(SearchEngine.bing.actionPreview(for: "github swift").title, "在 GitHub 搜索“swift”")
		XCTAssertEqual(SearchEngine.google.actionPreview(for: "swift").title, "在 Google 搜索“swift”")
		XCTAssertEqual(SearchEngine.bing.actionPreview(for: "12*3").title, "= 36    ·    复制结果")
	}

	func testBuildsBingSearchURL() {
		XCTAssertEqual(
			SearchEngine.bing.searchURL(for: "swift keyboard")?.absoluteString,
			"https://www.bing.com/search?q=swift%20keyboard"
		)
	}

	func testBuildsGoogleSearchURL() {
		XCTAssertEqual(
			SearchEngine.google.searchURL(for: "swift keyboard")?.absoluteString,
			"https://www.google.com/search?q=swift%20keyboard"
		)
	}

	func testQuickSearchCalculatesArithmeticExpression() {
		XCTAssertEqual(QuickSearchCalculator.result(for: "1 + 2 * (3 + 4)"), "15")
	}

	func testQuickSearchCalculatesDecimalExpression() {
		XCTAssertEqual(QuickSearchCalculator.result(for: "1 / 4"), "0.25")
	}

	func testQuickSearchIgnoresPlainSearchText() {
		XCTAssertNil(QuickSearchCalculator.result(for: "swift keyboard"))
	}

	func testQuickSearchIgnoresDivisionByZero() {
		XCTAssertNil(QuickSearchCalculator.result(for: "1 / 0"))
	}

	func testApplicationSearchPrefersPrefixMatch() {
		let results = ApplicationSearchResult.filtered(
			[
				ApplicationSearchResult(name: "Visual Studio Code", url: URL(fileURLWithPath: "/Applications/Visual Studio Code.app")),
				ApplicationSearchResult(name: "Calendar", url: URL(fileURLWithPath: "/System/Applications/Calendar.app")),
				ApplicationSearchResult(name: "CodeRunner", url: URL(fileURLWithPath: "/Applications/CodeRunner.app"))
			],
			query: "code"
		)

		XCTAssertEqual(results.map(\.name), ["CodeRunner", "Visual Studio Code"])
	}

	func testApplicationSearchMatchesChineseDisplayName() {
		let results = ApplicationSearchResult.filtered(
			[
				ApplicationSearchResult(
					name: "备忘录",
					url: URL(fileURLWithPath: "/System/Applications/Notes.app"),
					aliases: ["Notes"]
				),
				ApplicationSearchResult(name: "Calendar", url: URL(fileURLWithPath: "/System/Applications/Calendar.app"))
			],
			query: "备忘"
		)

		XCTAssertEqual(results.map(\.name), ["备忘录"])
	}
}
