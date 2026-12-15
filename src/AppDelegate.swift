import Carbon
import Cocoa

final class MenuAnywhereApplication: NSApplication {
	var onTrackingEvent: ((NSEvent) -> Bool)?

	override func nextEvent(
		matching mask: NSEvent.EventTypeMask,
		until expiration: Date?,
		inMode mode: RunLoop.Mode,
		dequeue deqFlag: Bool
	) -> NSEvent? {
		guard
			let event = super.nextEvent(
				matching: mask, until: expiration, inMode: mode, dequeue: deqFlag
			)
		else {
			return nil
		}
		if deqFlag, let handler = onTrackingEvent, handler(event) {
			return nil
		}
		return event
	}
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
	private enum MenuState {
		case idle
		case pendingOpen(UInt64)
		case open(NSMenu)
		case closing
	}

	private let singletonLock: SingletonLock
	private let accessibilityManager = AccessibilityManager()
	private let hotKeyManager = HotKeyManager()
	private let menuBuilder = MenuBuilder()
	private var currentApp: NSRunningApplication?
	private var activeMenu: NSMenu?
	private var menuState: MenuState = .idle
	private var openGeneration: UInt64 = 0
	private var lastMenuClosedTime: EventTime = 0
	private let axActionQueue = DispatchQueue(
		label: "com.menuanywhere.axaction", qos: .userInitiated
	)

	private static let axMenuBarAttribute = kAXMenuBarAttribute as CFString
	private static let axPressAction = kAXPressAction as CFString
	private static let appActivationDelay: TimeInterval = 0.1
	private static let hotKeyPressedSubtype: Int16 = 6

	init(singletonLock: SingletonLock) {
		self.singletonLock = singletonLock
		super.init()
	}

	func applicationDidFinishLaunching(_: Notification) {
		accessibilityManager.ensurePermissions()

		hotKeyManager.onActivated = { [weak self] eventTime in
			self?.handleHotKey(eventTime: eventTime)
		}
		_ = hotKeyManager.setup()
		print("Ready! Press hotkey to show menu.")
	}

	private func handleHotKey(eventTime: EventTime) {
		switch menuState {
		case .idle:
			if eventTime > 0, eventTime <= lastMenuClosedTime { return }
			openGeneration &+= 1
			let generation = openGeneration
			menuState = .pendingOpen(generation)
			DispatchQueue.main.async { [weak self] in
				self?.showMenu(at: NSEvent.mouseLocation, generation: generation)
			}
		case .pendingOpen:
			menuState = .idle
		case let .open(menu):
			menuState = .closing
			menu.cancelTracking()
		case .closing:
			break
		}
	}

	private func handleTrackingEvent(_ event: NSEvent) -> Bool {
		let isHotKeyEvent =
			(event.type == .systemDefined && event.subtype.rawValue == Self.hotKeyPressedSubtype)
			|| hotKeyManager.matchesKeyEvent(event)
		guard isHotKeyEvent else { return false }

		switch menuState {
		case let .open(menu):
			menuState = .closing
			menu.cancelTracking()
			return true
		case .closing:
			return true
		case .idle, .pendingOpen:
			return false
		}
	}

	func applicationWillTerminate(_: Notification) {
		accessibilityManager.stopPolling()
		hotKeyManager.cleanup()
		if let menu = activeMenu {
			cleanupMenu(menu)
		}
	}

