import Combine
import Foundation

@MainActor
final class DiscoverSearch: ObservableObject {
    @Published private(set) var items: [Anime] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var hasNext = false
    private var query = ""
    private var page = 0
    private var generation = UUID()

    func search(_ text: String, api: CatalogAPI, debounce: Bool = true) async {
        generation = UUID()
        let token = generation
        query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        items = []; page = 0; hasNext = false; error = nil; loading = true
        do {
            if debounce && !query.isEmpty { try await Task.sleep(for: .milliseconds(350)) }
            try Task.checkCancellation()
            await fetch(api: api, page: 1, token: token)
        } catch { if token == generation { loading = false } }
    }

    func loadMore(api: CatalogAPI) async {
        guard !loading, hasNext else { return }
        loading = true; error = nil
        await fetch(api: api, page: page + 1, token: generation)
    }

    private func fetch(api: CatalogAPI, page nextPage: Int, token: UUID) async {
        defer { if token == generation { loading = false } }
        do {
            let result = try await api.discover(page: nextPage, search: query)
            guard token == generation, !Task.isCancelled else { return }
            var seen: Set<String> = []
            items = (items + result.items).filter { seen.insert($0.id).inserted }
            page = nextPage; hasNext = result.hasNext
        } catch {
            guard token == generation, !Task.isCancelled, (error as? URLError)?.code != .cancelled, !(error is CancellationError) else { return }
            self.error = (error as? APIError)?.errorDescription ?? "AniList could not be reached. Try again."
        }
    }
}
