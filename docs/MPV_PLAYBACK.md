# AnimeBox playback

AnimeBox links the LGPL product from MPVKit 1.1.0-n9.0.2. The pinned [package and build scripts](https://github.com/mpvkit/MPVKit/tree/98c3453e252922e3136422da3fbb2e341ed9edc8) specify the versions, build flags, and patches for [mpv v0.41.0](https://github.com/mpv-player/mpv/tree/v0.41.0), [FFmpeg n9.0.2](https://github.com/FFmpeg/FFmpeg/tree/n9.0.2) and the other libraries. The release attaches the package, mpv, and FFmpeg source archives. The app includes the MPVKit LGPL license.

To rebuild with modified libraries, check out that MPVKit revision, rebuild the iOS framework slices with its build scripts, and point its binary targets to the rebuilt XCFramework archives. Replace the remote declaration for MPVKit in `project.yml` with the local package path. Run `xcodegen generate` and `Scripts/build-unsigned-ipa.sh` to create an IPA with those libraries. Install it with your usual local signing tool.

## Enhancement

Home PC still resolves the selected release and serves the enhanced HLS stream or a saved MP4 to libmpv. Its audio selection and extracted subtitle endpoints remain separate from the phone decoder.

Phone Anime4K can return as an optional mpv GPU shader preset once there is a renderer that supports its shader pipeline on iPhone. Benchmarks should cover real-time playback and heat with 720p and 1080p inputs. Keep enhancement independent of opening a source, so shader or performance limits never prevent watching the original stream.
