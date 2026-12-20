#if !APP_STORE
import Foundation

enum UpdatePayload {
	private static let manager = FileManager.default
	private static let identifier = "com.creazymt.snapflow"
	private static let requirement = [
		"anchor apple generic",
		#"identifier "com.creazymt.snapflow""#,
		"certificate 1[field.1.2.840.113635.100.6.2.6] exists",
		"certificate leaf[field.1.2.840.113635.100.6.1.13] exists",
		#"certificate leaf[subject.OU] = "5QA8A4XUL8""#
	].joined(separator: " and ")

	private struct Failure: LocalizedError {
		let message: String
		init(_ message: String) { self.message = message }
		var errorDescription: String? { message }
	}

	static func prepare(archive: URL, in directory: URL, expectedVersion: String, currentVersion: String) throws -> URL {
		let app = try extract(archive: archive, in: directory)
		do {
			try validate(app: app, expectedVersion: expectedVersion, currentVersion: currentVersion)
			return app
		} catch {
			try? manager.removeItem(at: app)
			throw error
		}
	}

	static func extract(archive: URL, in directory: URL) throws -> URL {
		let work = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try manager.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		defer { try? manager.removeItem(at: work) }
		let destination = directory.appendingPathComponent("payload.app", isDirectory: true)
		let source = work.appendingPathComponent("source", isDirectory: true)
		switch archive.pathExtension.lowercased() {
		case "dmg":
			try manager.createDirectory(at: source, withIntermediateDirectories: false)
			try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", source.path, archive.path], failure: "无法挂载更新磁盘映像。")
			defer {
				if (try? run("/usr/bin/hdiutil", ["detach", source.path], failure: "无法卸载更新磁盘映像。")) == nil {
					try? run("/usr/bin/hdiutil", ["detach", source.path, "-force"], failure: "无法卸载更新磁盘映像。")
				}
			}
			try copyCandidate(in: source, to: destination, work: work)
		case "zip":
			try unpack("/usr/bin/ditto", ["-x", "-k", archive.path, source.path], destination: source)
			try copyCandidate(in: source, to: destination, work: work)
		case "pkg":
			try copyPackage(archive, to: destination, work: work)
		default:
			throw Failure("更新包格式不受支持。")
		}
		return destination
	}

	private static func copyCandidate(in directory: URL, to destination: URL, work: URL) throws {
		if let package = candidate(in: directory, package: true) {
			try copyPackage(package, to: destination, work: work)
		} else {
			try copyApp(in: directory, to: destination)
		}
	}

	private static func copyPackage(_ package: URL, to destination: URL, work: URL) throws {
		let expanded = work.appendingPathComponent("expanded", isDirectory: true)
		try unpack("/usr/sbin/pkgutil", ["--expand-full", package.path, expanded.path], destination: expanded)
		try copyApp(in: expanded, to: destination)
	}

	private static func unpack(_ tool: String, _ arguments: [String], destination: URL) throws {
		// Restrict archive writes even when an entry contains an absolute path or an escaping symlink.
		let profile = #"(version 1)(allow default)(deny file-write*)(allow file-write* (subpath (param "OUTPUT")) (literal "/dev/null"))"#
		guard let parent = realpath(destination.deletingLastPathComponent().path, nil) else {
			throw Failure("无法定位更新暂存目录。")
		}
		defer { free(parent) }
		let output = URL(fileURLWithPath: String(cString: parent)).appendingPathComponent(destination.lastPathComponent)
		try run("/usr/bin/sandbox-exec", ["-D", "OUTPUT=\(output.path)", "-p", profile, tool] + arguments, failure: "无法解开更新包。")
	}

	private static func copyApp(in directory: URL, to destination: URL) throws {
		guard let app = candidate(in: directory, package: false) else { throw Failure("更新包中找不到 SnapFlow.app。") }
		do {
			try manager.copyItem(at: app, to: destination)
		} catch {
			throw Failure("无法暂存更新应用。\(error.localizedDescription)")
		}
	}

	private static func candidate(in directory: URL, package: Bool) -> URL? {
		let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
		guard let items = manager.enumerator(at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return nil }
		for case let item as URL in items {
			guard let values = try? item.resourceValues(forKeys: keys), values.isSymbolicLink != true else {
				items.skipDescendants()
				continue
			}
			if item.pathExtension.lowercased() == "app" {
				items.skipDescendants()
				if !package && item.lastPathComponent == "SnapFlow.app" && values.isDirectory == true { return item }
			}
			if package && item.pathExtension.lowercased() == "pkg" && values.isRegularFile == true { return item }
		}
		return nil
	}

	static func validate(app: URL, expectedVersion: String, currentVersion: String) throws {
		let signatureFailure = "更新应用的开发者签名验证失败。"
		try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--all-architectures", app.path], failure: signatureFailure)
		try run("/usr/bin/codesign", ["--verify", "--all-architectures", "-R=" + requirement, app.path], failure: signatureFailure)
		guard let bundle = Bundle(url: app), bundle.bundleIdentifier == identifier else {
			throw Failure("更新应用的标识与 SnapFlow 不匹配。")
		}
		let version = expectedVersion.first == "v" || expectedVersion.first == "V" ? String(expectedVersion.dropFirst()) : expectedVersion
		guard let actual = bundle.infoDictionary?["CFBundleShortVersionString"] as? String, actual == version,
			version.range(of: #"^[0-9]+(?:\.[0-9]+)*$"#, options: .regularExpression) != nil,
			AppVersion(actual) > AppVersion(currentVersion) else {
			throw Failure("更新应用的版本与发布标签不匹配，或未高于当前版本。")
		}
		#if arch(arm64)
		let architecture = CPU_TYPE_ARM64
		#elseif arch(x86_64)
		let architecture = CPU_TYPE_X86_64
		#endif
		#if arch(arm64) || arch(x86_64)
		guard bundle.executableArchitectures?.contains(NSNumber(value: architecture)) == true else {
			throw Failure("更新应用不支持当前运行的处理器架构。")
		}
		#endif
	}

	private static func run(_ tool: String, _ arguments: [String], failure: String) throws {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: tool)
		process.arguments = arguments
		process.standardInput = FileHandle.nullDevice
		process.standardOutput = FileHandle.nullDevice
		process.standardError = FileHandle.nullDevice
		do { try process.run() } catch { throw Failure(failure) }
		process.waitUntilExit()
		guard process.terminationReason == .exit && process.terminationStatus == 0 else { throw Failure(failure) }
	}
}
#endif
