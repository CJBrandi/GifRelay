import CoreBluetooth
import Foundation

@MainActor
final class BluetoothArchive: NSObject, @preconcurrency StreamDelegate {
    static let maximumSize = GIFLibrary.maxHeader
    private static let chunkSize = 64 * 1024

    var progress: ((Double) -> Void)?
    var completed: ((Result<Void, Error>) -> Void)?
    private let input: InputStream?
    private let output: OutputStream?
    private let channel: CBL2CAPChannel?
    private let handle: FileHandle
    private let temporaryFile: URL?
    private var total = 0
    private var processed = 0
    private var pending = Data()
    private var offset = 0
    private var finished = false

    convenience init(send file: URL, size: Int, channel: CBL2CAPChannel) throws {
        try self.init(send: file, size: size, output: channel.outputStream, channel: channel)
    }

    init(send file: URL, size: Int, output: OutputStream, channel: CBL2CAPChannel? = nil) throws {
        guard (1...Self.maximumSize).contains(size) else { throw LibraryError.invalidArchive }
        self.channel = channel
        self.output = output
        input = nil
        temporaryFile = nil
        handle = try FileHandle(forReadingFrom: file)
        total = size
        var header = UInt64(size).bigEndian
        pending = Data(bytes: &header, count: MemoryLayout<UInt64>.size)
        processed = -pending.count
    }

    convenience init(receiveAt file: URL, channel: CBL2CAPChannel) throws {
        try self.init(receiveAt: file, input: channel.inputStream, channel: channel)
    }

    init(receiveAt file: URL, input: InputStream, channel: CBL2CAPChannel? = nil) throws {
        self.channel = channel
        self.input = input
        output = nil
        temporaryFile = file
        guard FileManager.default.createFile(atPath: file.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]) else { throw LibraryError.storage }
        do {
            handle = try FileHandle(forWritingTo: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    func start() {
        let stream: Stream? = input ?? output
        stream?.delegate = self
        stream?.schedule(in: .main, forMode: .common)
        stream?.open()
    }

    func cancel() {
        if !finished {
            finished = true
            try? handle.close()
            if let temporaryFile { try? FileManager.default.removeItem(at: temporaryFile) }
        }
        let stream: Stream? = input ?? output
        stream?.remove(from: .main, forMode: .common)
        stream?.delegate = nil
        stream?.close()
        completed = nil
        progress = nil
    }

    func stream(_ stream: Stream, handle event: Stream.Event) {
        guard !finished else { return }
        do {
            switch event {
            case .hasSpaceAvailable:
                if let output { try write(to: output) }
            case .hasBytesAvailable:
                if let input { try read(from: input) }
            case .endEncountered, .errorOccurred:
                throw stream.streamError ?? LibraryError.invalidArchive
            default: break
            }
        } catch {
            finish(.failure(error))
        }
    }

    private func write(to output: OutputStream) throws {
        // Feed one bounded chunk per callback so slow links never hold the UI thread.
        if offset == pending.count {
            guard let next = try handle.read(upToCount: min(Self.chunkSize, total - processed)),
                  !next.isEmpty else { throw LibraryError.invalidArchive }
            pending = next
            offset = 0
        }
        let count = pending.withUnsafeBytes {
            output.write($0.bindMemory(to: UInt8.self).baseAddress!.advanced(by: offset),
                         maxLength: pending.count - offset)
        }
        guard count >= 0 else { throw output.streamError ?? LibraryError.invalidArchive }
        offset += count
        processed += count
        reportProgress()
        if processed == total { finish(.success(())) }
    }

    private func read(from input: InputStream) throws {
        var buffer = [UInt8](repeating: 0, count: Self.chunkSize)
        let count = input.read(&buffer, maxLength: buffer.count)
        guard count >= 0 else { throw input.streamError ?? LibraryError.invalidArchive }
        guard count > 0 else { return }
        var data = Data(buffer.prefix(count))
        if total == 0 {
            let needed = min(data.count, MemoryLayout<UInt64>.size - pending.count)
            pending.append(data.prefix(needed))
            data = Data(data.dropFirst(needed))
            guard pending.count == MemoryLayout<UInt64>.size else { return }
            let declared = pending.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            guard declared > 0, declared <= UInt64(Self.maximumSize) else { throw LibraryError.invalidArchive }
            total = Int(declared)
            pending.removeAll()
        }
        guard processed + data.count <= total else { throw LibraryError.invalidArchive }
        if !data.isEmpty { try handle.write(contentsOf: data) }
        processed += data.count
        reportProgress()
        if processed == total {
            try handle.synchronize()
            finish(.success(()))
        }
    }

    private func reportProgress() {
        if processed > 0, total > 0 { progress?(Double(processed) / Double(total)) }
    }

    private func finish(_ result: Result<Void, Error>) {
        finished = true
        let stream: Stream? = input ?? output
        stream?.remove(from: .main, forMode: .common)
        stream?.delegate = nil
        try? handle.close()
        if case .failure = result {
            stream?.close()
            if let temporaryFile { try? FileManager.default.removeItem(at: temporaryFile) }
        }
        let callback = completed
        completed = nil
        progress = nil
        callback?(result)
    }
}