	private func showMenu(at location: NSPoint, generation: UInt64) {
		guard case let .pendingOpen(pendingGen) = menuState, pendingGen == generation else {
			return
		}

		if !accessibilityManager.isTrusted {
			menuState = .idle
			accessibilityManager.handleUntrustedTrigger()
			return
		}

		if let existing = activeMenu {
			cleanupMenu(existing)
		}

		guard
			let app = NSWorkspace.shared.menuBarOwningApplication
				?? NSWorkspace.shared.frontmostApplication,
			app.processIdentifier != ProcessInfo.processInfo.processIdentifier
		else {
			menuState = .idle
			return
		}

		currentApp = app

		let appElement = AXUIElementCreateApplication(app.processIdentifier)
		var menuBar: AnyObject?
		let axStatus = AXUIElementCopyAttributeValue(appElement, Self.axMenuBarAttribute, &menuBar)

		guard
			axStatus == .success,
			let menuBarElement = menuBar,
			CFGetTypeID(menuBarElement as CFTypeRef) == AXUIElementGetTypeID()
		else {
			print("Failed to get menu bar (AXError \(axStatus.rawValue))")
			currentApp = nil
			menuState = .idle
			if axStatus == .apiDisabled, !accessibilityManager.isTrusted {
				accessibilityManager.handleUntrustedTrigger()
			}
			return
		}

		let axMenuBar = menuBarElement as! AXUIElement

		let items = menuBuilder.buildMenu(
			from: axMenuBar,
			target: self,
			action: #selector(menuAction(_:))
		)
		guard !items.isEmpty else {
			currentApp = nil
			menuState = .idle
			return
		}

		let menu = NSMenu()
		menu.delegate = self
		menu.autoenablesItems = false
		if #available(macOS 15.2, *) {
			menu.automaticallyInsertsWritingToolsItems = false
		}
		items.forEach(menu.addItem)
		activeMenu = menu

		let appInstance = NSApplication.shared as? MenuAnywhereApplication
		appInstance?.onTrackingEvent = { [weak self] event in
			self?.handleTrackingEvent(event) ?? false
		}

		menuState = .open(menu)
		let didSelect = menu.popUp(positioning: nil, at: location, in: nil)
		appInstance?.onTrackingEvent = nil
		lastMenuClosedTime = GetCurrentEventTime()
		menuState = .idle

		if didSelect {
			DispatchQueue.main.async { [weak self] in
				self?.cleanupMenu(menu)
			}
		} else {
			cleanupMenu(menu)
		}
	}

	private func cleanupMenu(_ menu: NSMenu) {
		cleanupMenuItems(menu.items)
		menu.removeAllItems()
		menu.delegate = nil
		menu.axRootElement = nil

		if activeMenu === menu {
			activeMenu = nil
			currentApp = nil
		}
	}

	private func cleanupMenuItems(_ items: [NSMenuItem]) {
		for item in items {
			if let submenu = item.submenu {
				cleanupMenuItems(submenu.items)
				submenu.removeAllItems()
				submenu.delegate = nil
				submenu.axRootElement = nil
			}

			item.representedObject = nil
			item.target = nil
			item.action = nil
		}
	}

	@objc private func menuAction(_ sender: NSMenuItem) {
		guard
			let obj = sender.representedObject,
			CFGetTypeID(obj as CFTypeRef) == AXUIElementGetTypeID(),
			let app = currentApp, !app.isTerminated
		else { return }

		let element = obj as! AXUIElement
		let performPress = { [axActionQueue] in
			axActionQueue.async {
				AXUIElementPerformAction(element, Self.axPressAction)
			}
		}

		if !app.isActive {
			app.activate(options: [])
			DispatchQueue.main.asyncAfter(
				deadline: .now() + Self.appActivationDelay, execute: performPress
			)
		} else {
			DispatchQueue.main.async(execute: performPress)
		}
	}

	func menuNeedsUpdate(_ menu: NSMenu) {
		guard menu !== activeMenu, let axRoot = menu.axRootElement else { return }
		menu.axRootElement = nil

		let items = menuBuilder.buildSubmenu(
			from: axRoot, target: self, action: #selector(menuAction(_:))
		)
		if items.isEmpty {
			let empty = NSMenuItem(title: "(No items)", action: nil, keyEquivalent: "")
			empty.isEnabled = false
			menu.addItem(empty)
		} else {
			items.forEach(menu.addItem)
		}
	}
}
