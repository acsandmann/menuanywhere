import Cocoa

enum AccessibilityManager {
	private static let axMessagingTimeout: Float = 1.5

	static func ensurePermissions() {
		let options =
			[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
		if AXIsProcessTrustedWithOptions(options) {
			AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), axMessagingTimeout)
			return
		}

		print("Waiting for accessibility permissions...")
		Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { timer in
			if AXIsProcessTrusted() {
				print("Permissions granted, restarting...")
				timer.invalidate()
				NSApplication.shared.terminate(nil)
			}
		}
	}
}
