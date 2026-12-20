import XCTest

final class GitHubReleaseUpdaterTests: XCTestCase {
	func testAppVersionLabelUsesShortVersion() {
		let label = AppVersionLabel.text(from: [
			"CFBundleShortVersionString": "0.2.1",
			"CFBundleVersion": "7"
		])

		XCTAssertEqual(label, "随取 版本 0.2.1")
	}

	func testAppVersionLabelFallsBackWhenVersionIsUnavailable() {
		let label = AppVersionLabel.text(from: [:])

		XCTAssertEqual(label, "随取 版本未知")
	}

	#if !APP_STORE
	func testRemoteVersionComparisonIgnoresLeadingVAndUsesNumericComponents() {
		XCTAssertTrue(GitHubReleaseUpdater.isRemoteVersion("v0.2.1", newerThan: "0.2.0"))
		XCTAssertFalse(GitHubReleaseUpdater.isRemoteVersion("v0.2.1", newerThan: "0.2.1"))
		XCTAssertFalse(GitHubReleaseUpdater.isRemoteVersion("v0.2.1", newerThan: "1.0.0"))
		XCTAssertFalse(GitHubReleaseUpdater.isRemoteVersion("v0.2.0", newerThan: "0.2"))
		XCTAssertTrue(GitHubReleaseUpdater.isRemoteVersion("v0.2.1", newerThan: "0.2"))
	}

	func testBestInstallerAssetPrefersPkgThenDmgThenZip() {
		let release = GitHubRelease(
			tagName: "v0.2.1",
			name: "SnapFlow v0.2.1",
			htmlURL: URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.2.1")!,
			assets: [
				asset(named: "SnapFlow.zip"),
				asset(named: "SnapFlow.dmg"),
				asset(named: "SnapFlow.pkg")
			]
		)

		XCTAssertEqual(GitHubReleaseUpdater.bestInstallerAsset(from: release)?.name, "SnapFlow.pkg")
	}

	func testBestInstallerAssetFallsBackToDmgThenZip() {
		let dmgRelease = GitHubRelease(
			tagName: "v0.2.1",
			name: "SnapFlow v0.2.1",
			htmlURL: URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.2.1")!,
			assets: [
				asset(named: "notes.txt"),
				asset(named: "SnapFlow.zip"),
				asset(named: "SnapFlow.dmg")
			]
		)
		let zipRelease = GitHubRelease(
			tagName: "v0.2.1",
			name: "SnapFlow v0.2.1",
			htmlURL: URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.2.1")!,
			assets: [
				asset(named: "notes.txt"),
				asset(named: "SnapFlow.zip")
			]
		)

		XCTAssertEqual(GitHubReleaseUpdater.bestInstallerAsset(from: dmgRelease)?.name, "SnapFlow.dmg")
		XCTAssertEqual(GitHubReleaseUpdater.bestInstallerAsset(from: zipRelease)?.name, "SnapFlow.zip")
	}

	func testBestInstallerAssetIgnoresUnsupportedAssets() {
		let release = GitHubRelease(
			tagName: "v0.2.1",
			name: "SnapFlow v0.2.1",
			htmlURL: URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/tag/v0.2.1")!,
			assets: [
				asset(named: "source.tar.gz"),
				asset(named: "checksum.txt")
			]
		)

		XCTAssertNil(GitHubReleaseUpdater.bestInstallerAsset(from: release))
	}

	func testLatestTagNameCanBeReadFromReleasesPageHTML() {
		let html = """
		<a href="/Crazy-MT/SnapFlow/releases/tag/v0.2.1">SnapFlow v0.2.1</a>
		<include-fragment src="https://github.com/Crazy-MT/SnapFlow/releases/expanded_assets/v0.2.1"></include-fragment>
		<a href="/Crazy-MT/SnapFlow/releases/tag/v0.2.0">SnapFlow v0.2.0</a>
		"""

		XCTAssertEqual(GitHubReleaseUpdater.latestTagName(fromReleasesPageHTML: html), "v0.2.1")
	}

	func testExpandedAssetsHTMLParsesReleaseDownloadLinksOnly() {
		let html = """
		<a href="/Crazy-MT/SnapFlow/releases/download/v0.2.1/SnapFlow-v0.2.1.zip">SnapFlow-v0.2.1.zip</a>
		<a href="/Crazy-MT/SnapFlow/archive/refs/tags/v0.2.1.zip">Source code</a>
		<a href="/Crazy-MT/SnapFlow/releases/download/v0.2.1/SnapFlow-v0.2.1.dmg">SnapFlow-v0.2.1.dmg</a>
		"""

		let assets = GitHubReleaseUpdater.assets(fromExpandedAssetsHTML: html)

		XCTAssertEqual(assets.map(\.name), ["SnapFlow-v0.2.1.zip", "SnapFlow-v0.2.1.dmg"])
		XCTAssertEqual(
			assets.first?.browserDownloadURL.absoluteString,
			"https://github.com/Crazy-MT/SnapFlow/releases/download/v0.2.1/SnapFlow-v0.2.1.zip"
		)
	}

