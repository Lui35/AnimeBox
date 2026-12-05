GMPlayerKit from https://github.com/gastonmorixe/GMPlayer, main-oss branch. Source license: MIT. FFmpeg 8.1.1: LGPL-2.1+, pinned/checksum-verified build script. AnimeBox uses the streaming engine with its existing AVPlayer controls; it does not use the upstream app UI. Build worker count is limited to two by default.

AnimeBox changes: HTTP byte-source delegate forwards weakly to release requests when playback ends; read-ahead pauses at 8 MiB and resumes below 4 MiB. The iOS package is built for arm64 devices/simulators.
