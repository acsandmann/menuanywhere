import Cocoa

final class AccessibilityManager {
	private static let axMessagingTimeout: Float = 1.5
	private static let pollInterval: TimeInterval = 2.5

	private var pollTimer: Timer?
	private var isShowingAlert = false

	var isTrusted: Bool {
		AXIsProcessTrusted()
	}

	func ensurePermissions() {
		if promptIfNeeded() {
			configureTimeout()
			return
		}

		print("Waiting for accessibility permissions for \(executablePath)...")
		startPolling()
	}

	@discardableResult
	func promptIfNeeded() -> Bool {
		let options =
			[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
		return AXIsProcessTrustedWithOptions(options)
	}

	func handleUntrustedTrigger() {
		if promptIfNeeded() {
			stopPolling()
			configureTimeout()
			return
		}

		print(
			"Accessibility permission required. Grant access in System Settings -> Privacy & Security -> Accessibility for: \(executablePath)"
		)
		startPolling()
		presentPermissionAlertIfNeeded()
	}

	func stopPolling() {
		pollTimer?.invalidate()
		pollTimer = nil
	}

	private var executablePath: String {
		Bundle.main.executablePath ?? CommandLine.arguments.first ?? "menuanywhere"
	}

	private func configureTimeout() {
		AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.axMessagingTimeout)
	}

	private func startPolling() {
		guard pollTimer == nil else { return }
		let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
			guard let self else { return }
			if AXIsProcessTrusted() {
				print("Accessibility permissions granted.")
				self.stopPolling()
				self.configureTimeout()
			}
		}
		RunLoop.main.add(timer, forMode: .common)
		pollTimer = timer
	}

	private func presentPermissionAlertIfNeeded() {
		guard !isShowingAlert else { return }
		isShowingAlert = true
		defer { isShowingAlert = false }

		if #available(macOS 14.0, *) {
			NSApplication.shared.activate()
		} else {
			NSApplication.shared.activate(ignoringOtherApps: true)
		}

		let alert = NSAlert()
		alert.messageText = "Accessibility Permission Required"
		alert.informativeText =
			"Enable menuanywhere in System Settings → Privacy & Security → Accessibility:\n\n\(executablePath)"
		alert.alertStyle = .warning
		alert.addButton(withTitle: "Open Accessibility Settings")
		alert.addButton(withTitle: "Cancel")

		if alert.runModal() == .alertFirstButtonReturn {
			openAccessibilitySettings()
		}
	}

	private func openAccessibilitySettings() {
		let urls = [
			"x-apple.systemsettings:com.apple.preference.security?Privacy_Accessibility",
			"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
		]
		for urlString in urls {
			if let url = URL(string: urlString), NSWorkspace.shared.open(url) {
				return
			}
		}
	}
}
