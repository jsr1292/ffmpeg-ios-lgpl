#!/bin/bash
# Copyright (c) 2026 Juan SR. Free software under the GNU Lesser General Public License, version 2.1 or (at your option)
# any later version, like FFmpeg. It comes WITHOUT ANY WARRANTY. The licence is COPYING.LGPLv2.1 in FFmpeg's source.
#
# Builds the FFmpeg inside Docs: the official release with the changes in scripts/ffmpeg.patch, LGPL 2.1 (no
# --enable-gpl, --enable-version3 or --enable-nonfree), only the four libraries MediaFormats calls, as dynamic frameworks
# (LGPL: replaceable) in xcframeworks for the iPhone/iPad, the Simulator and the Mac (`swift test`).
# This script and the patch are public as they are here, because the licence gives them to whoever has the app:
# https://github.com/jsr1292/ffmpeg-ios-lgpl. A change to either goes there before the app that has it goes out.
#
# The only video encoder is h264_videotoolbox: Apple's hardware H.264 encoder, part of the OS, so the build stays LGPL.
# FFmpeg holds only what Docs uses (23 Dec 2026): the allow lists below name the demuxers, decoders and parsers that go
# in, so a stranger's damaged or hostile file reaches nothing else. There is no network code (Docs downloads a file
# before it plays it) and no hwaccel (none is ever set up, and their configure entries pull in decoders).
# FFmpegSurfaceTests pins what the libraries report: a name added here is added there too.
#
# The modules are named Libavcodec, ...: `#include "libavcodec/…"` in FFmpeg's headers finds Libavcodec.framework because
# macOS file systems ignore case.
#
# Output: Packages/MediaFormats/Frameworks/*.xcframework (not in git; run this once after cloning, a few minutes).
# Usage: scripts/build-ffmpeg.sh                 the build for the App Store. AC-3 and E-AC-3 are decoded by Apple's
#                                                decoders (ac3_at, eac3_at); DTS, TrueHD and MLP aren't decoded.
#        DOCS_DTS=YES scripts/build-ffmpeg.sh    the same, plus FFmpeg's own ac3, eac3, dca, mlp and truehd. It isn't the
#                                                App Store's: scripts/check_store_build.py refuses it.
# Each kind keeps what it compiled in build/ffmpeg, so switching back takes seconds. JOBS limits the compiler's jobs.
set -euo pipefail

VERSION=9.0.3
# The release's SHA-256, its .asc checked against FFmpeg's release signing key
# FCF9 86EA 15E6 E293 A564 4F10 B432 2F04 D676 58D8 on 23 Dec 2026.
SHA256=ca9648b3add91f598ae8fecdddc18d8e58adc210efff22fd14a3ed39664aa7da
IOS_MIN=26.0
MACOS_MIN=26.0

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$ROOT/build/ffmpeg
OUT=$ROOT/Packages/MediaFormats/Frameworks
LIBS=(avutil swresample avcodec avformat)
JOBS=${JOBS:-$(sysctl -n hw.ncpu)}

# The containers of InputLimits.formats, by configure's names ("mpeg" is mpegps), and mov: only the tests open an MP4 with
# it, to read back what the engine made. In the app those go to AVFoundation.
DEMUXERS=(mov matroska avi asf mpegts mpegps mpegvideo flv live_flv ogg mp3 aac wav aiff flac caf ac3 eac3 dts truehd mlp ape wv amr)
# Not containers here (InputLimits doesn't list them): FFmpeg names a stream its MPEG-PS or -TS file doesn't describe by
# probing it with these. Without h264 and m4v, the video of such an .mpg is taken for MP3.
DEMUXERS+=(h264 hevc m4v loas dvbsub)
# What FormatPolicy copies, converts or reads, and what AudioConversion turns into AAC (configure's mpeg4 adds h263
# itself).
DECODERS=(
    h264 hevc mpeg1video mpeg2video mpeg4 msmpeg4v1 msmpeg4v2 msmpeg4v3 wmv1 wmv2 wmv3 vc1
    aac aac_latm mp2float mp3float vorbis opus flac alac ape wavpack speex amrnb amrwb wmav1 wmav2 wmapro wmalossless
    wmavoice ac3_at eac3_at
    pcm_alaw pcm_bluray pcm_dvd pcm_f16le pcm_f24le pcm_f32be pcm_f32le pcm_f64be pcm_f64le pcm_lxf pcm_mulaw
    pcm_s8 pcm_s8_planar pcm_s16be pcm_s16be_planar pcm_s16le pcm_s16le_planar pcm_s24be pcm_s24daud pcm_s24le
    pcm_s24le_planar pcm_s32be pcm_s32le pcm_s32le_planar pcm_s64be pcm_s64le pcm_sga pcm_u8 pcm_u16be pcm_u16le
    pcm_u24be pcm_u24le pcm_u32be pcm_u32le pcm_vidc
    pgssub dvdsub dvbsub
)
# The parsers of those codecs (mpegvideo: MPEG-1/2; mpegaudio: MP2/MP3; mlp: TrueHD too; ac3: E-AC-3 too), and av1,
# which is copied but never decoded.
PARSERS=(h264 hevc mpegvideo mpeg4video vc1 av1 aac aac_latm ac3 dca mlp mpegaudio vorbis opus flac amr dvdsub dvbsub)

