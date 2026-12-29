import Foundation
import AVFoundation
import MediaToolbox

/// 5-band peaking EQ via MTAudioProcessingTap, attached per player item
/// only when a non-flat preset is chosen (flat = no tap, zero risk to the
/// proven playback path). Non-Float32 or >2ch audio passes through untouched.
final class EQProcessor {
    struct Biquad {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    private var bands: [[Biquad]] = [] // [channel][band]
    private let gainsDb: [Double]
    private let frequencies: [Double] = [60, 230, 910, 3600, 14000]
    private var sampleRate: Double = 44100
    var format = AudioStreamBasicDescription()
    private var preparedChannels = 0

    init(preset: String) {
        switch preset {
        case "bass": gainsDb = [6, 4, 0, 0, 0]
        case "vocal": gainsDb = [-2, 0, 4, 3, 1]
        case "treble": gainsDb = [0, 0, 0, 3, 6]
        case "punjabi": gainsDb = [5, 3, 1, 2, 3]
        default: gainsDb = [0, 0, 0, 0, 0]
        }
    }

    private func prepare(channels: Int, sampleRate: Double) {
        self.sampleRate = sampleRate
        preparedChannels = channels
        bands = (0..<channels).map { _ in
            zip(frequencies, gainsDb).map { freq, gain in
                let a = pow(10.0, gain / 40.0)
                let w0 = 2 * Double.pi * freq / sampleRate
                let alpha = sin(w0) / 2.0 // Q = 1
                let cosw = cos(w0)
                var bq = Biquad()
                let a0 = 1 + alpha / a
                bq.b0 = (1 + alpha * a) / a0
                bq.b1 = (-2 * cosw) / a0
                bq.b2 = (1 - alpha * a) / a0
                bq.a1 = (-2 * cosw) / a0
                bq.a2 = (1 - alpha / a) / a0
                return bq
            }
        }
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>,
                 format: AudioStreamBasicDescription) {
        let channels = Int(format.mChannelsPerFrame)
        guard channels >= 1, channels <= 2,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { return }
        if preparedChannels != channels || sampleRate != format.mSampleRate {
            prepare(channels: channels, sampleRate: format.mSampleRate)
        }
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        for (ch, buffer) in abl.enumerated() {
            guard ch < bands.count, let data = buffer.mData else { continue }
            let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                / (buffer.mNumberChannels > 1 ? Int(buffer.mNumberChannels) : 1)
            let ptr = data.assumingMemoryBound(to: Float.self)
            let stride = buffer.mNumberChannels > 1 ? Int(buffer.mNumberChannels) : 1
            for frame in 0..<frames {
                var sample = Double(ptr[frame * stride])
                for band in bands[ch].indices {
                    sample = bands[ch][band].process(sample)
                }
                ptr[frame * stride] = Float(max(-1.0, min(1.0, sample)))
            }
            if stride > 1 { break } // interleaved handled in first buffer pass per channel below
        }
        // Interleaved stereo: second channel lives in same buffer.
        if channels == 2, abl.count == 1, let data = abl[0].mData,
           abl[0].mNumberChannels == 2 {
            let frames = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size / 2
            let ptr = data.assumingMemoryBound(to: Float.self)
            for frame in 0..<frames {
                var sample = Double(ptr[frame * 2 + 1])
                for band in bands[1].indices {
                    sample = bands[1][band].process(sample)
                }
                ptr[frame * 2 + 1] = Float(max(-1.0, min(1.0, sample)))
            }
        }
    }
}

enum EQTap {
    static func attach(to item: AVPlayerItem, preset: String) {
        guard preset != "flat" else { return }
        let processor = EQProcessor(preset: preset)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(processor).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<EQProcessor>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<EQProcessor>.fromOpaque(storage)
                    .takeUnretainedValue()
                processor.format = processingFormat.pointee
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                var flags: MTAudioProcessingTapFlags = 0
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap, numberFrames, bufferListInOut, &flags, nil, numberFramesOut)
                guard status == noErr else { return }
                flagsOut.pointee = flags
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<EQProcessor>.fromOpaque(storage)
                    .takeUnretainedValue()
                processor.process(bufferList: bufferListInOut, format: processor.format)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                         kMTAudioProcessingTapCreationFlag_PostEffects,
                                         &tap) == noErr, let tap else {
            Unmanaged<EQProcessor>.fromOpaque(
                callbacks.clientInfo!).release()
            return
        }
        let params = AVMutableAudioMixInputParameters()
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
    }
}
