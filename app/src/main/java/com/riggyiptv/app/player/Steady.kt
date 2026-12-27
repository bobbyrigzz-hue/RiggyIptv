package com.riggyiptv.app.player

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.extractor.Extractor
import androidx.media3.extractor.ExtractorInput
import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.ForwardingTrackOutput
import androidx.media3.extractor.PositionHolder
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.SniffFailure
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.ts.TsExtractor
import com.riggyiptv.app.core.SteadyClock

/** Reads channels and recordings with a clock that never leaps; see [SteadyClock]. */
internal class SteadyExtractors(private val from: ExtractorsFactory) : ExtractorsFactory {
    override fun createExtractors(): Array<Extractor> = steady(from.createExtractors())
    override fun createExtractors(uri: Uri, responseHeaders: Map<String, List<String>>): Array<Extractor> = steady(from.createExtractors(uri, responseHeaders))
    private fun steady(l: Array<Extractor>): Array<Extractor> = Array(l.size) { i -> l[i].let { if (it is TsExtractor) Steady(it) else it } }
}

private class Steady(private val inner: Extractor) : Extractor {
    private val clock = SteadyClock()

    override fun init(output: ExtractorOutput) = inner.init(object : ExtractorOutput {
        private val tracks = HashMap<Int, TrackOutput>()
        override fun track(id: Int, type: Int): TrackOutput = tracks.getOrPut(id) { Track(output.track(id, type), id, type == C.TRACK_TYPE_VIDEO || type == C.TRACK_TYPE_AUDIO) }
        override fun endTracks() = output.endTracks()
        override fun seekMap(seekMap: SeekMap) = output.seekMap(seekMap)
    })

    private inner class Track(out: TrackOutput, private val id: Int, private val steady: Boolean) : ForwardingTrackOutput(out) {
        override fun sampleMetadata(timeUs: Long, flags: Int, size: Int, offset: Int, cryptoData: TrackOutput.CryptoData?) =
            super.sampleMetadata(clock.at(id, steady, timeUs), flags, size, offset, cryptoData)
    }

    override fun sniff(input: ExtractorInput): Boolean = inner.sniff(input)
    override fun getSniffFailureDetails(): List<SniffFailure> = inner.sniffFailureDetails
    override fun read(input: ExtractorInput, seekPosition: PositionHolder): Int = inner.read(input, seekPosition)
    override fun seek(position: Long, timeUs: Long) { clock.forget(); inner.seek(position, timeUs) }
    override fun release() = inner.release()
    override fun getUnderlyingImplementation(): Extractor = inner.underlyingImplementation
}
