import AVFoundation
import Testing
@testable import hush

struct BundledSoundTests {
    @Test func everyBundledSoundHasAFile() {
        let missing = SoundAssetRegistry.bundled.filter { $0.resolvedURL == nil }.map(\.id)
        #expect(missing.isEmpty, "Missing files: \(missing)")
    }

    @Test func bundledSoundIDsAreUnique() {
        let ids = SoundAssetRegistry.bundled.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test(arguments: [
        "sample.water.forest-stream", "sample.water.lake-shore", "sample.water.cave-drips",
        "sample.rain.tin-roof", "sample.animals.cicadas", "sample.transport.car-cabin",
        "sample.things.pencil-writing",
    ])
    func freesoundRecordingLoops(id: String) throws {
        let asset = try #require(SoundAssetRegistry.asset(withID: id))
        let player = SampleLoopPlayer()
        player.loadAsset(asset, targetSampleRate: 48_000)

        let buffer = try #require(player.loopBuffer)
        let samples = try #require(buffer.floatChannelData)
        let count = Int(buffer.frameLength)
        #expect(count > 48_000 * 45)

        // The step from the last sample back to the first is no bigger than
        // the steps inside the recording, so the loop doesn't click.
        for channel in 0..<Int(buffer.format.channelCount) {
            let data = samples[channel]
            var largestStep: Float = 0
            var peak: Float = 0
            for i in 1..<count {
                largestStep = max(largestStep, abs(data[i] - data[i - 1]))
                peak = max(peak, abs(data[i]))
            }
            #expect(abs(data[0] - data[count - 1]) <= largestStep)
            #expect(peak > 0.01 && peak < 1)
        }
    }
}
