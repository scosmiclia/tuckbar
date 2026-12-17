"""Make an offline, Git-ignored preview using a fixed set of macOS icons."""

import base64
import json
import plistlib
import struct
from pathlib import Path

APPS = {
    "Ink": ("TextEdit", "文本编辑"), "Prism": ("Freeform", "无边记"),
    "Frame": ("Photos", "照片"), "Loop": ("Shortcuts", "快捷指令"),
    "Orbit": ("/Applications/Safari", "Safari"), "Atlas": ("Maps", "地图"),
    "Post": ("Mail", "邮件"), "Pulse": ("Preview", "预览"),
    "Talk": ("Messages", "信息"), "Wave": ("FaceTime", "FaceTime"),
    "Echo": ("Music", "音乐"), "Reel": ("TV", "Apple TV"),
    "Shell": ("Utilities/Terminal", "终端"), "Calc": ("Calculator", "计算器"),
    "Memo": ("Notes", "备忘录"), "Vault": ("Passwords", "密码"),
}
FOLDERS = {
    "创作": "PicturesFolderIcon", "浏览": "SitesFolderIcon", "交流": "GroupFolder",
    "影音": "MusicFolderIcon", "工具": "UtilitiesFolder",
}


def app_icon(bundle):
    contents = Path("/System/Applications") / (bundle + ".app") / "Contents"
    with (contents / "Info.plist").open("rb") as info:
        stem = Path(plistlib.load(info)["CFBundleIconFile"]).stem
    return contents / "Resources" / (stem + ".icns")


def png_frame(path):
    """Read the 128px PNG frame directly from an ICNS container."""
    data = path.read_bytes()
    offset = 8
    while offset + 8 <= len(data):
        kind, size = struct.unpack_from(">4sI", data, offset)
        if size < 8 or offset + size > len(data):
            break
        if kind == b"ic07":
            frame = data[offset + 8:offset + size]
            if frame.startswith(b"\x89PNG\r\n\x1a\n"):
                return base64.b64encode(frame).decode("ascii")
        offset += size
    raise ValueError("missing PNG frame")


def main():
    icons, labels = {}, {}
    resources = Path("/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources")
    for key in [*APPS, *FOLDERS]:
        try:
            if key in APPS:
                bundle, label = APPS[key]
                icons[key] = png_frame(app_icon(bundle))
                labels[key] = [label, Path(bundle).name]
            else:
                icons[key] = png_frame(resources / (FOLDERS[key] + ".icns"))
        except (OSError, ValueError, KeyError, plistlib.InvalidFileException):
            print(f"{key}: using the built-in illustration")
    if not labels:
        raise SystemExit("No supported macOS application icons found.")
    source = Path(__file__).with_name("desktop.html")
    html = source.read_text(encoding="utf-8")
    marker = "const localAssets = null"
    if html.count(marker) != 1:
        raise SystemExit("Missing local asset slot in desktop.html")
    payload = json.dumps({"icons": icons, "labels": labels}, ensure_ascii=False)
    output = source.parent.parent / ".build" / "Tuckbar-local.html"
    output.parent.mkdir(exist_ok=True)
    output.write_text(html.replace(marker, "const localAssets = " + payload), encoding="utf-8")
    print(f"Built .build/Tuckbar-local.html with {len(icons)} icons. Keep it local.")


if __name__ == "__main__":
    main()
