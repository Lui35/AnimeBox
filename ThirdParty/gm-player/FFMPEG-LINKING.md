# FFmpeg source and relinking

AnimeBox uses FFmpeg 8.1.1 under LGPL 2.1 or later; the full license is in COPYING.LGPLv2.1 and in the app’s Settings → Open-source licenses. No GPL/nonfree options are enabled. Text subtitle codecs are included; audio/video are copied, not encoded.

Exact source: https://ffmpeg.org/releases/ffmpeg-8.1.1.tar.xz
SHA-256: b6863adde98898f42602017462871b5f6333e65aec803fdd7a6308639c52edf3

The complete AnimeBox/GMPlayerKit source and build scripts accompany this repository and each release tag. Build FFmpeg and relink the app with:

```sh
# Apple Silicon, Xcode and XcodeGen required.
ThirdParty/gm-player/Scripts/build-ffmpeg.sh ios ios-sim
xcodegen generate
Scripts/build-unsigned-ipa.sh
```

To use a modified FFmpeg source tree, set `FFMPEG_SRC=/absolute/path/to/source` when running the build script. All compiler/configure options are in that script. Generated static libraries remain separate in the XCFramework until the application links. The release workflow also attaches the exact FFmpeg source archive.

Users may modify/rebuild/relink the app with a modified LGPL library for their own use. Reverse engineering necessary to debug modifications to the LGPL library is permitted. These permissions apply to LGPL compliance and do not change other components’ license terms. Installing a rebuilt iOS app requires the user’s signing method.