	func testProductbuildPackageYieldsIndependentAppAndRejectsUnsignedUpdate() throws {
		let root = try temporaryDirectory()
		let app = root.appendingPathComponent("SnapFlow.app")
		let executable = app.appendingPathComponent("Contents/MacOS/SnapFlow")
		try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
		try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
		let info = [
			"CFBundleIdentifier": "com.creazymt.snapflow", "CFBundleExecutable": "SnapFlow",
			"CFBundleName": "SnapFlow", "CFBundlePackageType": "APPL",
			"CFBundleShortVersionString": "9.1.2", "CFBundleVersion": "9"
		]
		try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
			.write(to: app.appendingPathComponent("Contents/Info.plist"))
		let pkg = root.appendingPathComponent("update.pkg")
		let builder = Process()
		builder.executableURL = URL(fileURLWithPath: "/usr/bin/productbuild")
		builder.arguments = ["--component", app.path, "/Applications", pkg.path]
		try builder.run()
		builder.waitUntilExit()
		XCTAssertEqual(builder.terminationStatus, 0)

		let staging = root.appendingPathComponent("staging")
		try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
		let candidate = try UpdatePayload.extract(archive: pkg, in: staging)
		XCTAssertEqual(Bundle(url: candidate)?.bundleIdentifier, "com.creazymt.snapflow")
		XCTAssertTrue(candidate.path.hasPrefix(staging.path + "/"))
		XCTAssertThrowsError(try UpdatePayload.validate(app: candidate, expectedVersion: "v9.1.2", currentVersion: "9.0"))
	}

	func testArchiveExtractionKeepsExistingDirectoryAndItsContents() throws {
		let root = try temporaryDirectory()
		let archive = root.appendingPathComponent("SnapFlow.zip")
		let existing = archive.deletingPathExtension()
		try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: false)
		let userFile = existing.appendingPathComponent("notes")
		let contents = Data("keep".utf8)
		try contents.write(to: userFile)

		let extraction = try GitHubReleaseUpdater().makeExtractionDirectory()
		defer { try? FileManager.default.removeItem(at: extraction) }
		XCTAssertNotEqual(extraction.path, existing.path)
		XCTAssertEqual(try Data(contentsOf: userFile), contents)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: extraction.path), [])
	}

	func testFailedAndMalformedDownloadsPreserveExistingFiles() throws {
		let root = try temporaryDirectory()
		let original = Data("original".utf8)
		let updater = GitHubReleaseUpdater()
		for ext in ["pkg", "dmg", "zip"] {
			let name = "SnapFlow." + ext
			let existing = root.appendingPathComponent(name)
			try original.write(to: existing)
			let source = root.appendingPathComponent("temporary")
			try Data("<html>Bad Gateway</html>".utf8).write(to: source)
			XCTAssertThrowsError(try updater.saveDownload(source, response: response(200), named: name, in: root))
			XCTAssertEqual(try Data(contentsOf: existing), original)
		}

		let source = root.appendingPathComponent("temporary")
		try zipData().write(to: source)
		XCTAssertThrowsError(try updater.saveDownload(source, response: response(404), named: "SnapFlow.zip", in: root))
		XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("SnapFlow.zip")), original)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(),
			["SnapFlow.dmg", "SnapFlow.pkg", "SnapFlow.zip", "temporary"])
	}

	func testValidDownloadUsesAvailableFilename() throws {
		let root = try temporaryDirectory()
		let source = root.appendingPathComponent("temporary")
		let existing = root.appendingPathComponent("SnapFlow.zip")
		try Data("original".utf8).write(to: existing)
		let zip = try zipData()
		try zip.write(to: source)
		let saved = try GitHubReleaseUpdater().saveDownload(source, response: response(200), named: "SnapFlow.zip", in: root)
		XCTAssertNotEqual(saved.path, existing.path)
		XCTAssertEqual(saved.pathExtension, "zip")
		XCTAssertEqual(try Data(contentsOf: saved), zip)
		XCTAssertEqual(try Data(contentsOf: existing), Data("original".utf8))
	}

	private func response(_ code: Int) -> HTTPURLResponse? {
		HTTPURLResponse(url: URL(fileURLWithPath: "/"), statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)
	}

	private func zipData() throws -> Data {
		// ZIP containing one file named "test" with the contents "ok".
		try XCTUnwrap(Data(base64Encoded:
			"UEsDBBQAAAAAAGuEi11H3dx5AgAAAAIAAAAEAAAAdGVzdG9rUEsBAhQDFAAAAAAAa4SLXUfd3HkCAAAAAgAAAAQAAAAAAAAAAAAAAIABAAAAAHRlc3RQSwUGAAAAAAEAAQAyAAAAJAAAAAAA"))
	}

	private func asset(named name: String) -> GitHubReleaseAsset {
		GitHubReleaseAsset(
			name: name,
			browserDownloadURL: URL(string: "https://example.com/\(name)")!
		)
	}

	private func temporaryDirectory() throws -> URL {
		let url = FileManager.default.temporaryDirectory
			.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		addTeardownBlock {
			try? FileManager.default.removeItem(at: url)
		}
		return url
	}
	#endif
}
