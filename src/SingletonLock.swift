import Foundation

final class SingletonLock {
	enum Error: LocalizedError {
		case instanceAlreadyRunning
		case lockFileError(String)

		var errorDescription: String? {
			switch self {
			case .instanceAlreadyRunning:
				return "An instance of menuanywhere is already running."
			case let .lockFileError(message):
				return message
			}
		}
	}

	private let lockFileDescriptor: CInt

	init() throws {
		let lockFilePath = NSTemporaryDirectory().appending("com.acsandmann.menuanywhere.lock")
		let fd = open(lockFilePath, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
		if fd == -1 {
			throw Error.lockFileError(String(cString: strerror(errno)))
		}

		if flock(fd, LOCK_EX | LOCK_NB) == -1 {
			let err = errno
			close(fd)
			guard err == EWOULDBLOCK else {
				throw Error.lockFileError(
					"Failed to acquire lock: \(String(cString: strerror(err)))"
				)
			}
			throw Error.instanceAlreadyRunning
		}

		lockFileDescriptor = fd
	}

	deinit {
		close(lockFileDescriptor)
	}
}
