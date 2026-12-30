import Darwin
import Foundation

/// Estimates the space freed by removing every duplicate except the keeper.
/// Metadata only: file contents are never read.
enum DuplicateSpace {
    private struct CloneKey: Hashable {
        let device: Int32
        let id: UInt64
    }

    private struct Family {
        var count = 0
        let references: Int
        let shared: Int64
        var blocked = false
    }

    /// What APFS reports about a file's storage; nil where the volume doesn't provide it.
    struct Sharing: Equatable {
        let privateSize: Int64
        let clone: UInt64
        let flags: UInt64
        let references: UInt32
    }

    /// The reply is a 4-byte length, then each requested attribute in bit order, packed to 4 bytes. An
    /// `attribute_set_t` would come first only if `ATTR_CMN_RETURNED_ATTRS` were requested, and it isn't.
    static func sharing(of path: String) -> Sharing? {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID
                                    | ATTR_CMNEXT_EXT_FLAGS | ATTR_CMNEXT_CLONE_REFCNT)
        var buffer = [UInt8](repeating: 0, count: 64)
        let status = buffer.withUnsafeMutableBytes { raw in
            getattrlist(path, &list, raw.baseAddress, raw.count,
                        UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW))
        }
        return buffer.withUnsafeBytes { raw in
            guard status == 0, raw.loadUnaligned(as: UInt32.self) >= 32 else { return nil }
            return Sharing(privateSize: raw.loadUnaligned(fromByteOffset: 4, as: Int64.self),
                           clone: raw.loadUnaligned(fromByteOffset: 12, as: UInt64.self),
                           flags: raw.loadUnaligned(fromByteOffset: 20, as: UInt64.self),
                           references: raw.loadUnaligned(fromByteOffset: 28, as: UInt32.self))
        }
    }

    static func reclaimable(_ ordered: [ClutterFile], progress: ScanProgress? = nil) -> Int64 {
        var total: Int64 = 0
        var families: [CloneKey: Family] = [:]

        for file in ordered.dropFirst() {
            if progress?.isCancelled == true { return 0 }
            var info = stat()
            guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_dev == file.device, info.st_ino == file.inode else { continue }

            let allocated = max(0, file.allocatedSize)
            guard let metadata = sharing(of: file.path) else {
                // Volumes without APFS sharing metadata: only hard links are known to share storage.
                if info.st_nlink <= 1 { total += allocated }
                continue
            }
            let privateSize = min(allocated, max(0, metadata.privateSize))
            if info.st_nlink <= 1 { total += privateSize }

            if metadata.flags & UInt64(EF_SHARES_ALL_BLOCKS) != 0, metadata.references > 1 {
                let key = CloneKey(device: file.device, id: metadata.clone)
                if families[key] == nil {
                    families[key] = Family(references: Int(metadata.references), shared: allocated - privateSize)
                }
                families[key]?.count += 1
                if info.st_nlink > 1 { families[key]?.blocked = true }
            }
        }

        // Removing every member of a separate clone family frees its shared blocks once.
        for family in families.values where !family.blocked && family.count == family.references {
            total += family.shared
        }
        return total
    }
}