if [ "${DOCS_DTS:-NO}" = YES ]; then
    KIND=dts
    # FFmpeg's own come before Apple's (ac3_at, eac3_at).
    DECODERS+=(ac3 eac3 dca mlp truehd)
else
    KIND=store
fi

# "a b c" → "a,b,c", as configure takes its lists.
comma() { local IFS=,; echo "$*"; }

BUILD=$WORK/$KIND
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

mkdir -p "$WORK"
TARBALL=$WORK/ffmpeg-$VERSION.tar.xz
if [ ! -f "$TARBALL" ]; then
    curl -fL --retry 5 --retry-all-errors -o "$TARBALL.part" "https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz"
    mv "$TARBALL.part" "$TARBALL"
fi
echo "$SHA256  $TARBALL" | shasum -a 256 -c -
rm -rf "$WORK/src" && mkdir -p "$WORK/src" && tar -xJf "$TARBALL" -C "$WORK/src"
SRC=$WORK/src/ffmpeg-$VERSION

# Docs' changes to FFmpeg's source, and what each is for.
PATCH=$ROOT/scripts/ffmpeg.patch
patch -s -F 0 -p 1 -d "$SRC" -i "$PATCH" || { echo "scripts/ffmpeg.patch doesn't fit FFmpeg $VERSION" >&2; exit 1; }

# name sdk clang-target
SLICES=(
    "ios iphoneos arm64-apple-ios$IOS_MIN"
    "ios-simulator iphonesimulator arm64-apple-ios$IOS_MIN-simulator"
    "macos macosx arm64-apple-macos$MACOS_MIN"
)

build_slice() {
    local name=$1 sdk=$2 target=$3
    local install=$BUILD/install/$name
    local objects=$BUILD/obj/$name
    local flags=(
        --enable-cross-compile --target-os=darwin --arch=aarch64
        --cc="$(xcrun -sdk "$sdk" -f clang)" --sysroot="$(xcrun -sdk "$sdk" --show-sdk-path)"
        # headerpad: room for the @rpath install names, which are longer than the ones under --prefix=/ffmpeg.
        --extra-cflags="-target $target" --extra-ldflags="-target $target -Wl,-headerpad_max_install_names"
        --enable-shared --disable-static --enable-pic
        --disable-programs --disable-doc
        --disable-avdevice --disable-avfilter --disable-swscale
        --disable-network --disable-protocols --enable-protocol=file
        --disable-demuxers --enable-demuxer="$(comma "${DEMUXERS[@]}")"
        --disable-decoders --enable-decoder="$(comma "${DECODERS[@]}")"
        --disable-parsers --enable-parser="$(comma "${PARSERS[@]}")"
        --disable-hwaccels
        --disable-encoders --enable-encoder=aac,flac,h264_videotoolbox
        --disable-muxers --enable-muxer=mp4
        # zlib stays: many MKV files compress their subtitles with it. Hardly any use bzip2.
        --disable-bzlib
        --disable-iconv --disable-lzma --disable-sdl2 --disable-xlib --disable-libxcb --disable-vulkan
    )
    # Kept when it was compiled with the same FFmpeg, changes to its source, SDK and flags.
    local stamp
    stamp="$VERSION $(shasum -a 256 < "$PATCH") $(xcrun -sdk "$sdk" --show-sdk-build-version) ${flags[*]}"
    if [ "$(cat "$install/built" 2>/dev/null)" = "$stamp" ]; then return; fi
    rm -rf "$install" "$objects" && mkdir -p "$objects"
    # FFmpeg keeps these flags as text inside its libraries, so no path of this Mac may be among them: it is configured
    # for /ffmpeg and installed under $install.
    (
        cd "$objects"
        "$SRC/configure" --prefix=/ffmpeg "${flags[@]}" > configure.log || { tail -30 configure.log; exit 1; }
        grep -q "^License: LGPL version 2.1 or later" configure.log || { echo "not LGPL 2.1:"; grep "^License" configure.log; exit 1; }
        make -j"$(((JOBS + ${#SLICES[@]} - 1) / ${#SLICES[@]}))" > make.log 2>&1 || { tail -30 make.log; exit 1; }
        make install DESTDIR="$install" > /dev/null
    )
    echo "$stamp" > "$install/built"
}

