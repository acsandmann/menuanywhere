import Carbon
import Cocoa

final class HotKeyManager {
	static let signature: OSType = 0x4D62_6172 // "Mbar"
	static let hotKeyID = EventHotKeyID(signature: signature, id: 1)
	private static let relevantModifiers: NSEvent.ModifierFlags = [
		.command, .control, .option, .shift,
	]
	private static let eventType = EventTypeSpec(
		eventClass: OSType(kEventClassKeyboard),
		eventKind: UInt32(kEventHotKeyPressed)
	)

	private var hotKeyRef: EventHotKeyRef?
	private var eventHandlerRef: EventHandlerRef?
	private var registeredKeyCode: UInt16?
	private var registeredModifierFlags: NSEvent.ModifierFlags = []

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

		registeredKeyCode = UInt16(keyCode)
		registeredModifierFlags = Self.eventModifierFlags(fromCarbon: modifiers)
		return true
	}

	func matchesKeyEvent(_ event: NSEvent) -> Bool {
		guard
			event.type == .keyDown,
			!event.isARepeat,
			let keyCode = registeredKeyCode,
			event.keyCode == keyCode
		else {
			return false
		}
		return event.modifierFlags.intersection(Self.relevantModifiers) == registeredModifierFlags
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
		registeredKeyCode = nil
		registeredModifierFlags = []
	}

	private static func eventModifierFlags(fromCarbon modifiers: UInt32) -> NSEvent.ModifierFlags {
		var flags: NSEvent.ModifierFlags = []
		if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
		if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
		if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
		if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
		return flags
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
