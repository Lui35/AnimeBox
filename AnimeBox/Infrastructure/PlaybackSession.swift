import AVFoundation
import GLKit
import Libmpv
import SwiftUI

struct PlaybackMediaTrack: Identifiable, Equatable {
    let id: Int
    let displayName: String
    let language: String?
    var codec: String? = nil
}

struct PlaybackTechnicalInfo {
    var video: [(String, String)] = []
    var audio: [(String, String)] = []
    var subtitles: [(String, String)] = []
}

@MainActor
final class PlaybackSession: ObservableObject {
    enum State: Equatable {
        case opening, ready, ended, failed
    }

    @Published private(set) var state = State.opening
    @Published private(set) var position = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published var speed: Float = 1 {
        didSet { set("speed", String(speed)) }
    }

    private(set) var audio: [PlaybackMediaTrack] = []
    private(set) var subtitles: [PlaybackMediaTrack] = []
    private(set) var presentationSize = CGSize.zero
    private(set) var chapters: [PlaybackChapter] = []
    private var styledSubtitle: URL?
    private(set) var error: String?
    var onTime: ((Double) -> Void)?
    var onStateChange: ((State) -> Void)?
    var onBuffering: (() -> Void)?

    private var engine: OpaquePointer?
    fileprivate let videoView: MPVVideoView?
    private let rendersVideo: Bool
    private var pollTask: Task<Void, Never>?
    private var appearance: [String: String] = [:]

    init(renderVideo: Bool = true) {
        rendersVideo = renderVideo
        videoView = renderVideo ? MPVVideoView(videoFrame: .zero) : nil
    }

