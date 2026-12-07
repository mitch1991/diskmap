import Foundation

/// Read-only disk scanner. Walks a folder tree with fts(3), counting allocated
/// blocks like `du -x` (stays on one volume, counts hard links once) and
/// returns every folder at least `minBytes` big.
final class Scanner {
    struct Progress { var folders = 0; var files = 0; var bytes: Int64 = 0; var current = "" }
    struct Result {
        var root: String
        var entries: [(String, Int64)]   // folder path, allocated bytes
        var folders: Int
        var files: Int
        var unreadable: Int
        var seconds: Double
    }

    private(set) var cancelled = false
    func cancel() { cancelled = true }

    func scan(root: String, minBytes: Int64, progress: @escaping (Progress) -> Void) -> Result? {
        let start = Date()
        var p = Progress()
        var entries: [(String, Int64)] = []
        // One frame per open folder: its depth and the bytes counted so far.
        var stack: [(level: Int, size: Int64)] = []
        var seenLinks = Set<UInt64>()
        var unreadable = 0
        var lastReport = Date.distantPast

        let cRoot = strdup(root)
        defer { free(cRoot) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cRoot, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return nil }
        defer { fts_close(fts) }

        while let ent = fts_read(fts) {
            if cancelled { return nil }
            let e = ent.pointee
            let info = Int32(e.fts_info)
            var blocks: Int64 = 0
            if let st = e.fts_statp, info != FTS_NS, info != FTS_NSOK {
                blocks = Int64(st.pointee.st_blocks) * 512
                if info == FTS_F && st.pointee.st_nlink > 1 {
                    let key = (UInt64(UInt32(bitPattern: st.pointee.st_dev)) << 48) ^ UInt64(st.pointee.st_ino)
                    if !seenLinks.insert(key).inserted { blocks = 0 }
                }
            }
            let level = Int(e.fts_level)
            // Close a folder: pop its frame, add it to the parent, keep it if big enough.
            func close(_ extra: Int64) {
                guard let top = stack.last, top.level == level else {
                    if !stack.isEmpty { stack[stack.count - 1].size += extra }
                    return
                }
                stack.removeLast()
                let size = top.size + extra
                if !stack.isEmpty { stack[stack.count - 1].size += size }
                if size >= minBytes || level == 0 { entries.append((String(cString: e.fts_path), size)) }
            }
            switch info {
            case FTS_D:
                stack.append((level, blocks))
                p.folders += 1
            case FTS_DP:
                close(0)
            case FTS_DNR:
                // A folder macOS won't let us open. fts reports it after FTS_D *instead of*
                // FTS_DP, so close its frame here or every total above it goes wrong.
                unreadable += 1
                close(0)
            case FTS_ERR, FTS_NS:
                unreadable += 1
                if !stack.isEmpty { stack[stack.count - 1].size += blocks }
            case FTS_DC:
                break
            default: // files, symlinks, others
                p.files += 1
                p.bytes += blocks
                if !stack.isEmpty { stack[stack.count - 1].size += blocks }
            }
            let now = Date()
            if now.timeIntervalSince(lastReport) > 0.15 {
                lastReport = now
                p.current = String(cString: e.fts_path)
                progress(p)
            }
        }
        return Result(root: root, entries: entries, folders: p.folders, files: p.files,
                      unreadable: unreadable, seconds: Date().timeIntervalSince(start))
    }
}

struct DiskStats {
    var name: String
    var capacity: Int64
    var free: Int64

    static func current() -> DiskStats {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey,
                                         .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        let v = try? url.resourceValues(forKeys: keys)
        let cap = Int64(v?.volumeTotalCapacity ?? 0)
        // "Important usage" includes purgeable space macOS can free on demand, like Finder shows.
        let free = v?.volumeAvailableCapacityForImportantUsage ?? Int64(v?.volumeAvailableCapacity ?? 0)
        return DiskStats(name: v?.volumeName ?? "Macintosh HD", capacity: cap, free: free)
    }
}
