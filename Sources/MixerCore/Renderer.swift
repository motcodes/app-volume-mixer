import CoreAudio
import Foundation

/// The only code that runs on the IO thread (besides ChannelGain atomics).
/// No allocation, locks, logging, or Swift arrays.
public enum Renderer {
    private struct ChannelView {
        let base: UnsafeMutablePointer<Float>
        let stride: Int
        let frames: Int
    }

    private static func channelCount(_ list: UnsafeMutableAudioBufferListPointer) -> Int {
        var n = 0
        for buf in list { n += Int(buf.mNumberChannels) }
        return n
    }

    private static func channel(_ list: UnsafeMutableAudioBufferListPointer, _ k: Int) -> ChannelView? {
        var start = 0
        for buf in list {
            let n = Int(buf.mNumberChannels)
            if k < start + n {
                guard let data = buf.mData, n > 0 else { return nil }
                let base = data.assumingMemoryBound(to: Float.self) + (k - start)
                return ChannelView(base: base, stride: n, frames: Int(buf.mDataByteSize) / (4 * n))
            }
            start += n
        }
        return nil
    }

    /// Zero-alloc, lock-free. Ramps from currentGain to targetGain, then sets currentGain to target.
    /// The tap occupies the last `tapChannels` input channels; any channels before it belong to
    /// the output device's own inputs (e.g. a headset mic) and are ignored.
    public static func render(input: UnsafePointer<AudioBufferList>,
                              output: UnsafeMutablePointer<AudioBufferList>,
                              tapChannels: Int,
                              targetGain: Float, currentGain: inout Float) {
        let outList = UnsafeMutableAudioBufferListPointer(output)
        for buf in outList {
            if let data = buf.mData { memset(data, 0, Int(buf.mDataByteSize)) }
        }
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let totalIn = channelCount(inList)
        let inCh = min(tapChannels, totalIn)
        let first = totalIn - inCh
        let outCh = channelCount(outList)
        guard inCh > 0, outCh > 0,
              let in0 = channel(inList, first), let out0 = channel(outList, 0) else {
            currentGain = targetGain
            return
        }
        let in1 = inCh >= 2 ? channel(inList, first + 1) : nil
        let out1 = outCh >= 2 ? channel(outList, 1) : nil

        var frames = min(in0.frames, out0.frames)
        if let in1 { frames = min(frames, in1.frames) }
        if let out1 { frames = min(frames, out1.frames) }
        guard frames > 0 else {
            currentGain = targetGain
            return
        }

        let start = currentGain
        let step = (targetGain - start) / Float(frames)
        for i in 0..<frames {
            let g = start + step * Float(i)
            let l = in0.base[i * in0.stride]
            if let out1 {
                // Stereo (or wider) output: L/R straight through; mono input feeds both.
                let r = in1.map { $0.base[i * $0.stride] } ?? l
                out0.base[i * out0.stride] = l * g
                out1.base[i * out1.stride] = r * g
            } else {
                // Mono output: average L/R.
                let m = in1.map { (l + $0.base[i * $0.stride]) * 0.5 } ?? l
                out0.base[i * out0.stride] = m * g
            }
        }
        currentGain = targetGain
    }
}
