import CoreAudio
import Testing
@testable import MixerCore

/// Owns an AudioBufferList whose buffers hold Float samples. Each entry: (channels, interleaved samples).
private final class TestBuffers {
    let list: UnsafeMutableAudioBufferListPointer
    private var storage: [UnsafeMutablePointer<Float>] = []

    init(_ buffers: [(channels: Int, samples: [Float])]) {
        list = AudioBufferList.allocate(maximumBuffers: buffers.count)
        for (i, b) in buffers.enumerated() {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: b.samples.count)
            p.initialize(from: b.samples, count: b.samples.count)
            storage.append(p)
            list[i] = AudioBuffer(mNumberChannels: UInt32(b.channels),
                                  mDataByteSize: UInt32(b.samples.count * 4),
                                  mData: UnsafeMutableRawPointer(p))
        }
    }

    /// Interleaved samples of buffer `i`.
    func samples(_ i: Int) -> [Float] {
        let count = Int(list[i].mDataByteSize) / 4
        return Array(UnsafeBufferPointer(start: storage[i], count: count))
    }

    deinit {
        storage.forEach { $0.deallocate() }
        free(list.unsafeMutablePointer)
    }
}

private func render(_ input: TestBuffers, _ output: TestBuffers, tapChannels: Int = 2,
                    target: Float, current: inout Float) {
    Renderer.render(input: UnsafePointer(input.list.unsafeMutablePointer),
                    output: output.list.unsafeMutablePointer, tapChannels: tapChannels,
                    targetGain: target, currentGain: &current)
}

@Suite struct RendererTests {
    @Test func stereoAppliesConstantGain() {
        let inSamples: [Float] = [0.2, -0.4, 0.6, -0.8, 1.0, 0.1]
        let input = TestBuffers([(2, inSamples)])
        let output = TestBuffers([(2, [Float](repeating: 9, count: 6))])
        var current: Float = 0.5
        render(input, output, target: 0.5, current: &current)
        #expect(output.samples(0) == inSamples.map { $0 * 0.5 })
    }

    @Test func rampsFromCurrentToTarget() {
        let input = TestBuffers([(2, [Float](repeating: 1, count: 8))])
        let output = TestBuffers([(2, [Float](repeating: 0, count: 8))])
        var current: Float = 0
        render(input, output, target: 1, current: &current)
        let left = stride(from: 0, to: 8, by: 2).map { output.samples(0)[$0] }
        #expect(left.first == 0)
        #expect(left.last! <= 1)
        #expect(zip(left, left.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(current == 1)
    }

    @Test func extraOutputChannelsStaySilent() {
        let input = TestBuffers([(2, [0.5, -0.5, 0.25, -0.25])])
        let output = TestBuffers([(4, [Float](repeating: 7, count: 8))])
        var current: Float = 1
        render(input, output, target: 1, current: &current)
        let out = output.samples(0)
        for frame in 0..<2 {
            #expect(out[frame * 4 + 2] == 0)
            #expect(out[frame * 4 + 3] == 0)
        }
        #expect(out[0] == 0.5 && out[1] == -0.5 && out[4] == 0.25 && out[5] == -0.25)
    }

    @Test func monoOutputAveragesLeftAndRight() {
        let input = TestBuffers([(2, [0.4, 0.2, -0.6, 0.2])])
        let output = TestBuffers([(1, [9, 9])])
        var current: Float = 0.5
        render(input, output, target: 0.5, current: &current)
        let out = output.samples(0)
        #expect(abs(out[0] - 0.15) < 1e-6)
        #expect(abs(out[1] - -0.1) < 1e-6)
    }

    @Test func nonInterleavedOutputGetsLeftAndRight() {
        let input = TestBuffers([(2, [0.1, 0.9, 0.2, 0.8])])
        let output = TestBuffers([(1, [0, 0]), (1, [0, 0])])
        var current: Float = 1
        render(input, output, target: 1, current: &current)
        #expect(output.samples(0) == [0.1, 0.2])
        #expect(output.samples(1) == [0.9, 0.8])
    }

    @Test func deviceInputChannelsBeforeTheTapAreIgnored() {
        // A headset mic (1 channel of 0.9) precedes the stereo tap in the aggregate's input.
        let input = TestBuffers([(1, [0.9, 0.9]), (2, [0.1, 0.2, 0.3, 0.4])])
        let output = TestBuffers([(2, [0, 0, 0, 0])])
        var current: Float = 1
        render(input, output, target: 1, current: &current)
        #expect(output.samples(0) == [0.1, 0.2, 0.3, 0.4])
    }
}
