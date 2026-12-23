# ffmpeg-ios-lgpl

The FFmpeg inside an iPhone and iPad app whose working name is Docs: FFmpeg's official release, the app's changes to it, and the script that builds it. FFmpeg's licence, the LGPL 2.1, gives everyone who has the app a right to all three.

This isn't the FFmpeg project, which is at [ffmpeg.org](https://ffmpeg.org) and doesn't endorse this. FFmpeg is a trademark of Fabrice Bellard.

## Get the source

The app links to the [release](https://github.com/jsr1292/ffmpeg-ios-lgpl/releases) with the source of the FFmpeg inside it. `9.0.3-1` is FFmpeg 9.0.3 with the first version of the changes. Each release has:

| File | What it is |
|---|---|
| `ffmpeg-9.0.3.tar.xz` | FFmpeg's own release, untouched |
| `ffmpeg-9.0.3-1-changed.tar.xz` | The same with the changes: what the app's libraries are compiled from. In it, `changes.diff` has the changes and `BUILD.txt` says how it is built |
| Source code (zip or tar.gz) | This repository: the script and the patch |

## What is changed

The app opens files from anywhere, so a damaged or hostile one must not take all of the phone's memory, or minutes to open. [`scripts/ffmpeg.patch`](scripts/ffmpeg.patch) has the changes and the reasons for them:

- `av_max_alloc()` limits all the memory FFmpeg's allocator holds, not each block of it: 2 GB, unless the app sets another limit. The new `av_refused_allocs()` counts the blocks a thread was refused because of that total, so the app can report an error instead of playing a film with a hole in it.
- No decoder takes a picture of more pixels than 8192 x 4352, unless it is told to.
- When a stream of an AVI has a single index entry, FFmpeg splits it into small ones. Together, these can't claim more than the size of the file.
- A list of tags stops at 10,000.
- The resampler keeps the buffer it has when it can't get a larger one. It used to leak it.

## Build it

On a Mac with Apple silicon and Xcode (27.2 was used here):

```sh
git clone --branch 9.0.3-1 https://github.com/jsr1292/ffmpeg-ios-lgpl.git
cd ffmpeg-ios-lgpl
scripts/build-ffmpeg.sh
```

Put the name of the release you want in place of `9.0.3-1`. The script downloads FFmpeg from ffmpeg.org, checks its SHA-256, applies the patch and builds four dynamic frameworks: Libavutil, Libswresample, Libavcodec and Libavformat. They are for the iPhone and iPad, the Simulator and the Mac, arm64 only, from version 26 of each system. They end up in `Packages/MediaFormats/Frameworks`, where the app has them. On an M4 Max it takes about two minutes.

Only what the app uses is built. It reads and writes local files, with no network code, and knows the formats listed at the top of the script. Change those lists to build others.

Some comments name parts of the app that aren't here: `MediaFormats`, `InputLimits`, `FormatPolicy`, `AudioConversion`, `FFmpegSurfaceTests` and `check_store_build.py`.

## Licence

FFmpeg, the changes and the script are under the [LGPL 2.1 or later](LICENSE), without any warranty. The changes and the script are Copyright (c) 2026 Juan SR. `LICENSE.md` in FFmpeg's source lists its files with other terms; none of the GPL ones is in this build.
