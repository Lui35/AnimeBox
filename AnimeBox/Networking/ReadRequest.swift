import Foundation

enum ReadRequest {
    /// Only use for idempotent metadata reads; never retry account mutations.
    static func data(for request: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                let result = try await session.data(for: request)
                try Task.checkCancellation()
                if let response = result.1 as? HTTPURLResponse,
                   response.statusCode == 429 || (500...599).contains(response.statusCode), attempt < 2 {
                    let wait = Double(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? Double(attempt + 1)
                    if wait <= 5 {
                        try await Task.sleep(for: .seconds(max(0.2, wait)))
                        continue
                    }
                }
                return result
            } catch let error as URLError where [.timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed].contains(error.code) && attempt < 2 {
                try await Task.sleep(for: .seconds(attempt + 1))
            }
        }
        throw APIError.badResponse
    }
}
