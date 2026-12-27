import Foundation

/// Reports that still have to be sent, one file each, in a folder only the app can read.
struct FeedbackQueue: Sendable {
    static let maxReports = 10
    static let maxBytes = 4 << 20

    let folder: URL

    /// Oldest first.
    func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Nil when the file is gone or damaged.
    func read(_ file: URL) -> FeedbackReport? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(FeedbackReport.self, from: $0) }
    }

    /// Returns the file of the report. Older reports make room for it.
    func add(_ report: FeedbackReport, at time: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Darwin)
            var folder = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        #endif
        let stamp = String(Int(time.timeIntervalSince1970 * 1000))
        let file = folder.appendingPathComponent(
            String(repeating: "0", count: max(0, 15 - stamp.count)) + stamp + "-" + report.id + ".json")
        try report.body().write(to: file, options: .atomic)
        makeRoom(besides: file)
        return file
    }

    func remove(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    /// Drops the oldest reports if there are too many, then the oldest pictures if they take too much space.
    private func makeRoom(besides new: URL) {
        var older = files().filter { $0.lastPathComponent != new.lastPathComponent }
        while older.count >= FeedbackQueue.maxReports { remove(older.removeFirst()) }
        func size(_ file: URL) -> Int { (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        var total = size(new) + older.map(size).reduce(0, +)
        for file in older where total > FeedbackQueue.maxBytes {
            total -= size(file)
            guard var report = read(file) else {
                remove(file)
                continue
            }
            report.image = nil
            guard let body = try? report.body(), (try? body.write(to: file, options: .atomic)) != nil else {
                remove(file)
                continue
            }
            total += body.count
        }
    }
}
