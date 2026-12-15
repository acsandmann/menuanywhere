import Cocoa

setvbuf(stdout, nil, _IOLBF, 0)

do {
	let singletonLock = try SingletonLock()

	let app = MenuAnywhereApplication.shared
	app.setActivationPolicy(.accessory)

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
