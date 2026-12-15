import Cocoa
import ObjectiveC

final class MenuBuilder {
	private static let topLevelAttributes: CFArray = [
		kAXTitleAttribute as CFString,
		kAXRoleAttribute as CFString,
		kAXRoleDescriptionAttribute as CFString,
		kAXEnabledAttribute as CFString,
		kAXChildrenAttribute as CFString,
	] as CFArray

	private static let submenuAttributes: CFArray = [
		kAXTitleAttribute as CFString,
		kAXRoleAttribute as CFString,
		kAXEnabledAttribute as CFString,
		kAXChildrenAttribute as CFString,
		kAXMenuItemMarkCharAttribute as CFString,
		kAXMenuItemCmdCharAttribute as CFString,
		kAXMenuItemCmdModifiersAttribute as CFString,
	] as CFArray

	private let boldAttributes: [NSAttributedString.Key: Any] = [
		.font: NSFontManager.shared.convert(
			NSFont.menuFont(ofSize: NSFont.systemFontSize),
			toHaveTrait: .boldFontMask
		),
	]

	func buildMenu(from element: AXUIElement, target: AnyObject?, action: Selector?) -> [NSMenuItem]
	{
		autoreleasepool {
			buildMenuItems(from: element, target: target, action: action, isSubmenu: false)
		}
	}

	func buildSubmenu(from element: AXUIElement, target: AnyObject?, action: Selector?)
		-> [NSMenuItem]
	{
		autoreleasepool {
			buildMenuItems(from: element, target: target, action: action, isSubmenu: true)
		}
	}

	private func buildMenuItems(
		from element: AXUIElement, target: AnyObject?, action: Selector?, isSubmenu: Bool
	) -> [NSMenuItem] {
		guard let children = element.getChildren() else { return [] }

		let attributeKeys = isSubmenu ? Self.submenuAttributes : Self.topLevelAttributes
		let expectedCount = CFArrayGetCount(attributeKeys)

		var items: [NSMenuItem] = []
		items.reserveCapacity(children.count)

		var appleItem: NSMenuItem?
		var isFirst = true
		var needsSeparator = false

		for child in children {
			autoreleasepool {
				guard
					let values = child.getMultipleAttributes(
						attributeKeys, expectedCount: expectedCount
					)
				else {
					return
				}

				let title = values[0] as? String ?? ""
				let role = values[1] as? String ?? ""

				if title.isEmpty || role == "AXSeparator" {
					needsSeparator = true
					return
				}

				let isEnabled: Bool
				let subChildren: [AXUIElement]?
				let mark: String?
				let cmd: String?
				let mods: Int?
				let isApple: Bool

				if isSubmenu {
					isEnabled = values[2] as? Bool ?? true
					subChildren = values[3] as? [AXUIElement]
					mark = values[4] as? String
					cmd = values[5] as? String
					mods = values[6] as? Int
					isApple = false
				} else {
					let roleDescription = values[2] as? String
					isEnabled = values[3] as? Bool ?? true
					subChildren = values[4] as? [AXUIElement]
					mark = nil
					cmd = nil
					mods = nil
					isApple = title == "Apple" || roleDescription == "Apple menu"
				}

				let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
				item.isEnabled = isEnabled

				if let mark, !mark.isEmpty {
					item.state = mark == "✓" ? .on : (mark == "•" ? .mixed : .off)
				}

				if let cmd, !cmd.isEmpty {
					item.keyEquivalent = cmd.lowercased()
					item.keyEquivalentModifierMask = .fromAXModifiers(mods)
				}

				let hasSubmenu = attachSubmenu(
					to: item, subChildren: subChildren, delegate: target as? NSMenuDelegate
				)

				if !hasSubmenu, isEnabled {
					item.representedObject = child
					item.target = target
					item.action = action
				}

				if !isSubmenu, isFirst || isApple {
					item.attributedTitle = NSAttributedString(
						string: title, attributes: boldAttributes
					)
					if !isApple {
						isFirst = false
					}
				}

				if isApple {
					appleItem = item
					return
				}

				if needsSeparator, !items.isEmpty {
					items.append(.separator())
					needsSeparator = false
				}

				items.append(item)
			}
		}

		if let apple = appleItem {
			if !items.isEmpty, items.last?.isSeparatorItem == false {
				items.append(.separator())
			}
			items.append(apple)
		}

		return items
	}

	private func attachSubmenu(
		to item: NSMenuItem,
		subChildren: [AXUIElement]?,
		delegate: NSMenuDelegate?
	) -> Bool {
		guard
			let firstSub = subChildren?.first,
			let subRole = firstSub.getRole(),
			subRole == "AXMenu"
		else {
			return false
		}

		let submenu = NSMenu(title: item.title)
		submenu.autoenablesItems = false
		if #available(macOS 15.2, *) {
			submenu.automaticallyInsertsWritingToolsItems = false
		}
		submenu.delegate = delegate
		submenu.axRootElement = firstSub
		item.submenu = submenu

		return true
	}
}

private var kAXRootElementAssociatedKey: UInt8 = 0

extension NSMenu {
	var axRootElement: AXUIElement? {
		get {
			guard
				let obj = objc_getAssociatedObject(self, &kAXRootElementAssociatedKey),
				CFGetTypeID(obj as CFTypeRef) == AXUIElementGetTypeID()
			else {
				return nil
			}
			return (obj as! AXUIElement)
		}
		set {
			objc_setAssociatedObject(
				self, &kAXRootElementAssociatedKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC
			)
		}
	}
}

extension AXUIElement {
	private static let axRoleAttribute = kAXRoleAttribute as CFString
	private static let axChildrenAttribute = kAXChildrenAttribute as CFString

	func getRole() -> String? {
		var value: AnyObject?
		guard AXUIElementCopyAttributeValue(self, Self.axRoleAttribute, &value) == .success else {
			return nil
		}
		return value as? String
	}

	func getChildren() -> [AXUIElement]? {
		var value: AnyObject?
		guard
			AXUIElementCopyAttributeValue(self, Self.axChildrenAttribute, &value) == .success,
			let children = value as? [AXUIElement], !children.isEmpty
		else {
			return nil
		}
		return children
	}

	func getMultipleAttributes(_ attrs: CFArray, expectedCount: Int) -> [Any]? {
		var values: CFArray?
		let options = AXCopyMultipleAttributeOptions(rawValue: 0)

		guard
			AXUIElementCopyMultipleAttributeValues(self, attrs, options, &values) == .success,
			let results = values as? [Any], results.count == expectedCount
		else {
			return nil
		}

		return results
	}
}

extension NSEvent.ModifierFlags {
	// AXMenuItemModifiers (AXAttributeConstants.h)
	static func fromAXModifiers(_ maybeMods: Int?) -> NSEvent.ModifierFlags {
		guard let mods = maybeMods else { return [.command] }
		var flags: NSEvent.ModifierFlags = []
		if mods & 1 != 0 { flags.insert(.shift) }
		if mods & 2 != 0 { flags.insert(.option) }
		if mods & 4 != 0 { flags.insert(.control) }
		if mods & 8 == 0 { flags.insert(.command) }
		if mods & 16 != 0 { flags.insert(.function) }
		return flags
	}
}
