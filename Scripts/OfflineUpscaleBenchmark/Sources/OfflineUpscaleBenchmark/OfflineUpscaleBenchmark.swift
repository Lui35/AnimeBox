import Anime4KMetal
import AVFoundation
import Foundation

enum BenchmarkError: LocalizedError {
    case invalidArguments, unsupportedInput, conversionFailed
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments: "Usage: OfflineUpscaleBenchmark <output directory> <input MP4> [more input MP4s]"
        case .unsupportedInput: "Use a progressive MP4 with one video track, at most one audio track, and no separate subtitle tracks."
        case .invalidOutput(let details): "The converted file failed validation. \(details)"
        case .conversionFailed: "The reader or writer stopped before conversion finished."
        }
    }
}

@main
struct OfflineUpscaleBenchmark {
    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func run() async throws {
        let arguments = CommandLine.arguments.dropFirst()
        guard let directory = arguments.first, arguments.count >= 2 else { throw BenchmarkError.invalidArguments }
        let outputDirectory = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let start = ContinuousClock.now
        for (index, path) in arguments.dropFirst().enumerated() {
            let input = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            let output = outputDirectory.appendingPathComponent("episode-\(index + 1).mp4")
            do {
                try await convert(input, to: output)
            } catch {
                FileHandle.standardError.write(Data("Input \(index + 1): \(input.lastPathComponent)\n".utf8))
                throw error
            }
        }
        print("batch_episodes=\(arguments.count - 1) elapsed_seconds=\(seconds(since: start))")
    }

    private static func convert(_ source: URL, to destination: URL) async throws {
        let start = ContinuousClock.now
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let sourceDuration = try await asset.load(.duration)
        let (videoTracks, audioTracks, subtitleTracks, textTracks, captionTracks) = try await (
            asset.loadTracks(withMediaType: .video),
            asset.loadTracks(withMediaType: .audio),
            asset.loadTracks(withMediaType: .subtitle),
            asset.loadTracks(withMediaType: .text),
            asset.loadTracks(withMediaType: .closedCaption)
        )
        guard source.pathExtension.lowercased() == "mp4", videoTracks.count == 1,
              audioTracks.count <= 1, subtitleTracks.isEmpty, textTracks.isEmpty, captionTracks.isEmpty,
              let videoTrack = videoTracks.first else { throw BenchmarkError.unsupportedInput }

        let (size, transform, formats, timeScale) = try await videoTrack.load(
            .naturalSize, .preferredTransform, .formatDescriptions, .naturalTimeScale
        )
        let inputWidth = Int(size.width)
        let inputHeight = Int(size.height)
        guard inputWidth > 0, inputHeight > 0,
              formats.allSatisfy({ CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_FieldCount) as? Int != 2 })
        else { throw BenchmarkError.unsupportedInput }
        let scale = max(1, min(1920.0 / Double(inputWidth), 1080.0 / Double(inputHeight)))
        let width = (Int((Double(inputWidth) * scale).rounded()) + 1) & ~1
        let height = (Int((Double(inputHeight) * scale).rounded()) + 1) & ~1
        let interpolator = try Anime4KInterpolator(configuration: .init(
            preset: .modeAAFast, maxOutputWidth: width, maxOutputHeight: height
        ))

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        videoOutput.alwaysCopiesSampleData = false
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID()).mp4")
        let writer = try AVAssetWriter(outputURL: staging, fileType: .mp4)
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: staging)
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 2_500_000,
                AVVideoAllowFrameReorderingKey: false
            ]
        ])
        videoInput.transform = transform
        videoInput.mediaTimeScale = timeScale
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput)
        guard reader.canAdd(videoOutput), writer.canAdd(videoInput) else { throw BenchmarkError.unsupportedInput }
        reader.add(videoOutput)
        writer.add(videoInput)

        var audio: (AVAssetReaderTrackOutput, AVAssetWriterInput)?
        if let track = audioTracks.first {
            let format = try await track.load(.formatDescriptions).first
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
            guard reader.canAdd(output), writer.canAdd(input) else { throw BenchmarkError.unsupportedInput }
            reader.add(output)
            writer.add(input)
            audio = (output, input)
        }

        guard reader.startReading(), writer.startWriting() else {
            throw reader.error ?? writer.error ?? BenchmarkError.conversionFailed
        }
        writer.startSession(atSourceTime: .zero)
        var videoFinished = false
        var audioFinished = audio == nil
        var frames = 0
        while !videoFinished || !audioFinished {
            try Task.checkCancellation()
            guard writer.status == .writing, reader.status != .failed else {
                throw reader.error ?? writer.error ?? BenchmarkError.conversionFailed
            }
            var advanced = false
            if !videoFinished, videoInput.isReadyForMoreMediaData {
                advanced = true
                videoFinished = try autoreleasepool {
                    guard let sample = videoOutput.copyNextSampleBuffer() else { return true }
                    guard let buffer = sample.imageBuffer else { throw BenchmarkError.conversionFailed }
                    let enhanced = try interpolator.enhance(pixelBuffer: buffer)
                    guard adaptor.append(enhanced, withPresentationTime: sample.presentationTimeStamp) else {
                        throw writer.error ?? BenchmarkError.conversionFailed
                    }
                    frames += 1
                    return false
                }
                if videoFinished { videoInput.markAsFinished() }
            }
            if let (output, input) = audio, !audioFinished {
                while input.isReadyForMoreMediaData {
                    advanced = true
                    guard let sample = output.copyNextSampleBuffer() else {
                        input.markAsFinished()
                        audioFinished = true
                        break
                    }
                    guard input.append(sample) else { throw writer.error ?? BenchmarkError.conversionFailed }
                }
            }
            if !advanced { try await Task.sleep(for: .milliseconds(2)) }
        }
        guard reader.status == .completed, frames > 0 else { throw reader.error ?? BenchmarkError.conversionFailed }
        writer.endSession(atSourceTime: sourceDuration)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? BenchmarkError.conversionFailed }

        let result = AVURLAsset(url: staging, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let inputDuration = sourceDuration.seconds
        let outputDuration = try await result.load(.duration).seconds
        let outputVideo = try await result.loadTracks(withMediaType: .video).first
        let outputAudio = try await result.loadTracks(withMediaType: .audio)
        let playable = try await result.load(.isPlayable)
        let outputSize = try await outputVideo?.load(.naturalSize)
        guard playable, outputSize == CGSize(width: width, height: height),
              outputAudio.count == audioTracks.count, abs(inputDuration - outputDuration) <= 0.1
        else {
            throw BenchmarkError.invalidOutput(
                "Playable: \(playable), dimensions: \(String(describing: outputSize)), audio tracks: \(outputAudio.count), duration: \(inputDuration) → \(outputDuration) seconds."
            )
        }

        try FileManager.default.moveItem(at: staging, to: destination)
        let inputBytes = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let outputBytes = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        print("episode=\(destination.lastPathComponent) frames=\(frames) duration_seconds=\(inputDuration) elapsed_seconds=\(seconds(since: start)) input=\(inputWidth)x\(inputHeight) output=\(width)x\(height) input_bytes=\(inputBytes) output_bytes=\(outputBytes)")
    }

    private static func seconds(since start: ContinuousClock.Instant) -> Double {
        let (seconds, attoseconds) = start.duration(to: .now).components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
