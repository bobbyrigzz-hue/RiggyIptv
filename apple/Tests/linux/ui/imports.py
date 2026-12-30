"""Here every stand-in for one of Apple's frameworks brings all the names along; on a Mac each file has to import what it uses. imports.py APPLE_DIR"""
import pathlib, re, sys
NEEDS = {
    r"\b(AVAudio|AVPlayer|AVSampleBuffer|AVURLAsset|AVPictureInPicture|AVCapture)\w*": "AVFoundation|AVKit",
    r"\bUN[A-Z][a-z]\w+": "UserNotifications", r"\bNWPath\w*": "Network", r"\bBG\w*Task\w*": "BackgroundTasks",
    r"\bMP(NowPlaying|Remote|Media|Volume)\w*": "MediaPlayer", r"\bCI(Image|Filter|Context)\b": "CoreImage", r"\bSecItem\w*": "Security",
    r"\b(SHA256|AES|Curve25519|SymmetricKey|HKDF)\b": "CryptoKit", r"\bVT(Decompression|Session)\w*": "VideoToolbox",
    r"\bCM(Time|SampleBuffer|VideoFormat)\w*": "CoreMedia|AVFoundation|AVKit|VideoToolbox", r"\bCMMotionManager\b": "CoreMotion",
    r"\bUI[A-Z][a-z]\w+": "UIKit|SwiftUI|AVKit|MediaPlayer|UserNotifications|MobileVLCKit",
}
bad = 0
for f in sorted(p for d in ("Shared", "iOS") for p in pathlib.Path(sys.argv[1], d).rglob("*.swift")):
    text = f.read_text()
    code = re.sub(r'//[^\n]*|"(?:\\.|[^"\\\n])*"', "", text)
    has = set(re.findall(r"^\s*(?:@\w+(?:\([^)]*\))? )*import (?:(?:class|struct|enum|func) )?(\w+)", text, re.M))
    for names, where in NEEDS.items():
        m = re.search(names, code)
        if m and not has & set(where.split("|")):
            print(f"{f.name}: error: {m.group(0)} needs import {where.split('|')[0]}"); bad += 1
sys.exit(1 if bad else 0)
