import Foundation

struct AppVersion: Comparable {
	let components: [Int]

	init(_ value: String) {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		let normalized = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
			? String(trimmed.dropFirst())
			: trimmed

		components = normalized
			.split(separator: ".")
			.map { part in
				let numericPrefix = part.prefix { $0.isNumber }
				return Int(numericPrefix) ?? 0
			}
	}

	static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
		let count = max(lhs.components.count, rhs.components.count)
		for index in 0..<count {
			let left = index < lhs.components.count ? lhs.components[index] : 0
			let right = index < rhs.components.count ? rhs.components[index] : 0
			if left != right {
				return left < right
			}
		}
		return false
	}
}

enum AppVersionLabel {
	static func text(bundle: Bundle = .main) -> String {
		text(from: bundle.infoDictionary ?? [:])
	}

	static func text(from infoDictionary: [String: Any]) -> String {
		guard
			let version = infoDictionary["CFBundleShortVersionString"] as? String,
			!version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		else {
			return "随取 版本未知"
		}

		return "随取 版本 \(version)"
	}
}

#if !APP_STORE
struct GitHubReleaseAsset: Decodable {
	let name: String
	let browserDownloadURL: URL

	enum CodingKeys: String, CodingKey {
		case name
		case browserDownloadURL = "browser_download_url"
	}
}

struct GitHubRelease: Decodable {
	let tagName: String
	let name: String?
	let htmlURL: URL
	let assets: [GitHubReleaseAsset]

	enum CodingKeys: String, CodingKey {
		case tagName = "tag_name"
		case name
		case htmlURL = "html_url"
		case assets
	}
}

enum UpdateCheckResult {
	case upToDate
	case updateAvailable(release: GitHubRelease, asset: GitHubReleaseAsset)
}

enum UpdaterError: LocalizedError {
	case invalidResponse
	case missingInstallerAsset
	case downloadFailed

	var errorDescription: String? {
		switch self {
		case .invalidResponse:
			return "无法读取随取的发布信息。"
		case .missingInstallerAsset:
			return "该版本没有可用的 macOS 更新包。"
		case .downloadFailed:
			return "更新包下载失败或格式不正确。"
		}
	}
}

final class GitHubReleaseUpdater {
	static let releasesPageURL = URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/")!
	static let expandedAssetsBaseURL = URL(string: "https://github.com/Crazy-MT/SnapFlow/releases/expanded_assets/")!

	private let bundle: Bundle
	private let session: URLSession
	private let fileManager: FileManager

	init(
		bundle: Bundle = .main,
		session: URLSession = .shared,
		fileManager: FileManager = .default
	) {
		self.bundle = bundle
		self.session = session
		self.fileManager = fileManager
	}

	static func isRemoteVersion(_ remoteVersion: String, newerThan localVersion: String) -> Bool {
		AppVersion(remoteVersion) > AppVersion(localVersion)
	}

	static func bestInstallerAsset(from release: GitHubRelease) -> GitHubReleaseAsset? {
		release.assets.min { left, right in
			installerRank(for: left.name) < installerRank(for: right.name)
		}.flatMap { asset in
			installerRank(for: asset.name) == Int.max ? nil : asset
		}
	}

	static func latestTagName(fromReleasesPageHTML html: String) -> String? {
		let pattern = #"/Crazy-MT/SnapFlow/releases/tag/([^"]+)""#
		guard
			let regex = try? NSRegularExpression(pattern: pattern),
			let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
			let tagRange = Range(match.range(at: 1), in: html)
		else {
			return nil
		}
		return String(html[tagRange])
	}

	static func tagName(fromReleaseURL url: URL) -> String? {
		let components = url.pathComponents
		guard
			let tagIndex = components.firstIndex(of: "tag"),
			components.indices.contains(tagIndex + 1)
		else {
			return nil
		}
		return components[tagIndex + 1]
	}

	static func assets(fromExpandedAssetsHTML html: String) -> [GitHubReleaseAsset] {
		let pattern = #"href="([^"]+/releases/download/[^"]+)""#
		guard let regex = try? NSRegularExpression(pattern: pattern) else {
			return []
		}

		let range = NSRange(html.startIndex..<html.endIndex, in: html)
		return regex.matches(in: html, range: range).compactMap { match in
			guard
				let hrefRange = Range(match.range(at: 1), in: html)
			else {
				return nil
			}

			let href = html[hrefRange].replacingOccurrences(of: "&amp;", with: "&")
			let urlString = href.hasPrefix("http") ? href : "https://github.com\(href)"
			guard let url = URL(string: urlString) else {
				return nil
			}

			let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
			return GitHubReleaseAsset(name: name, browserDownloadURL: url)
		}
	}

	func checkForUpdate(completion: @escaping (Result<UpdateCheckResult, Error>) -> Void) {
		session.dataTask(with: Self.releasesPageURL) { [weak self] data, response, error in
			guard let self = self else { return }

			guard
				error == nil,
				let httpResponse = response as? HTTPURLResponse,
				(200..<300).contains(httpResponse.statusCode),
				let data = data,
				let html = String(data: data, encoding: .utf8),
				let tagName = Self.latestTagName(fromReleasesPageHTML: html)
			else {
				self.complete(.failure(UpdaterError.invalidResponse), completion: completion)
				return
			}

			self.checkForUpdateFromExpandedAssets(tagName: tagName, completion: completion)
		}.resume()
	}

