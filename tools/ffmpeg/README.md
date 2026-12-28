# The sound decoders in this app

A channel's sound can be Dolby Digital, Dolby Digital Plus, DTS or MPEG layer 2. Many TVs and sticks have decoders for those; some
don't, and then the channel plays without sound. For those the app has FFmpeg's decoders with it (`mp3`, which also does layers 1 and
2, `ac3`, `eac3`, `dca`, `mlp`, `truehd`). A TV's own decoder always comes first.

`app/src/main/jniLibs/*/libffmpegJNI.so` is made by [`build.sh`](build.sh) from

* [FFmpeg](https://github.com/FFmpeg/FFmpeg), branch `release/6.0`, commit `573f2b81ebd97da81def2ba762e81b0328547004`, unchanged,
  under the [GNU Lesser General Public License, version 2.1 or later](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html);
  nothing that needs the GPL or a non-free licence is turned on,
* `ffmpeg_jni.cc` of [Media3](https://github.com/androidx/media) 1.5.1 (Apache License 2.0). The Java side of it is in
  `app/src/main/java/androidx/media3/decoder/ffmpeg`, unchanged but for one annotation.

To use another version of FFmpeg, change the commit in `build.sh`, run it and build the app: it takes whatever `libffmpegJNI.so` is there.