    func open(_ url: URL, headers: [String: String] = [:], at start: Double = 0) throws {
        guard !rendersVideo || videoView != nil else { throw PlaybackError.render }
        guard engine == nil, let handle = mpv_create() else { throw PlaybackError.initialize }
        engine = handle
        let options = [
            "config": "no", "terminal": "no", "msg-level": "all=no", "vo": videoView == nil ? "null" : "libmpv",
            "pause": "yes", "keep-open": "yes", "network-timeout": "12", "demuxer-readahead-secs": "5",
            "sid": "no", "sub-ass-override": "no", "alang": "ja,jpn,japanese", "audio-spdif": "", "ytdl": "no"
        ]
        for (key, value) in options { mpv_set_option_string(handle, key, value) }
        #if targetEnvironment(simulator)
        mpv_set_option_string(handle, "hwdec", "no")
        // Simulator validates decoded audio without depending on the host audio device.
        mpv_set_option_string(handle, "ao", "null")
        #else
        // Copy to the renderer so 10-bit frames don't depend on an EAGL texture import format.
        mpv_set_option_string(handle, "hwdec", "videotoolbox-copy")
        #endif
        if !headers.isEmpty {
            let fields = try headers.sorted(by: { $0.key < $1.key }).map { name, value in
                guard !name.isEmpty, !name.contains(where: { $0.isWhitespace || $0 == ":" }),
                      !value.contains(where: \.isNewline) else {
                    throw PlaybackError.headers
                }
                return name + ": " + value
            }
            try setRequestHeaders(fields, on: handle)
        }
        if start.isFinite, start > 0 {
            position = start
            mpv_set_option_string(handle, "start", String(start))
        }
        guard mpv_initialize(handle) >= 0 else { throw PlaybackError.initialize }
        if let videoView, !videoView.attach(handle) { throw PlaybackError.render }
        set("speed", String(speed))
        command(["loadfile", url.isFileURL ? url.path : url.absoluteString, "replace"])
        pollTask = Task { [weak self] in
            let deadline = Date().addingTimeInterval(25)
            while !Task.isCancelled, let self, self.engine != nil {
                self.poll()
                if self.state == .opening && Date() > deadline {
                    self.fail("The selected source did not respond in time.")
                    break
                }
                if self.state == .failed { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func setRequestHeaders(_ fields: [String], on handle: OpaquePointer) throws {
        let strings = fields.map { strdup($0) }
        defer { strings.forEach { free($0) } }
        guard strings.allSatisfy({ $0 != nil }) else { throw PlaybackError.headers }
        var values = strings.map { string -> mpv_node in
            var node = mpv_node()
            node.format = MPV_FORMAT_STRING
            node.u.string = string
            return node
        }
        let status = values.withUnsafeMutableBufferPointer { buffer in
            var list = mpv_node_list(num: Int32(buffer.count), values: buffer.baseAddress, keys: nil)
            return withUnsafeMutablePointer(to: &list) { pointer in
                var node = mpv_node()
                node.format = MPV_FORMAT_NODE_ARRAY
                node.u.list = pointer
                return mpv_set_option(handle, "http-header-fields", MPV_FORMAT_NODE, &node)
            }
        }
        guard status >= 0 else { throw PlaybackError.headers }
    }

    func play() {
        guard state == .ready || state == .ended else { return }
        set("pause", "no")
        isPlaying = true
    }

    func pause() {
        set("pause", "yes")
        isPlaying = false
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite, state == .ready || state == .ended else { return }
        let target = min(max(0, seconds), duration > 0 ? duration : .greatestFiniteMagnitude)
        if state == .ended { changeState(.ready) }
        command(["seek", String(target), "absolute+exact"])
    }

    func selectAudio(_ id: Int) { set("aid", String(id)) }
    func selectSubtitle(_ id: Int?) {
        removeStyledSubtitle()
        set("sid", id.map(String.init) ?? "no")
    }

    func selectStyledSubtitle(_ script: String, title: String, language: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ass")
        try script.write(to: url, atomically: true, encoding: .utf8)
        removeStyledSubtitle()
        guard command(["sub-add", url.path, "select", title, language], synchronous: true) >= 0 else {
            try? FileManager.default.removeItem(at: url)
            throw APIError.message("The video engine could not open this styled subtitle.")
        }
        styledSubtitle = url
    }

    private func removeStyledSubtitle() {
        guard let url = styledSubtitle else { return }
        for index in 0..<Int(number("track-list/count")) {
            let key = "track-list/\(index)/"
            if property(key + "external-filename") == url.path, let id = property(key + "id") {
                _ = command(["sub-remove", id], synchronous: true)
                break
            }
        }
        try? FileManager.default.removeItem(at: url)
        styledSubtitle = nil
    }

    func technicalInfo() -> PlaybackTechnicalInfo {
        func rows(_ fields: [(String, String?)]) -> [(String, String)] {
            fields.compactMap { label, value in
                guard let value, !value.isEmpty, value != "no" else { return nil }
                return (label, value)
            }
        }
        func format(_ key: String, _ unit: String, scale: Double = 1) -> String? {
            let value = number(key)
            guard value > 0 else { return nil }
            return (value / scale).formatted(.number.precision(.fractionLength(0...2))) + " " + unit
        }
        let width = Int(number("video-params/w")), height = Int(number("video-params/h"))
        let resolution = width > 0 && height > 0 ? "\(width) × \(height)" : nil
        func track(_ prefix: String) -> String? {
            property(prefix + "title") ?? property(prefix + "lang").map(TrackLanguage.name)
        }
        let audio = "current-tracks/audio/"
        let sub = "current-tracks/sub/"
        return .init(
            video: rows([("Resolution", resolution), ("Codec", property("video-codec")),
                         ("Frame rate", format("container-fps", "fps")), ("Bitrate", format("video-bitrate", "Mbps", scale: 1_000_000))]),
            audio: rows([("Track", track(audio)), ("Codec", property(audio + "codec")),
                         ("Bitrate", format("audio-bitrate", "kbps", scale: 1000)), ("Channels", property("audio-params/channels")),
                         ("Sample rate", format("audio-params/samplerate", "Hz"))]),
            subtitles: rows([("Track", track(sub)), ("Codec", property(sub + "codec"))]))
    }
    func setSubtitleDelay(_ seconds: Double) { set("sub-delay", String(seconds)) }
    var selectedAudioID: Int? { property("aid").flatMap(Int.init) }
    var embeddedSubtitleText: String? { property("sub-text") }
    var hasDecodedAudio: Bool { number("audio-out-params/samplerate") > 0 }

    func updateVideoAppearance(fill: Bool, textSize: Double, position: Double, alignment: String, background: Double) {
        let alpha = Int((min(1, max(0, background)) * 255).rounded())
        let settings = ["panscan": fill ? "1" : "0", "sub-scale": String(textSize / 20),
                        "sub-pos": String(position * 100), "sub-align-x": alignment,
                        "sub-back-color": String(format: "#%02X000000", alpha)]
        for (key, value) in settings where appearance[key] != value { set(key, value) }
        appearance = settings
    }

    func close() {
        pollTask?.cancel()
        pollTask = nil
        onTime = nil; onStateChange = nil; onBuffering = nil
        removeStyledSubtitle()
        videoView?.detach()
        if let engine {
            self.engine = nil
            // Close pending network reads off the main actor.
            let address = UInt(bitPattern: engine)
            DispatchQueue.global(qos: .utility).async {
                if let handle = OpaquePointer(bitPattern: address) { mpv_terminate_destroy(handle) }
            }
        }
    }

    private func poll() {
        guard let engine else { return }
        while let event = mpv_wait_event(engine, 0), event.pointee.event_id != MPV_EVENT_NONE {
            switch event.pointee.event_id {
            case MPV_EVENT_FILE_LOADED:
                audio = mediaTracks("audio")
                subtitles = mediaTracks("sub")
                guard !mediaTracks("video").isEmpty else {
                    fail("The selected source did not contain a video track.")
                    return
                }
                duration = number("duration")
                chapters = (0..<Int(number("chapter-list/count"))).compactMap { index in
                    let key = "chapter-list/\(index)/"
                    guard let time = property(key + "time").flatMap(Double.init), time.isFinite else { return nil }
                    return PlaybackChapter(title: property(key + "title") ?? "", start: time)
                }
                changeState(.ready)
                guard self.engine == engine else { return }
            case MPV_EVENT_END_FILE:
                guard let raw = event.pointee.data else { continue }
                let end = raw.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                if end.reason == MPV_END_FILE_REASON_ERROR {
                    fail("The selected source could not be opened or stopped responding.")
                    return
                }
            default:
                break
            }
        }
        guard state == .ready else { return }
        let size = CGSize(width: number("video-params/w"), height: number("video-params/h"))
        if size != .zero { presentationSize = size }
        let total = number("duration")
        if total > 0, duration != total { duration = total }
        let time = number("time-pos")
        if time != position { position = time; onTime?(time) }
        let buffering = property("paused-for-cache") == "yes"
        if buffering != isBuffering {
            isBuffering = buffering
            onBuffering?()
        }
        if property("eof-reached") == "yes" {
            isPlaying = false
            changeState(.ended)
        }
    }

    private func mediaTracks(_ type: String) -> [PlaybackMediaTrack] {
        let count = Int(property("track-list/count") ?? "") ?? 0
        return (0..<count).compactMap { index in
            let key = "track-list/\(index)/"
            guard property(key + "type") == type, let id = property(key + "id").flatMap(Int.init) else { return nil }
            let language = property(key + "lang")
            let title = property(key + "title")
            let display = title ?? language.map(TrackLanguage.name) ?? "Track \(id)"
            return .init(id: id, displayName: display, language: language, codec: property(key + "codec"))
        }
    }

    private func fail(_ message: String) {
        error = message
        isPlaying = false
        changeState(.failed)
    }

    private func changeState(_ value: State) {
        state = value
        onStateChange?(value)
    }

    private func number(_ key: String) -> Double {
        guard let value = property(key).flatMap(Double.init), value.isFinite else { return 0 }
        return value
    }

    private func property(_ key: String) -> String? {
        guard let engine, let raw = mpv_get_property_string(engine, key) else { return nil }
        defer { mpv_free(raw) }
        return String(cString: raw)
    }

    private func set(_ key: String, _ value: String) {
        guard let engine else { return }
        mpv_set_property_string(engine, key, value)
    }

    @discardableResult private func command(_ args: [String], synchronous: Bool = false) -> Int32 {
        guard let engine else { return -1 }
        let allocated = args.map { strdup($0) }
        defer { allocated.forEach { free($0) } }
        var raw = allocated.map { $0.map { UnsafePointer($0) } } + [nil]
        if synchronous { return mpv_command(engine, &raw) }
        return mpv_command_async(engine, 0, &raw)
    }

    enum PlaybackError: LocalizedError {
        case initialize, render, headers
        var errorDescription: String? {
            switch self {
            case .initialize: "The video engine could not start."
            case .render: "The video display could not start."
            case .headers: "The selected source supplied invalid request headers."
            }
        }
    }
}

struct PlaybackSurface: UIViewRepresentable {
    let player: PlaybackSession?
    @AppStorage("playback.videoFit") private var fit = "fit"
    @AppStorage("playback.subtitleSize") private var size = 20.0
    @AppStorage("playback.subtitlePosition") private var position = 0.9
    @AppStorage("playback.subtitleAlignment") private var alignment = "center"
    @AppStorage("playback.subtitleBackgroundOpacity") private var subtitleBackground = 0.0

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ host: UIView, context: Context) {
        guard let player, let video = player.videoView else {
            host.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        if video.superview !== host {
            video.removeFromSuperview()
            video.frame = host.bounds
            video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(video)
            video.setNeedsFrame()
        }
        player.updateVideoAppearance(fill: fit == "fill", textSize: size, position: position, alignment: alignment, background: subtitleBackground)
    }
}

@MainActor
final fileprivate class MPVVideoView: GLKView, GLKViewDelegate {
    private var renderer: OpaquePointer?
    private var link: CADisplayLink?
    private var redraw = true
    private static let glLibrary = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY)

    init?(videoFrame: CGRect) {
        guard let context = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2) else { return nil }
        super.init(frame: videoFrame, context: context)
        enableSetNeedsDisplay = false
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func attach(_ engine: OpaquePointer) -> Bool {
        guard EAGLContext.setCurrent(context) else { return false }
        var options = mpv_opengl_init_params(get_proc_address: { data, name in dlsym(data, name) },
                                             get_proc_address_ctx: Self.glLibrary)
        let api = UnsafeMutableRawPointer(mutating: (MPV_RENDER_API_TYPE_OPENGL as NSString).utf8String)
        let status = withUnsafeMutablePointer(to: &options) { options in
            var params = [
                mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: api),
                mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: options),
                mpv_render_param()
            ]
            return mpv_render_context_create(&renderer, engine, &params)
        }
        guard status >= 0 else { return false }
        let link = CADisplayLink(target: self, selector: #selector(drawFrame))
        self.link = link
        link.add(to: .main, forMode: .common)
        return true
    }

    func setNeedsFrame() { redraw = true }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw = true
    }

    @objc private func drawFrame() {
        guard let renderer, UIApplication.shared.applicationState == .active, window != nil else { return }
        let updated = mpv_render_context_update(renderer) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
        if redraw || updated { redraw = false; display() }
    }

    func glkView(_ view: GLKView, drawIn rect: CGRect) {
        guard let renderer, drawableWidth > 0, drawableHeight > 0 else { return }
        var buffer = GLint()
        glGetIntegerv(GLenum(GL_FRAMEBUFFER_BINDING), &buffer)
        var target = mpv_opengl_fbo(fbo: buffer, w: Int32(drawableWidth), h: Int32(drawableHeight), internal_format: 0)
        var flip: Int32 = 1
        withUnsafeMutablePointer(to: &target) { target in
            withUnsafeMutablePointer(to: &flip) { flip in
                var params = [
                    mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: target),
                    mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: flip),
                    mpv_render_param()
                ]
                mpv_render_context_render(renderer, &params)
            }
        }
        mpv_render_context_report_swap(renderer)
    }

    func detach() {
        link?.invalidate()
        link = nil
        if let renderer {
            EAGLContext.setCurrent(context)
            mpv_render_context_free(renderer)
            self.renderer = nil
        }
    }
}
