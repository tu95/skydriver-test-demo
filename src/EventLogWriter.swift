import Darwin
import Foundation

final class EventLogWriter {
    static let defaultPath = "/tmp/skydriver_testdemo_events.log"

    let path: String
    private let queue = DispatchQueue(label: "com.skydriver.testdemo.logwriter")

    init(path: String? = nil) {
        if let explicit = path, !explicit.isEmpty {
            self.path = explicit
        } else if let env = ProcessInfo.processInfo.environment["SKYPRO_E2E_TARGET_LOG"], !env.isEmpty {
            self.path = env
        } else if let envLegacy = ProcessInfo.processInfo.environment["SKYDRIVER_E2E_TARGET_LOG"], !envLegacy.isEmpty {
            self.path = envLegacy
        } else {
            self.path = Self.defaultPath
        }
    }

    /// Truncates the log file in place (preserving inode so external readers/tailers stay attached).
    func reset() {
        queue.sync {
            let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            if fd >= 0 {
                close(fd)
            }
        }
    }

    /// Appends a single newline-terminated UTF-8 line using POSIX O_APPEND.
    func appendLine(_ line: String) {
        let payload = line + "\n"
        queue.sync {
            let fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
            guard fd >= 0 else { return }
            defer { close(fd) }
            payload.utf8CString.withUnsafeBytes { rawBuf in
                // Drop trailing NUL byte from utf8CString
                let count = max(0, rawBuf.count - 1)
                guard count > 0, let base = rawBuf.baseAddress else { return }
                var written = 0
                while written < count {
                    let n = write(fd, base.advanced(by: written), count - written)
                    if n <= 0 {
                        if errno == EINTR { continue }
                        break
                    }
                    written += n
                }
            }
        }
    }
}