module_map() {
    local module=$1 excludes=()
    case $module in
        # Headers for other systems' hardware APIs.
        Libavutil) excludes=(hwcontext_amf.h hwcontext_cuda.h hwcontext_d3d11va.h hwcontext_d3d12va.h hwcontext_dxva2.h
                             hwcontext_drm.h hwcontext_mediacodec.h hwcontext_oh.h hwcontext_opencl.h hwcontext_qsv.h
                             hwcontext_vaapi.h hwcontext_vdpau.h hwcontext_vulkan.h) ;;
        Libavcodec) excludes=(d3d11va.h dxva2.h qsv.h vdpau.h mediacodec.h jni.h) ;;
    esac
    echo "framework module $module [system] {"
    echo "    umbrella \".\""
    for header in ${excludes[@]+"${excludes[@]}"}; do echo "    exclude header \"$header\""; done
    echo "    export *"
    echo "}"
}

info_plist() {
    local module=$1 platform=$2
    local minimum
    case $platform in macos) minimum="<key>LSMinimumSystemVersion</key><string>$MACOS_MIN</string>" ;;
                      *) minimum="<key>MinimumOSVersion</key><string>$IOS_MIN</string>" ;; esac
    cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$module</string>
<key>CFBundleIdentifier</key><string>org.ffmpeg.$module</string>
<key>CFBundleName</key><string>$module</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
$minimum
</dict></plist>
PLIST
}

# Apple's required reasons for the two libraries that look up a file's size and kind: files in the app's own folders
# (C617.1) or that the user picked (3B52.1).
privacy_manifest() {
    cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>NSPrivacyTracking</key><false/>
<key>NSPrivacyTrackingDomains</key><array/>
<key>NSPrivacyCollectedDataTypes</key><array/>
<key>NSPrivacyAccessedAPITypes</key><array><dict>
<key>NSPrivacyAccessedAPIType</key><string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
<key>NSPrivacyAccessedAPITypeReasons</key><array><string>C617.1</string><string>3B52.1</string></array>
</dict></array>
</dict></plist>
PLIST
}

# The framework for one library in one slice; its own install name and its links to the others become @rpath ones.
make_framework() {
    local lib=$1 slice=$2
    local module=Lib$lib prefix=$BUILD/install/$slice/ffmpeg
    local dylib
    dylib=$(cd "$prefix/lib" && ls lib$lib.*.dylib | grep -E "^lib$lib\.[0-9]+\.dylib$")
    local framework=$BUILD/frameworks/$slice/$module.framework
    rm -rf "$framework"
    local contents=$framework resources=$framework binary_path=$module platform=ios
    if [ "$slice" = macos ]; then
        contents=$framework/Versions/A
        resources=$contents/Resources
        binary_path=Versions/A/$module
        platform=macos
    fi
    mkdir -p "$resources"
    info_plist "$module" "$platform" > "$resources/Info.plist"
    case $lib in avformat|avutil) privacy_manifest > "$resources/PrivacyInfo.xcprivacy" ;; esac
    mkdir -p "$contents/Headers" "$contents/Modules"
    cp -R "$prefix/include/lib$lib/." "$contents/Headers/"
    module_map "$module" > "$contents/Modules/module.modulemap"
    cp "$prefix/lib/$dylib" "$contents/$module"
    install_name_tool -id "@rpath/$module.framework/$binary_path" "$contents/$module" 2>/dev/null
    for other in "${LIBS[@]}"; do
        local old
        old=$(otool -L "$contents/$module" | awk '{print $1}' | grep "/lib$other\.[0-9]*\.dylib$" || true)
        [ -n "$old" ] || continue
        local other_path=Lib$other
        [ "$slice" = macos ] && other_path=Versions/A/Lib$other
        install_name_tool -change "$old" "@rpath/Lib$other.framework/$other_path" "$contents/$module" 2>/dev/null
    done
    if [ "$slice" = macos ]; then
        ln -s A "$framework/Versions/Current"
        for item in "$module" Headers Modules Resources; do ln -s "Versions/Current/$item" "$framework/$item"; done
    fi
    codesign --force --sign - --timestamp=none "$framework" > /dev/null
}

pids=()
for slice in "${SLICES[@]}"; do
    read -r name sdk target <<< "$slice"
    echo "Building ${name} (${KIND})…"
    build_slice "$name" "$sdk" "$target" &
    pids+=($!)
done
# All of them, so that a failed one doesn't leave the others compiling behind the script's back.
failed=
for pid in "${pids[@]}"; do wait "$pid" || failed=YES; done
if [ -n "$failed" ]; then echo "FFmpeg $VERSION didn't build"; exit 1; fi

mkdir -p "$OUT"
for lib in "${LIBS[@]}"; do
    module=Lib$lib
    args=()
    for slice in "${SLICES[@]}"; do
        read -r name _ _ <<< "$slice"
        make_framework "$lib" "$name"
        args+=(-framework "$BUILD/frameworks/$name/$module.framework")
    done
    rm -rf "$OUT/$module.xcframework"
    xcodebuild -create-xcframework "${args[@]}" -output "$OUT/$module.xcframework" > /dev/null
done
cp "$SRC/COPYING.LGPLv2.1" "$OUT/FFmpeg-LICENSE.txt"
echo "FFmpeg $VERSION (LGPL 2.1, $KIND) → $OUT"
