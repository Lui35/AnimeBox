import Foundation

/// OpenSubtitles' public file checksum: byte count plus the first/last 64 KiB of little-endian words.
enum SubtitleFileIdentity {
    static let blockSize = 65_536
    struct Fingerprint: Equatable { var hash: String; var size: Int64 }

    static func checksum(first: Data, last: Data, size: Int64) throws -> Fingerprint {
        guard size >= Int64(blockSize * 2), first.count == blockSize, last.count == blockSize else { throw APIError.badResponse }
        var sum = UInt64(size)
        for block in [first, last] {
            let bytes = Array(block)
            for start in stride(from: 0, to: blockSize, by: 8) {
                var word: UInt64 = 0
                for offset in 0..<8 { word |= UInt64(bytes[start + offset]) << (offset * 8) }
                sum = sum &+ word
            }
        }
        return Fingerprint(hash: String(format: "%016llx", sum), size: size)
    }

    static func compute(url: URL, headers: [String: String] = [:], session: URLSession) async throws -> Fingerprint {
        if url.isFileURL {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            guard size >= UInt64(blockSize * 2), size <= UInt64(Int64.max) else { throw APIError.badResponse }
            try handle.seek(toOffset: 0)
            let first = try handle.read(upToCount: blockSize) ?? Data()
            try handle.seek(toOffset: size - UInt64(blockSize))
            let last = try handle.read(upToCount: blockSize) ?? Data()
            return try checksum(first: first, last: last, size: Int64(size))
        }
        guard url.scheme == "https", url.host != nil else { throw APIError.badResponse }
        let (first, size) = try await block(url: url, start: 0, expectedSize: nil, headers: headers, session: session)
        let (last, _) = try await block(url: url, start: size - Int64(blockSize), expectedSize: size, headers: headers, session: session)
        return try checksum(first: first, last: last, size: size)
    }

    private static func block(url: URL, start: Int64, expectedSize: Int64?, headers: [String: String], session: URLSession) async throws -> (Data, Int64) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("bytes=\(start)-\(start + Int64(blockSize) - 1)", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse,
              let size = validatedSize(http, start: start, expectedSize: expectedSize) else { throw APIError.badResponse }
        var data = Data(); data.reserveCapacity(blockSize)
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < blockSize else { throw APIError.badResponse }
            data.append(byte)
        }
        guard data.count == blockSize else { throw APIError.badResponse }
        return (data, size)
    }

    static func validatedSize(_ response: HTTPURLResponse, start: Int64, expectedSize: Int64?) -> Int64? {
        guard response.statusCode == 206,
              response.value(forHTTPHeaderField: "Content-Encoding").map({ $0.lowercased() == "identity" }) ?? true,
              let range = response.value(forHTTPHeaderField: "Content-Range"), range.hasPrefix("bytes ") else { return nil }
        let parts = range.dropFirst(6).split(separator: "/")
        guard parts.count == 2, let size = Int64(parts[1]), size >= Int64(blockSize * 2),
              expectedSize == nil || expectedSize == size else { return nil }
        let bounds = parts[0].split(separator: "-")
        guard bounds.count == 2, Int64(bounds[0]) == start, Int64(bounds[1]) == start + Int64(blockSize) - 1,
              start >= 0, start <= size - Int64(blockSize),
              response.expectedContentLength == -1 || response.expectedContentLength == Int64(blockSize) else { return nil }
        return size
    }
}
