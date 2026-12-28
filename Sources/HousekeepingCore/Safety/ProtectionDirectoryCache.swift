import Darwin
import Foundation

/// Summarises directory entries whose names can't be checked by looking up one fixed path.
/// Cached results are invalidated whenever the directory changes.
final class ProtectionDirectoryCache: @unchecked Sendable {
    static let shared = ProtectionDirectoryCache()

    struct Info: Sendable {
        var keepMarker = false
        var projectBundle = false
    }

    private struct Entry {
        let signature: Signature
        let info: Info
    }

    private struct Signature: Equatable {
        let device: dev_t
        let inode: ino_t
        let modified: Int
        let modifiedNanos: Int
        let changed: Int
        let changedNanos: Int

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
            modified = info.st_mtimespec.tv_sec
            modifiedNanos = info.st_mtimespec.tv_nsec
            changed = info.st_ctimespec.tv_sec
            changedNanos = info.st_ctimespec.tv_nsec
        }
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    func read(_ folder: String) -> Info {
        var info = stat()
        guard stat(folder, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_flags & UInt32(SF_DATALESS) == 0 else { return Info() }
        let signature = Signature(info)
        if let cached = lock.withLock({ entries[folder] }), cached.signature == signature {
            return cached.info
        }

        guard let directory = opendir(folder) else { return Info() }
        defer { closedir(directory) }
        var result = Info()
        var complete = true
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { complete = false }
                break
            }
            let length = Int(entry.pointee.d_namlen)
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: UInt8.self, capacity: length) { bytes in
                    // Only decode names that could be a keep marker or an Xcode bundle.
                    let first = length > 0 ? bytes[0] : 0
                    let marker = (length == 13 || length == 15 || length == 17)
                        && (first == 0x2E || first == 0x44 || first == 0x64)
                    let project = length > 3 && UnsafeBufferPointer(start: bytes, count: length).contains(0x2E)
                    guard marker || project else { return "" }
                    return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
                }
            }
            if name.isEmpty { continue }
            if ProjectProtection.isKeepMarker(name) { result.keepMarker = true }
            if !result.projectBundle {
                let lower = name.lowercased()
                if [".csproj", ".fsproj", ".vbproj", ".uproject"].contains(where: { lower.hasSuffix($0) }) {
                    result.projectBundle = true
                } else if lower.hasSuffix(".xcodeproj") || lower.hasSuffix(".xcworkspace") {
                    let type = entry.pointee.d_type
                    if type == DT_DIR {
                        result.projectBundle = true
                    } else if type == DT_UNKNOWN {
                        result.projectBundle = PathUtils.isDirectory(PathUtils.join(folder, name))
                    }
                }
            }
            if result.keepMarker && result.projectBundle { break }
        }
        if complete {
            lock.withLock {
                if entries.count >= 4096 { entries.removeAll(keepingCapacity: true) }
                entries[folder] = Entry(signature: signature, info: result)
            }
        }
        return result
    }
}
