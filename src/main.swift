import Cocoa

do {
	let singletonLock = try SingletonLock()

	let app = NSApplication.shared
	app.setActivationPolicy(.accessory)

	AccessibilityManager.ensurePermissions()

	let delegate = AppDelegate(singletonLock: singletonLock)
	app.delegate = delegate

	print("Starting menuanywhere...")
	withExtendedLifetime(delegate) {
		app.run()
	}
} catch SingletonLock.Error.instanceAlreadyRunning {
	print(
		"menuanywhere is already running. please close the existing instance before starting a new one."
	)
	exit(0)
} catch {
	print("An error occurred on startup: \(error.localizedDescription)")
	exit(1)
}
