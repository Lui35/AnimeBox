import UIKit
import XCTest
@testable import AnimeBox

final class AddonMetadataTests: XCTestCase {
    func testConfiguredProviderOnThisDeviceIfRequested() async throws {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let probe = documents.appendingPathComponent("MetadataProbe.private")
        guard let secret = try? String(contentsOf: probe, encoding: .utf8) else {
            throw XCTSkip("Live metadata checks are not enabled")
        }
        defer { try? FileManager.default.removeItem(at: probe) }
        let client = AddonMetadataClient()
        do {
            let url = try AIOStreamsClient.manifestURL(secret)
            let logo = try await client.logo(url)
            XCTAssertNotNil(logo)
            var movie = Anime(id: "199", name: "Spirited Away")
            movie.format = "MOVIE"
            for anime in [Anime(id: "97940", name: "Black Clover"), Anime(id: "235", name: "Detective Conan"), movie] {
                let addOnMetadata = await client.series(anime, manifest: url)
                XCTAssertNotNil(addOnMetadata?.rating, anime.name)
                let poster = try XCTUnwrap(addOnMetadata?.poster, anime.name)
                let configuration = URLSessionConfiguration.ephemeral
                let (data, response) = try await URLSession(configuration: configuration).data(from: poster)
                try CatalogAPI.validate(response)
                XCTAssertNotNil(UIImage(data: data), anime.name)
            }
        } catch {
            XCTFail("The configured metadata probe did not complete.")
        }
    }

    func testManifestLogosAndResourceSpecificRouting() throws {
        let data = Data(#"""
        {"logo":"./icon.svg","types":["series"],"idPrefixes":["tt"],"resources":[
          "catalog", {"name":"meta","types":["anime","movie"],"idPrefixes":["anilist:"]}
        ]}
        """#.utf8)
        let manifest = try JSONDecoder().decode(AddonManifest.self, from: data)
        let url = URL(string: "https://metadata.example/private/manifest.json")!
        XCTAssertEqual(manifest.logoURL(relativeTo: url)?.absoluteString, "https://metadata.example/private/icon.svg")
        XCTAssertEqual(manifest.metadataTypes(movie: false, identifier: "anilist:97940"), ["anime"])
        XCTAssertEqual(manifest.metadataTypes(movie: true, identifier: "anilist:199"), ["movie", "anime"])
        XCTAssertTrue(manifest.metadataTypes(movie: false, identifier: "tt7441658").isEmpty)
        XCTAssertNil(AddonManifest.artworkURL("http://unsafe.example/logo", relativeTo: url))
        XCTAssertNil(AddonManifest.artworkURL("https://user:pass@example.com/logo", relativeTo: url))
    }

    func testConfiguredMetadataUsesCorrectTypesAndFallsBackAfterMismatchedIdentity() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AddonMetadataFixture.self]
        let client = AddonMetadataClient(session: URLSession(configuration: configuration))
        let manifest = URL(string: "https://metadata.example/configured/manifest.json?access=fixture")!
        let logo = try await client.logo(manifest)
        guard case .svg? = logo else { return XCTFail("Expected the manifest’s SVG logo.") }
        let series = await client.series(Anime(id: "97940", name: "Black Clover"), manifest: manifest)
        XCTAssertEqual(series?.poster?.absoluteString, "https://images.example/black-clover.jpg")
        XCTAssertEqual(series?.rating, 8.3)
        var anime = Anime(id: "199", name: "Spirited Away")
        anime.format = "MOVIE"
        let movie = await client.series(anime, manifest: manifest)
        XCTAssertEqual(movie?.background?.absoluteString, "https://images.example/spirited-away.jpg")
        XCTAssertEqual(movie?.rating, 8.6)
        let unknown = await client.series(Anime(id: "21", name: "One Piece"), manifest: manifest)
        XCTAssertNil(unknown)
    }
}

private final class AddonMetadataFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "metadata.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let payload: String
        var contentType = "application/json"
        if url.path == "/configured/icon.svg" {
            payload = #"<svg xmlns="http://www.w3.org/2000/svg"/>"#
            contentType = "image/svg+xml"
        } else if url.query != "access=fixture" {
            payload = "{}"
        } else {
            switch url.path {
            case "/configured/manifest.json":
                payload = #"{"resources":["meta"],"types":["series","movie","anime"],"idPrefixes":["anilist:"],"logo":"icon.svg"}"#
            case "/configured/meta/series/anilist:97940.json":
                payload = #"{"meta":{"id":"tt7441658","_anilistId":21,"imdbRating":"9.9"}}"#
            case "/configured/meta/anime/anilist:97940.json":
                payload = #"{"meta":{"id":"anilist:97940","_anilistId":"97940","poster":"https://images.example/black-clover.jpg","imdbRating":"8.3"}}"#
            case "/configured/meta/movie/anilist:199.json":
                payload = #"{"meta":{"id":"tt0245429","_anilistId":199,"background":"https://images.example/spirited-away.jpg","imdbRating":8.6}}"#
            default:
                payload = #"{"meta":null}"#
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
