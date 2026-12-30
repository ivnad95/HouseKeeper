import Darwin
import Foundation

/// Small, allocation-light helpers for path strings. All comparisons are component-wise.
public enum PathUtils {
    /// `realpath(3)`; nil if the path (or a component) doesn't exist or can't be resolved.
    public static func realPath(_ path: String) -> String? {
        guard let resolved = Darwin.realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Resolves the longest existing ancestor and appends the remainder unchanged.
    /// Used for paths that may not exist yet (deny rules, fixture roots).
    public static func resolvePartially(_ path: String) -> String {
        var head = normalize(path)
        var tail: [String] = []
        while head != "/" {
            if let real = realPath(head) {
                return tail.isEmpty ? real : join(real, tail.reversed().joined(separator: "/"))
            }
            let slash = head.utf8.lastIndex(of: 0x2F) ?? head.utf8.startIndex
            tail.append(String(head[head.utf8.index(after: slash)...]))
            head = slash == head.utf8.startIndex ? "/" : String(head[..<slash])
            if head.isEmpty { head = "/" }
        }
        return "/" + tail.reversed().joined(separator: "/")
    }

    /// The real location of an item *without* following a final symlink:
    /// `realpath(parent) + "/" + name`.
    public static func location(_ path: String) -> String? {
        let normalized = normalize(path)
        guard normalized != "/" else { return "/" }
        let parent = (normalized as NSString).deletingLastPathComponent
        let name = (normalized as NSString).lastPathComponent
        guard let realParent = realPath(parent.isEmpty ? "/" : parent) else { return nil }
        return join(realParent, name)
    }

    /// Removes `.`/`..`/double slashes and trailing slashes, purely lexically.
    /// (Unlike `standardizingPath`, this never rewrites `/private/var` to `/var`.)
    public static func normalize(_ path: String) -> String {
        if isNormalisedASCII(path) { return path }
        var parts: [Substring] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(component)
            }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Most scanned paths are already normal. Unicode takes the general path because Swift splits on characters.
    private static func isNormalisedASCII(_ path: String) -> Bool {
        let bytes = path.utf8
        guard bytes.first == 0x2F else { return false }
        if bytes.count == 1 { return true }
        var length = 0
        var dots = 0
        var first = true
        for byte in bytes {
            if first { first = false; continue }
            if byte >= 0x80 { return false }
            if byte == 0x2F {
                if length == 0 || (dots == length && length <= 2) { return false }
                length = 0
                dots = 0
            } else {
                length += 1
                if byte == 0x2E { dots += 1 }
            }
        }
        return length > 0 && !(dots == length && length <= 2)
    }

    public static func join(_ base: String, _ name: String) -> String {
        base == "/" ? "/" + name : base + "/" + name
    }

    /// True when `path` equals `ancestor` or lies below it.
    public static func isInside(_ path: String, _ ancestor: String, caseInsensitive: Bool = false) -> Bool {
        let p = caseInsensitive ? path.lowercased() : path
        let a = caseInsensitive ? ancestor.lowercased() : ancestor
        return isInsideFolded(p, a, bothASCII: isASCII(p) && isASCII(a))
    }

    /// M26 P4: `isInside` for two paths already in the same case, without allocating. For ASCII strings a byte
    /// comparison is exactly what String equality means; anything else takes String's own (canonical) operators.
    static func isInsideFolded(_ path: String, _ ancestor: String, bothASCII: Bool) -> Bool {
        guard bothASCII else {
            if ancestor == "/" { return path.hasPrefix("/") }
            return path == ancestor || path.hasPrefix(ancestor + "/")
        }
        let p = path.utf8, a = ancestor.utf8
        let slash: UInt8 = 0x2F
        if a.count == 1, a.first == slash { return p.first == slash }
        guard p.count >= a.count, p.starts(with: a) else { return false }
        return p.count == a.count || p[p.index(p.startIndex, offsetBy: a.count)] == slash
    }

    static func isASCII(_ string: String) -> Bool { string.utf8.allSatisfy { $0 < 0x80 } }

    /// True when `path` lies strictly below `ancestor`.
    public static func isStrictlyInside(_ path: String, _ ancestor: String, caseInsensitive: Bool = false) -> Bool {
        isInside(path, ancestor, caseInsensitive: caseInsensitive)
            && (caseInsensitive ? path.lowercased() != ancestor.lowercased() : path != ancestor)
    }

    /// `errno` of `lstat`, or 0 if the path exists.
    public static func lstatError(_ path: String) -> Int32 {
        var st = stat()
        return lstat(path, &st) == 0 ? 0 : errno
    }

    public static func isPermissionError(_ code: Int32) -> Bool { code == EACCES || code == EPERM }

    /// File systems whose inode numbers and volume UUIDs stay stable across remounts (`statfs` type names).
    public static let trustedFileSystems: Set<String> = ["apfs", "hfs"]

    /// "apfs", "hfs", "exfat", "smbfs"…
    public static func fileSystemType(_ path: String) -> String? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        return withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// Persistent volume UUID for `path` when it lives on a trusted file system (APFS or HFS+).
    public static func persistentVolumeUUID(for path: String) -> String? {
        guard let type = fileSystemType(path), trustedFileSystems.contains(type) else { return nil }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    /// Confirms a trashed item still matches what Housekeeper moved, tolerating APFS/HFS+ `st_dev` renumbering across remounts.
    public static func matchesTrashedIdentity(trashedPath: String, info: stat, device: UInt64?, inode: UInt64?,
                                              volumeUUID: String?) -> Bool {
        if let inode, UInt64(info.st_ino) != inode { return false }
        if let volumeUUID {
            let parent = (trashedPath as NSString).deletingLastPathComponent
            return persistentVolumeUUID(for: parent.isEmpty ? "/" : parent) == volumeUUID
        }
        if let device { return UInt64(info.st_dev) == device }
        return true
    }
}

extension PathUtils {
    /// Keeps the shortest spelling of each path and drops paths below another kept path.
    /// Normalised depth puts every parent before its children, whatever spelling the caller used.
    static func outermost<T>(_ items: [T], url: (T) -> URL) -> [T] {
        guard !items.isEmpty else { return [] }
        var entries = items.enumerated().map { index, item -> (item: T, depth: Int, length: Int, index: Int, path: String) in
            let original = url(item).path
            let path = normalize(original)
            var depth = 0
            if path != "/" {
                for byte in path.utf8 where byte == 0x2F { depth += 1 }
            }
            return (item, depth, original.count, index, path)
        }
        entries.sort {
            if $0.depth != $1.depth { return $0.depth < $1.depth }
            if $0.length != $1.length { return $0.length < $1.length }
            return $0.index < $1.index
        }

        var keptPaths = Set<String>()
        keptPaths.reserveCapacity(entries.count)
        var kept: [T] = []
        kept.reserveCapacity(entries.count)
        // Whether a folder, or one above it, is kept. Sibling items share these folders.
        var covered: [String: Bool] = [:]

        for entry in entries {
            let path = entry.path
            var ancestor = parentPath(path)
            var nested = false
            var chain: [String] = []
            while ancestor.utf8.count > 1 {
                if let cached = covered[ancestor] {
                    nested = cached
                    break
                }
                chain.append(ancestor)
                if keptPaths.contains(ancestor) {
                    nested = true
                    break
                }
                ancestor = parentPath(ancestor)
            }
            for folder in chain { covered[folder] = nested }
            if nested || !keptPaths.insert(path).inserted { continue }
            kept.append(entry.item)
        }
        return kept
    }

    /// Parent of a normalised absolute path.
    private static func parentPath(_ path: String) -> String {
        let bytes = path.utf8
        guard let slash = bytes.lastIndex(of: 0x2F) else { return "" }
        if slash == bytes.startIndex { return "/" }
        return String(path[..<slash])
    }
}
