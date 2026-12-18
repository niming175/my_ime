import plistlib
import shutil
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
base = Path("/Library/Input Methods/Squirrel.app/Contents")
app = root / "build" / "SquirrelExpanded.app"
out = app / "Contents"
sdk = Path("/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk")
swift = "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
info = plistlib.loads((base / "Info.plist").read_bytes())
if info["CFBundleVersion"] != "1.1.2" or app.exists():
    raise SystemExit("需要鼠须管 1.1.2，且输出目录不能已存在")

def run(*args):
    return subprocess.check_output(args)

lib = base / "Frameworks/librime.1.dylib"
plugins = base / "Frameworks/rime-plugins"
for binary in [lib, *plugins.glob("*.dylib")]:
    run("codesign", "--verify", binary)
(out / "MacOS").mkdir(parents=True)
run(swift, "-O", "-swift-version", "5", "-enable-bare-slash-regex",
    "-sdk", sdk, "-target", "x86_64-apple-macosx13.0", "-module-name", "Squirrel",
    "-I", root / "librime/src", "-I", root / "librime/include",
    "-Xcc", "-isystem", "-Xcc", sdk / "System/Library/Frameworks/Tk.framework/Headers",
    "-import-objc-header", root / "sources/Squirrel-Bridging-Header.h",
    *sorted((root / "sources").glob("*.swift")), lib,
    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
    "-o", out / "MacOS/Squirrel")
(out / "Frameworks").mkdir()
shutil.copy2(lib, out / "Frameworks")
shutil.copytree(plugins, out / "Frameworks/rime-plugins")
for folder in ["Resources", "SharedSupport"]:
    shutil.copytree(base / folder, out / folder, symlinks=True)
for name in ("sogou_watermark.png", "sogou_watermark@2x.png"):
    shutil.copyfile(root / "resources" / name, out / "Resources" / name)

old = info["CFBundleIdentifier"]
new = "im.rime.inputmethod.SquirrelExpanded"
info = plistlib.loads(plistlib.dumps(info).replace(old.encode(), new.encode()))
info.update(CFBundleName="SquirrelExpanded", InputMethodConnectionName="SquirrelExpanded_Connection")
for key in list(info):
    if key.startswith("SU"):
        del info[key]
(out / "Info.plist").write_bytes(plistlib.dumps(info))
for path in (out / "Resources").glob("*.lproj/InfoPlist.strings"):
    data = run("plutil", "-convert", "xml1", "-o", "-", path)
    names = plistlib.loads(data.replace(old.encode(), new.encode()))
    for key in names:
        if key.startswith(new) or key in ("CFBundleDisplayName", "CFBundleName"):
            names[key] += " Expanded" if path.parent.name == "en.lproj" else "·展开版"
    path.write_bytes(plistlib.dumps(names, fmt=plistlib.FMT_BINARY))
run("codesign", "--sign", "-", app)
run("codesign", "--verify", "--deep", "--strict", app)
run(out / "MacOS/Squirrel", "--help")
print(app)
