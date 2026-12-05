# AnimeBox Home PC companion

This is AnimeBox’s independent copy of the native player’s PC enhancement service. Use it with AnimeBox, not with Anime Cloud. Defaults: TCP 47993, `animebox-pc://` pairing and `%LOCALAPPDATA%\AnimeBox` storage. It never imports Anime Cloud’s pairing or cache.

Install Python 3.11+, FFmpeg and FFprobe with NVIDIA Vulkan/libplacebo support, then run `Start-Companion.cmd` on Windows. The launcher installs the small dependencies listed in requirements.txt in a local `.venv`. Keep the supplied ThirdParty shader directory beside Companion. The release ZIP includes both.

Scan the displayed pairing QR in **You → Home PC enhancement**. Keep Windows Firewall access restricted to Private networks and the local subnet; no router port forwarding is needed. The phone pins the PC certificate. Pairing survives normal companion restarts. The terminal’s pairing page and QR contain private credentials; do not share them.

Choose Full HD, 2K or 4K and use **Find best quality** to measure the actual PC-to-phone connection. Windows hotspot uses 192.168.137.1 by default while retaining the home address. During playback, **… → Play on Home PC** starts A+A HQ rendering. Compatible byte-range MP4 inputs start on demand, with six-second sections and bounded lookahead. The 15-minute idle cache can reuse recently prepared work. Exit stops active work. **Save enhanced copy to phone** makes an offline copy and preserves the original download.

Inputs must be public direct HTTPS MP4 or MKV links, one video track, up to 1 GiB. Selected audio tracks are copied/transcoded into the enhanced output. **PC audio** switches the selected track and starts a separately cached session. **PC subtitles** extracts compatible text tracks into plain WebVTT on request, stored separately by the phone. Image subtitles are unavailable; ASS styling is flattened. Streams requiring custom headers or non-MP4 containers need a compatible source/proxy.

The new track protocol is covered by generated-media tests. NVIDIA performance, long-episode audio synchronization, actual TorBox source behavior and physical-phone battery/thermal behavior need hardware testing. Software fixtures exercise the authenticated transport and media pipeline without claiming Anime4K quality or speed.

```sh
python -m unittest discover -s Companion -p 'test_*.py'
python Companion/integration_fixture.py
```

Run from the repository/package root. Logs live under `%LOCALAPPDATA%\AnimeBox\logs`. Source URLs and pairing credentials are redacted from diagnostic errors. The service accepts authenticated local clients, rejects public/remote source-address tricks, and pins upstream DNS/range requests.
