import Carbon

final class HotKeyManager {
	static let signature: OSType = 0x4D62_6172 // "Mbar"
	static let hotKeyID = EventHotKeyID(signature: signature, id: 1)
	private static let eventType = EventTypeSpec(
		eventClass: OSType(kEventClassKeyboard),
		eventKind: UInt32(kEventHotKeyPressed)
	)

	private var hotKeyRef: EventHotKeyRef?
	private var eventHandlerRef: EventHandlerRef?

	var onActivated: ((EventTime) -> Void)?

	deinit {
		cleanup()
	}

	@discardableResult
	func setup() -> Bool {
		cleanup()

		let config = HotKeyConfig.load()

		guard let keyCode = KeyMappings.keys[config.key.lowercased()] else {
			print("Unknown key: \(config.key)")
			return false
		}

		var modifiers: UInt32 = 0
		for name in config.modifiers {
			guard let flag = KeyMappings.modifiers[name.lowercased()] else {
				print("Unknown modifier: \(name)")
				return false
			}
			modifiers |= flag
		}

		guard setupEventHandler(), registerHotKey(keyCode: keyCode, modifiers: modifiers) else {
			cleanup()
			return false
		}
		return true
	}

	func cleanup() {
		if let ref = hotKeyRef {
			UnregisterEventHotKey(ref)
			hotKeyRef = nil
		}
		if let handler = eventHandlerRef {
			RemoveEventHandler(handler)
			eventHandlerRef = nil
		}
	}

	private func registerHotKey(keyCode: UInt32, modifiers: UInt32) -> Bool {
		RegisterEventHotKey(
			keyCode, modifiers, Self.hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef
		) == noErr
	}

	private func setupEventHandler() -> Bool {
		let context = Unmanaged.passUnretained(self).toOpaque()
		var eventType = Self.eventType
		return InstallEventHandler(
			GetApplicationEventTarget(), hotKeyHandler, 1, &eventType, context, &eventHandlerRef
		) == noErr
	}

	fileprivate func handlePress(eventTime: EventTime) {
		onActivated?(eventTime)
	}
}

private func hotKeyHandler(
	nextHandler _: EventHandlerCallRef?,
	theEvent: EventRef?,
	userData: UnsafeMutableRawPointer?
) -> OSStatus {
	guard let userData, let event = theEvent else {
		return OSStatus(eventNotHandledErr)
	}

	var hotKeyID = EventHotKeyID()

	guard
		GetEventParameter(
			event, EventParamName(kEventParamDirectObject),
			EventParamType(typeEventHotKeyID), nil,
			MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
		) == noErr,
		hotKeyID.signature == HotKeyManager.signature,
		hotKeyID.id == HotKeyManager.hotKeyID.id
	else {
		return OSStatus(eventNotHandledErr)
	}

	let eventTime = GetEventTime(event)
	let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
	if Thread.isMainThread {
		manager.handlePress(eventTime: eventTime)
	} else {
		DispatchQueue.main.async { manager.handlePress(eventTime: eventTime) }
	}
	return noErr
}
