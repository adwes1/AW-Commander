import Foundation
import Darwin

public struct TransferStats {
    public var bytes: Int64 = 0
    public var cloned: Int64 = 0
    public internal(set) var total: Int64?
    public internal(set) var committed: Int64 = 0
    public var processed: Int64 { bytes + cloned }
    public var remaining: Int64? { total.map { max(0, $0 - processed) } }
    public var completed = 0
    public var current = ""
    public init() {}
}

struct CopyError: LocalizedError {
    let errorDescription: String?
    init(_ url: URL, _ reason: String = String(cString: strerror(errno))) {
        errorDescription = "\(url.lastPathComponent) – \(reason)"
    }
}

public final class Transfers {
    private let worker = DispatchQueue(label: "de.aw.commander.transfers", qos: .userInitiated)
    public init() {}

    public func enqueue(_ sources: [URL], to folder: URL, cancelled: @escaping () -> Bool,
                        update: @escaping (TransferStats, Error?, Bool) -> Void) {
        worker.async {
            let copy = Copier(cancelled: cancelled) { update($0, nil, false) }
            do {
                try copy.run(sources, to: folder)
                update(copy.stats, nil, true)
            } catch {
                update(copy.stats, error, true)
            }
        }
    }
}

final class Copier {
    private let cancelled: () -> Bool
    private let progress: (TransferStats) -> Void
    private let allowClone: Bool
    private let capacity = 1024 * 1024
    private lazy var buffer = NSMutableData(length: capacity)!
    private var last = 0.0
    private(set) var stats = TransferStats()

    init(allowClone: Bool = true, cancelled: @escaping () -> Bool,
         progress: @escaping (TransferStats) -> Void) {
        self.allowClone = allowClone
        self.cancelled = cancelled
        self.progress = progress
    }

    private func check(force: Bool = false) throws {
        if cancelled() { throw CancellationError() }
        let now = ProcessInfo.processInfo.systemUptime
        if force || now - last >= 0.1 {
            progress(stats)
            last = now
        }
    }

    // Request sizes in batches on filesystems that support directory bulk reads.
    // The enumerator visits hidden files and packages but never follows links.
    private func measure(_ source: URL) throws -> Int64 {
        stats.current = source.lastPathComponent
        try check()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let top = try source.resourceValues(forKeys: keys)
        if top.isSymbolicLink == true { return 0 }
        if top.isRegularFile == true { return Int64(top.fileSize ?? 0) }
        guard top.isDirectory == true else { return 0 }
        var failure: Error?
        guard let walker = FileManager.default.enumerator(at: source, includingPropertiesForKeys: Array(keys),
            options: [], errorHandler: { _, error in failure = error; return false }) else {
            throw CopyError(source, "Ordner kann nicht gelesen werden")
        }
        var size: Int64 = 0
        while let child = walker.nextObject() as? URL {
            try check()
            try autoreleasepool {
                let info = try child.resourceValues(forKeys: keys)
                if info.isRegularFile == true && info.isSymbolicLink != true {
                    size += Int64(info.fileSize ?? 0)
                }
            }
        }
        if let failure { throw failure }
        return size
    }

    func run(_ sources: [URL], to folder: URL) throws {
        stats.total = try sources.reduce(Int64(0)) { try $0 + measure($1) }
        try check(force: true)
        let destination = folder.resolvingSymlinksInPath()
        for source in sources {
            stats.current = source.lastPathComponent
            try check()
            let target = destination.appendingPathComponent(stats.current, isDirectory: false)
            var info = stat()
            guard lstat(source.path, &info) == 0 else { throw CopyError(source) }
            if info.st_mode & S_IFMT == S_IFDIR {
                var parent = destination
                while true {
                    var item = stat()
                    guard stat(parent.path, &item) == 0 else { throw CopyError(parent) }
                    if item.st_dev == info.st_dev && item.st_ino == info.st_ino {
                        throw CopyError(source, "Ziel liegt im Quellordner")
                    }
                    if parent.path == "/" { break }
                    parent.deleteLastPathComponent()
                }
            }
            var existing = stat()
            if lstat(target.path, &existing) == 0 { throw CopyError(target, "Ziel existiert bereits") }
            guard errno == ENOENT else { throw CopyError(target) }

            // Publish each selection atomically, even if a competing job creates the target.
            let stage = destination.appendingPathComponent(".aw-" + UUID().uuidString, isDirectory: true)
            guard mkdir(stage.path, 0o700) == 0 else { throw CopyError(stage) }
            defer { try? FileManager.default.removeItem(at: stage) }
            let temp = stage.appendingPathComponent("payload", isDirectory: false)
            try copy(source, temp)
            try check()
            guard renamex_np(temp.path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw CopyError(target) }
            stats.completed += 1
            stats.committed = stats.processed
        }
        stats.total = stats.processed
    }

    private func copy(_ src: URL, _ dst: URL) throws {
        stats.current = src.lastPathComponent
        try check()
        var info = stat()
        guard lstat(src.path, &info) == 0 else { throw CopyError(src) }
        switch info.st_mode & S_IFMT {
        case S_IFLNK:
            let link = try FileManager.default.destinationOfSymbolicLink(atPath: src.path)
            try FileManager.default.createSymbolicLink(atPath: dst.path, withDestinationPath: link)
            return
        case S_IFDIR:
            guard mkdir(dst.path, 0o700) == 0 else { throw CopyError(dst) }
            for name in try FileManager.default.contentsOfDirectory(atPath: src.path) {
                try autoreleasepool {
                    try copy(src.appendingPathComponent(name, isDirectory: false),
                             dst.appendingPathComponent(name, isDirectory: false))
                }
            }
        case S_IFREG:
            if allowClone && clonefile(src.path, dst.path, 0) == 0 {
                stats.cloned += info.st_size
                return
            }
            try stream(src, dst, size: info.st_size)
        default:
            throw CopyError(src, "Dateityp wird nicht unterstützt")
        }
        guard copyfile(src.path, dst.path, nil, UInt32(COPYFILE_METADATA | COPYFILE_NOFOLLOW)) == 0
        else { throw CopyError(src) }
    }

    private func stream(_ src: URL, _ dst: URL, size: Int64) throws {
        let input = open(src.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard input >= 0 else { throw CopyError(src) }
        defer { close(input) }
        let output = open(dst.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw CopyError(dst) }
        var closed = false
        defer { if !closed { close(output) } }
        let pointer = buffer.mutableBytes
        var remaining = size
        while remaining > 0 {
            try check()
            let count = read(input, pointer, min(capacity, Int(remaining)))
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw CopyError(src) }
            guard count > 0 else { throw CopyError(src, "Dateigröße geändert") }
            var offset = 0
            while offset < count {
                let n = write(output, pointer.advanced(by: offset), count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw CopyError(src) }
                offset += n
                stats.bytes += Int64(n)
            }
            remaining -= Int64(count)
        }
        closed = true
        guard close(output) == 0 else { throw CopyError(dst) }
    }
}