	func installUpdate(
		for asset: GitHubReleaseAsset,
		version: String,
		completion: @escaping (Result<Void, Error>) -> Void
	) {
		session.downloadTask(with: asset.browserDownloadURL) { [weak self] temporaryURL, response, error in
			guard let self = self else { return }

			if let error = error {
				self.complete(.failure(error), completion: completion)
				return
			}

			guard let temporaryURL = temporaryURL else {
				self.complete(.failure(UpdaterError.downloadFailed), completion: completion)
				return
			}

			do {
				let staging = try self.makeExtractionDirectory()
				do {
					let archive = try self.saveDownload(temporaryURL, response: response, named: asset.name, in: staging)
					let candidate = try UpdatePayload.prepare(
						archive: archive, in: staging, expectedVersion: version, currentVersion: self.currentVersion
					)
					try UpdateInstallation.installAndScheduleRelaunch(
						candidate: candidate, destination: self.bundle.bundleURL, staging: staging,
						currentPID: ProcessInfo.processInfo.processIdentifier
					)
				} catch {
					try? self.fileManager.removeItem(at: staging)
					throw error
				}
				self.complete(.success(()), completion: completion)
			} catch {
				self.complete(.failure(error), completion: completion)
			}
		}.resume()
	}

	private var currentVersion: String {
		bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
	}

	private func checkForUpdateFromExpandedAssets(
		tagName: String,
		completion: @escaping (Result<UpdateCheckResult, Error>) -> Void
	) {
		let assetsURL = Self.expandedAssetsBaseURL.appendingPathComponent(tagName)
		session.dataTask(with: assetsURL) { [weak self] data, response, error in
			guard let self = self else { return }

			guard
				error == nil,
				let httpResponse = response as? HTTPURLResponse,
				(200..<300).contains(httpResponse.statusCode),
				let data = data,
				let html = String(data: data, encoding: .utf8)
			else {
				self.complete(.failure(UpdaterError.invalidResponse), completion: completion)
				return
			}

			let release = GitHubRelease(
				tagName: tagName,
				name: nil,
				htmlURL: Self.releasesPageURL.appendingPathComponent("tag").appendingPathComponent(tagName),
				assets: Self.assets(fromExpandedAssetsHTML: html)
			)
			self.complete(self.updateCheckResult(for: release), completion: completion)
		}.resume()
	}

	private func updateCheckResult(for release: GitHubRelease) -> Result<UpdateCheckResult, Error> {
		guard Self.isRemoteVersion(release.tagName, newerThan: currentVersion) else {
			return .success(.upToDate)
		}
		guard let asset = Self.bestInstallerAsset(from: release) else {
			return .failure(UpdaterError.missingInstallerAsset)
		}
		return .success(.updateAvailable(release: release, asset: asset))
	}

	private static func installerRank(for name: String) -> Int {
		let lowercasedName = name.lowercased()
		if lowercasedName.hasSuffix(".pkg") {
			return 0
		}
		if lowercasedName.hasSuffix(".dmg") {
			return 1
		}
		if lowercasedName.hasSuffix(".zip") {
			return 2
		}
		return Int.max
	}

	func saveDownload(_ source: URL, response: URLResponse?, named name: String, in downloads: URL) throws -> URL {
		guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
			name == (name as NSString).lastPathComponent,
			Self.installerRank(for: name) != Int.max else {
			throw UpdaterError.downloadFailed
		}

		// Installer's metadata reader requires a .pkg suffix. Stage under the real asset name.
		let staging = downloads.appendingPathComponent(".SnapFlow-" + UUID().uuidString, isDirectory: true)
		try fileManager.createDirectory(at: staging, withIntermediateDirectories: false)
		defer { try? fileManager.removeItem(at: staging) }
		let staged = staging.appendingPathComponent(name)
		try fileManager.moveItem(at: source, to: staged)
		let validator = Process()
		switch staged.pathExtension.lowercased() {
		case "pkg":
			validator.executableURL = URL(fileURLWithPath: "/usr/sbin/installer")
			validator.arguments = ["-pkginfo", "-pkg", staged.path]
		case "dmg":
			validator.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
			validator.arguments = ["imageinfo", "-format", staged.path]
		case "zip":
			validator.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
			validator.arguments = ["-tqq", staged.path]
		default:
			throw UpdaterError.downloadFailed
		}
		validator.standardInput = FileHandle.nullDevice
		validator.standardOutput = FileHandle.nullDevice
		validator.standardError = FileHandle.nullDevice
		try validator.run()
		validator.waitUntilExit()
		guard validator.terminationStatus == 0 else { throw UpdaterError.downloadFailed }

		return try unusedDestination(downloads.appendingPathComponent(name)) { destination in
			try fileManager.moveItem(at: staged, to: destination)
		}
	}

	private func unusedDestination(_ preferred: URL, create: (URL) throws -> Void) throws -> URL {
		var destination = preferred
		var copy = 1
		while true {
			do {
				try create(destination)
				return destination
			} catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError {
				copy += 1
				let ext = preferred.pathExtension
				let base = preferred.deletingPathExtension().lastPathComponent
				let name = "\(base) (\(copy))" + (ext.isEmpty ? "" : "." + ext)
				destination = preferred.deletingLastPathComponent().appendingPathComponent(name)
			}
		}
	}

	func makeExtractionDirectory() throws -> URL {
		let directory = fileManager.temporaryDirectory.appendingPathComponent("SnapFlow-update-" + UUID().uuidString, isDirectory: true)
		try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
		return directory
	}

	private func complete<Value>(
		_ result: Result<Value, Error>,
		completion: @escaping (Result<Value, Error>) -> Void
	) {
		DispatchQueue.main.async {
			completion(result)
		}
	}
}
#endif
