import Foundation
import UIKit

/// 下载管理：URLSession + 进度回调 + 归档到「文件」App 可见的 Documents/Books。
@MainActor
final class DownloadManager: NSObject, ObservableObject {

    @Published private(set) var jobs: [DownloadJob] = []

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.timeoutIntervalForResource = 1800
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    private var idForTask: [Int: UUID] = [:]
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    var booksDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Books", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func enqueue(url: URL, title: String, md5: String, suggestedName: String?) {
        var req = URLRequest(url: url)
        CookieJar.shared.decorate(&req)

        let name = Self.sanitize(suggestedName ?? (title + ".bin"))
        var job = DownloadJob(md5: md5, title: title, fileName: name)
        job.state = .running(0)
        jobs.insert(job, at: 0)

        let task = session.downloadTask(with: req)
        idForTask[task.taskIdentifier] = job.id
        task.resume()

        beginBackground()
    }

    func cancel(_ job: DownloadJob) {
        for (tid, jid) in idForTask where jid == job.id {
            session.getAllTasks { tasks in
                tasks.first { $0.taskIdentifier == tid }?.cancel()
            }
        }
        update(job.id) { $0.state = .failed("已取消") }
    }

    func remove(_ job: DownloadJob) {
        if case .running = job.state { cancel(job) }
        jobs.removeAll { $0.id == job.id }
    }

    func clearFinished() {
        jobs.removeAll { job in
            switch job.state {
            case .finished, .failed: return true
            case .waiting, .running: return false
            }
        }
    }

    // MARK: - 私有

    private func beginBackground() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "annashelf-download") { [weak self] in
            Task { @MainActor in self?.endBackground() }
        }
    }

    private func endBackground() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    private func update(_ id: UUID, _ mutate: (inout DownloadJob) -> Void) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&jobs[idx])
    }

    private static func sanitize(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\u{0}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = "book" }
        if s.count > 120 { s = String(s.prefix(120)) }
        return s
    }

    private func destination(for name: String) -> URL {
        let dir = booksDir
        var url = dir.appendingPathComponent(name)
        var i = 1
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: url.path) {
            let candidate = ext.isEmpty ? "\(base)-\(i)" : "\(base)-\(i).\(ext)"
            url = dir.appendingPathComponent(candidate)
            i += 1
            if i > 500 { break }
        }
        return url
    }
}

extension DownloadManager: URLSessionDownloadDelegate {

    nonisolated func urlSession(_ session: URLSession,
                               downloadTask: URLSessionDownloadTask,
                               didWriteData bytesWritten: Int64,
                               totalBytesWritten: Int64,
                               totalBytesExpectedToWrite: Int64) {
        let tid = downloadTask.taskIdentifier
        let progress: Double = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        Task { @MainActor in
            guard let jid = self.idForTask[tid] else { return }
            self.update(jid) {
                $0.writtenBytes = totalBytesWritten
                $0.totalBytes = totalBytesExpectedToWrite
                $0.state = .running(min(progress, 0.999))
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession,
                               downloadTask: URLSessionDownloadTask,
                               didFinishDownloadingTo location: URL) {
        let tid = downloadTask.taskIdentifier
        let suggested = downloadTask.response?.suggestedFilename
        let fm = FileManager.default

        // 系统临时文件在回调返回后即被删除，必须先移走
        let tmp = fm.temporaryDirectory.appendingPathComponent("annashelf-\(UUID().uuidString).bin")
        try? fm.copyItem(at: location, to: tmp)

        Task { @MainActor in
            guard let jid = self.idForTask[tid],
                  let idx = self.jobs.firstIndex(where: { $0.id == jid }) else {
                try? fm.removeItem(at: tmp)
                return
            }
            let job = self.jobs[idx]
            var name = job.fileName
            if let s = suggested, !s.isEmpty, (name as NSString).pathExtension.isEmpty {
                name = Self.sanitize(s)
            }
            if (name as NSString).pathExtension.isEmpty {
                let type = downloadTask.response?.mimeType ?? ""
                let ext = type.contains("epub") ? "epub" : type.contains("pdf") ? "pdf" : "bin"
                name += "." + ext
            }
            let dest = self.destination(for: name)
            do {
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try fm.moveItem(at: tmp, to: dest)
                self.update(jid) {
                    $0.fileName = dest.lastPathComponent
                    $0.state = .finished(dest)
                }
            } catch {
                try? fm.removeItem(at: tmp)
                self.update(jid) { $0.state = .failed("保存失败：\(error.localizedDescription)") }
            }
            self.idForTask.removeValue(forKey: tid)
            if self.idForTask.isEmpty { self.endBackground() }
        }
    }

    nonisolated func urlSession(_ session: URLSession,
                               task: URLSessionTask,
                               didCompleteWithError error: Error?) {
        guard let error else { return }
        let tid = task.taskIdentifier
        Task { @MainActor in
            guard let jid = self.idForTask[tid] else { return }
            let msg = (error as NSError).localizedDescription
            self.update(jid) {
                if case .finished = $0.state { return }
                $0.state = .failed(msg)
            }
            self.idForTask.removeValue(forKey: tid)
            if self.idForTask.isEmpty { self.endBackground() }
        }
    }
}
