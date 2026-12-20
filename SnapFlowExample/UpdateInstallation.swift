#if !APP_STORE
import Darwin
import Foundation

enum UpdateInstallation {
	/// The caller owns a unique temporary staging directory and has verified the candidate's signature.
	static func installAndScheduleRelaunch(candidate: URL, destination: URL, staging: URL, currentPID: Int32) throws {
		let files = FileManager.default
		let target = destination.resolvingSymlinksInPath().standardizedFileURL
		let scratch = staging.resolvingSymlinksInPath().standardizedFileURL
		let temporaryRoot = files.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
		guard currentPID > 1, target.pathExtension.lowercased() == "app",
			scratch.path.hasPrefix(temporaryRoot.path + "/"),
			!target.path.hasPrefix(scratch.path + "/"), target.path != scratch.path,
			!scratch.path.hasPrefix(target.path + "/") else {
			throw installationError("更新目录或应用位置无效。")
		}

		// Both sides of RENAME_SWAP must be on the installation volume.
		let work = target.deletingLastPathComponent().appendingPathComponent(".SnapFlow-update-" + UUID().uuidString)
		let backup = work.appendingPathComponent("Previous.app")
		var keepBackup = false
		do {
			try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
			defer { if !keepBackup { try? files.removeItem(at: work) } }
			try files.copyItem(at: candidate, to: backup)
			let candidateNumber = try fileNumber(backup)
			let previousNumber = try fileNumber(target)
			try swap(backup, target)
			keepBackup = true

			let helper = Process()
			helper.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
			helper.arguments = ["-l", "JavaScript", "-e", relaunchScript, String(currentPID), target.path,
								work.path, candidateNumber, previousNumber, String(RENAME_SWAP)]
			helper.standardInput = FileHandle.nullDevice
			helper.standardOutput = FileHandle.nullDevice
			helper.standardError = FileHandle.nullDevice
			do {
				try helper.run()
			} catch {
				try swap(backup, target)
				keepBackup = false
				throw error
			}
			try? files.removeItem(at: scratch)
		} catch {
			let detail = keepBackup ? "旧版本保存在 \(backup.path)。" : ""
			throw installationError("无法在 \(target.path) 完成更新。请确认当前账户可以修改该位置，并从可写磁盘运行应用。\(detail)\n\(error.localizedDescription)")
		}
	}

	private static func installationError(_ message: String) -> NSError {
		NSError(domain: "SnapFlow.UpdateInstallation", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
	}

	private static func fileNumber(_ url: URL) throws -> String {
		let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
		guard attributes[.type] as? FileAttributeType == .typeDirectory,
			let number = attributes[.systemFileNumber] as? NSNumber else {
			throw installationError("无法识别应用目录 \(url.path)。")
		}
		return number.stringValue
	}

	private static func swap(_ left: URL, _ right: URL) throws {
		guard renamex_np(left.path, right.path, UInt32(RENAME_SWAP)) == 0 else {
			throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
		}
	}

	// The system interpreter survives the app's exit. Paths are argv values, never script source.
	// Keep the old bundle until Launch Services confirms which bundle it actually started.
	private static let relaunchScript = """
	ObjC.import('AppKit');
	ObjC.bindFunction('kill', ['int', ['int', 'int']]);
	ObjC.bindFunction('renamex_np', ['int', ['char *', 'char *', 'unsigned int']]);
	function run(args) {
		const [pid, target, work, newNumber, oldNumber, swapFlag] = args;
		const files = $.NSFileManager.defaultManager;
		const backup = work + '/Previous.app';
		const url = $.NSURL.fileURLWithPath(target);
		function fileNumber(path) {
			const attrs = files.attributesOfItemAtPathError(path, null);
			return attrs.isNil() ? '' : attrs.objectForKey($.NSFileSystemFileNumber).stringValue.js;
		}
		function launch() {
			const app = $.NSWorkspace.sharedWorkspace.launchApplicationAtURLOptionsConfigurationError(
				url, $.NSWorkspaceLaunchNewInstance, $.NSDictionary.dictionary, null);
			return !app.isNil() && app.bundleURL.URLByResolvingSymlinksInPath.path.js === target;
		}
		function cleanup() {
			if (!files.removeItemAtPathError(work, null)) {
				// Installer packages can leave root-owned contents. Finder can trash their enclosing folder.
				files.trashItemAtURLResultingItemURLError($.NSURL.fileURLWithPath(work), null, null);
			}
		}
		for (let i = 0; i < 300 && $.kill(Number(pid), 0) === 0; ++i) {
			$.NSThread.sleepForTimeInterval(0.1);
		}
		const exited = $.kill(Number(pid), 0) !== 0;
		if (fileNumber(target) !== newNumber || fileNumber(backup) !== oldNumber) {
			$.NSLog($('SnapFlow update: installation changed before relaunch, backup at ' + backup));
			return;
		}
		try {
			if (exited && launch()) {
				cleanup();
				return;
			}
		} catch (error) {
			$.NSLog($('SnapFlow relaunch failed: ' + error));
		}
		if ($.renamex_np(target, backup, Number(swapFlag)) === 0) {
			cleanup();
			if (exited) launch();
			$.NSLog($('SnapFlow update: restored previous version at ' + target));
		} else {
			$.NSLog($('SnapFlow update: could not restore backup at ' + backup));
		}
	}
	"""
}
#endif
