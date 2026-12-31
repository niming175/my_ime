import argparse
from datetime import date
import hashlib
import plistlib
import platform
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

parser = argparse.ArgumentParser(description="构建我的输入法")
parser.add_argument("--pkg", action="store_true", help="同时内置 ~/RimeIce 词库、预编译并生成规范命名的 Release .pkg 与 SHA256SUMS.txt")
parser.add_argument("--dmg", action="store_true", help="生成带图形安装器（免注销）的 Release .dmg 与 SHA256SUMS.txt")
parser.add_argument("--no-gram", action="store_true", help="无语法模型编译（跳过语法模型下载与打包）")
parser.add_argument("--update-gram", action="store_true", help="编译前拉取最新语法模型覆盖本地缓存（默认仅使用本地已有缓存）")
parser.add_argument("--version", help="覆盖构建版本号（默认读取最新 git tag，无 tag 时为 v0.00）")
parser.add_argument("--arch", choices=["universal", "x86_64", "arm64", "split"], default="universal",
                    help="目标架构：universal(双芯片通用，默认) | x86_64 | arm64 | split(同时产出 x86_64 和 arm64 两个独立包)")
args = parser.parse_args()
is_release = args.pkg or args.dmg

root = Path(__file__).resolve().parent
base = Path("/Library/Input Methods/Squirrel.app/Contents")
app = root / "build" / "SquirrelExpanded.app"
release_dir = root / "build" / "release"
out = app / "Contents"
gram_file_name = "zh-hans-t-essay-bgc.gram"
gram_url = f"https://github.com/lotem/rime-octagram-data/raw/hans/{gram_file_name}"
lite_gram = root / "assets" / gram_file_name
sdk = Path("/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk")
swift = "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
info = plistlib.loads((base / "Info.plist").read_bytes())
upstream_version = info["CFBundleVersion"]
if upstream_version != "1.1.2":
    raise SystemExit("需要鼠须管 1.1.2")

def resolve_version():
    if args.version:
        raw = args.version.strip()
    else:
        try:
            raw = subprocess.check_output(
                ["git", "-C", str(root), "describe", "--tags", "--abbrev=0"],
                stderr=subprocess.DEVNULL,
            ).decode().strip()
        except Exception:
            raw = ""
    display = raw if raw else "v0.00"
    numeric = display[1:] if display.lower().startswith("v") else display
    numeric = re.sub(r"[^0-9.]", "", numeric) or "0.00"
    return display, numeric

display_version, numeric_version = resolve_version()
if app.exists():
    shutil.rmtree(app)

def run(*args):
    return subprocess.check_output(args)

def ensure_grammar_model():
    if args.no_gram:
        print("已启用 --no-gram：跳过语法模型加载")
        return None
    if lite_gram.is_file() and not args.update_gram:
        print(f"使用本地缓存语法模型: {lite_gram}")
        return lite_gram
    lite_gram.parent.mkdir(parents=True, exist_ok=True)
    tmp_file = lite_gram.with_suffix(".gram.tmp")
    try:
        print(f"正在拉取语法模型: {gram_url}")
        subprocess.check_call(
            ["curl", "-fL", "--connect-timeout", "15", "--max-time", "120", gram_url, "-o", str(tmp_file)]
        )
        header = tmp_file.read_bytes()[:32]
        if not header.startswith(b"Rime::Grammar/"):
            raise RuntimeError("文件头校验失败（非有效的 Rime::Grammar 模型）")
        tmp_file.replace(lite_gram)
        print(f"语法模型已保存到: {lite_gram}")
        return lite_gram
    except Exception as err:
        tmp_file.unlink(missing_ok=True)
        raise SystemExit(f"加载语法模型失败: {err}（如需无语法模型编译，请添加 --no-gram 参数）")

selected_gram = ensure_grammar_model()
lib = base / "Frameworks/librime.1.dylib"
plugins = base / "Frameworks/rime-plugins"
for binary in [lib, *plugins.glob("*.dylib")]:
    run("codesign", "--verify", binary)
(out / "MacOS").mkdir(parents=True)

swift_sources = sorted((root / "sources").glob("*.swift"))
def compile_slice(arch_name, dest_path):
    print(f"正在编译 {arch_name} 架构二进制...")
    extra_flags = ["-D", "RELEASE_NO_LOGS"] if is_release else []
    run(swift, "-O", "-swift-version", "5", "-enable-bare-slash-regex", *extra_flags,
        "-sdk", sdk, "-target", f"{arch_name}-apple-macosx13.0", "-module-name", "Squirrel",
        "-I", root / "librime/src", "-I", root / "librime/include",
        "-Xcc", "-isystem", "-Xcc", sdk / "System/Library/Frameworks/Tk.framework/Headers",
        "-import-objc-header", root / "sources/Squirrel-Bridging-Header.h",
        *swift_sources, lib,
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
        "-o", dest_path)

def compile_installer_slice(arch_name, dest_path):
    print(f"正在编译图形安装器 {arch_name} 架构二进制...")
    run(swift, "-O", "-swift-version", "5", "-parse-as-library",
        "-sdk", sdk, "-target", f"{arch_name}-apple-macosx13.0", "-module-name", "MyIMEInstaller",
        root / "installer/InstallerApp.swift",
        "-o", dest_path)

slice_tmp = Path(tempfile.mkdtemp(prefix="squirrel_slices_"))
compiled_slices = {}
target_slices = ["x86_64", "arm64"] if args.arch in ("universal", "split") else [args.arch]
for slice_arch in target_slices:
    slice_bin = slice_tmp / f"Squirrel-{slice_arch}"
    compile_slice(slice_arch, slice_bin)
    compiled_slices[slice_arch] = slice_bin

exe_path = out / "MacOS/Squirrel"
if len(target_slices) == 2:
    run("lipo", "-create", compiled_slices["x86_64"], compiled_slices["arm64"], "-output", exe_path)
else:
    shutil.copy2(compiled_slices[target_slices[0]], exe_path)
exe_path.chmod(0o755)
print(run("lipo", "-info", exe_path).decode().strip())
run("lipo", exe_path, "-verify_arch", *target_slices)
(out / "Frameworks").mkdir()
shutil.copy2(lib, out / "Frameworks")
shutil.copytree(plugins, out / "Frameworks/rime-plugins")
shutil.copytree(base / "Resources", out / "Resources", symlinks=True)
shared = out / "SharedSupport"
if is_release:
    rime_ice = Path.home() / "RimeIce"
    if not rime_ice.is_dir():
        raise SystemExit(f"未找到词库目录: {rime_ice}")
    ignore = shutil.ignore_patterns(".DS_Store", "__pycache__", "build", "*.userdb", "*.gram", "installation.yaml", "user.yaml")
    shutil.copytree(base / "SharedSupport", shared, symlinks=True, ignore=ignore)
    skip_names = {"vendor", "build", "installation.yaml", "user.yaml", ".DS_Store"}
    for item in sorted(rime_ice.iterdir()):
        if item.name in skip_names or item.name.endswith(".userdb") or item.suffix == ".gram":
            continue
        target = shared / item.name
        if item.is_dir():
            if item.name == "opencc":
                shutil.copytree(item, target, dirs_exist_ok=True, symlinks=False, ignore=ignore)
            else:
                if target.exists():
                    shutil.rmtree(target)
                shutil.copytree(item, target, symlinks=False, ignore=ignore)
        elif item.is_file():
            shutil.copy2(item, target)
else:
    shutil.copytree(base / "SharedSupport", shared, symlinks=True)
rime_ice_custom = shared / "rime_ice.custom.yaml"
if selected_gram is not None:
    shutil.copy2(selected_gram, shared / selected_gram.name)
    if is_release and rime_ice_custom.is_file():
        text = rime_ice_custom.read_text(encoding="utf-8")
        rime_ice_custom.write_text(re.sub(r"(language:\s*)[^\s#]+", rf"\g<1>{selected_gram.stem}", text), encoding="utf-8")
elif is_release and rime_ice_custom.is_file():
    # 无语法模型打包时移除 grammar 区块，避免部署告警
    text = rime_ice_custom.read_text(encoding="utf-8")
    cleaned = re.sub(r"(?m)^  grammar:\n(?:    .*\n)*", "", text)
    rime_ice_custom.write_text(cleaned, encoding="utf-8")
for name in ("sogou_watermark.png", "sogou_watermark@2x.png"):
    shutil.copyfile(root / "resources" / name, out / "Resources" / name)

old = info["CFBundleIdentifier"]
new = "im.rime.inputmethod.SquirrelExpanded"
info = plistlib.loads(plistlib.dumps(info).replace(old.encode(), new.encode()))
try:
    build_commit = run("git", "-C", str(root), "rev-parse", "--short", "HEAD").decode().strip()
except Exception:
    build_commit = "unknown"
try:
    remote_url = run("git", "-C", str(root), "remote", "get-url", "origin").decode().strip()
    remote_url = re.sub(r"^git@github\.com:", "https://github.com/", remote_url)
    repo_url = re.sub(r"\.git$", "", remote_url)
except Exception:
    repo_url = "https://github.com/niming175/my_ime"
info.update(
    CFBundleName="SquirrelExpanded",
    CFBundleDisplayName="我的输入法",
    CFBundleShortVersionString=numeric_version,
    CFBundleVersion=numeric_version,
    SquirrelDisplayVersion=display_version,
    SquirrelUpstreamVersion=upstream_version,
    SquirrelBuildCommit=build_commit,
    SquirrelBuildDate=date.today().isoformat(),
    SquirrelRepoURL=repo_url,
    InputMethodConnectionName="SquirrelExpanded_Connection",
)
for key in list(info):
    if key.startswith("SU"):
        del info[key]
(out / "Info.plist").write_bytes(plistlib.dumps(info))
for path in (out / "Resources").glob("*.lproj/InfoPlist.strings"):
    data = run("plutil", "-convert", "xml1", "-o", "-", path)
    names = plistlib.loads(data.replace(old.encode(), new.encode()))
    lang = path.parent.name
    for key in names:
        if lang == "en.lproj":
            if key == f"{new}.Hans":
                names[key] = "MyIME - Simplified"
            elif key == f"{new}.Hant":
                names[key] = "MyIME - Traditional"
            elif key in (new, "CFBundleDisplayName", "CFBundleName"):
                names[key] = "MyIME"
        elif lang == "zh-Hant.lproj":
            if key == f"{new}.Hans":
                names[key] = "我的输入法"
            elif key in (new, f"{new}.Hant", "CFBundleDisplayName", "CFBundleName"):
                names[key] = "我的輸入法"
        else:
            if key == f"{new}.Hant":
                names[key] = "我的输入法（繁体）"
            elif key in (new, f"{new}.Hans", "CFBundleDisplayName", "CFBundleName"):
                names[key] = "我的输入法"
    path.write_bytes(plistlib.dumps(names, fmt=plistlib.FMT_BINARY))
for path in (out / "Resources").glob("*.lproj/Localizable.strings"):
    data = run("plutil", "-convert", "xml1", "-o", "-", path)
    strings = plistlib.loads(data)
    lang = path.parent.name
    if lang == "en.lproj":
        strings["Squirrel"] = "MyIME"
        if "deploy_success" in strings:
            strings["deploy_success"] = "MyIME is ready."
    elif lang == "zh-Hant.lproj":
        strings["Squirrel"] = "我的輸入法"
    else:
        strings["Squirrel"] = "我的输入法"
    path.write_bytes(plistlib.dumps(strings, fmt=plistlib.FMT_BINARY))
if is_release:
    host_arch = platform.machine()
    builder_exe = exe_path if host_arch in target_slices else (base / "MacOS/Squirrel")
    subprocess.check_call([str(builder_exe), "--build"], cwd=shared)
    for name in ("installation.yaml", "user.yaml"):
        (shared / name).unlink(missing_ok=True)
    for userdb in shared.glob("*.userdb"):
        shutil.rmtree(userdb)
run("codesign", "--sign", "-", app)
run("codesign", "--verify", "--deep", "--strict", app)
if platform.machine() in target_slices:
    print(run(exe_path, "--version").decode().strip())
    run(exe_path, "--help")
print(app)

def make_release_pkg(source_app, pkg_out, override_binary=None):
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        pkg_root = tmp_dir / "root"
        scripts_dir = tmp_dir / "scripts"
        pkg_root.mkdir()
        scripts_dir.mkdir()
        staged_app = pkg_root / "SquirrelExpanded.app"
        subprocess.check_call(["ditto", str(source_app), str(staged_app)])
        if override_binary is not None:
            staged_exe = staged_app / "Contents/MacOS/Squirrel"
            shutil.copy2(override_binary, staged_exe)
            staged_exe.chmod(0o755)
            run("codesign", "--force", "--sign", "-", staged_app)
            run("codesign", "--verify", "--deep", "--strict", staged_app)
        (tmp_dir / "component.plist").write_bytes(plistlib.dumps([{
            "RootRelativeBundlePath": "SquirrelExpanded.app",
            "BundleHasStrictIdentifier": False,
            "BundleIsRelocatable": False,
            "BundleIsVersionChecked": True,
            "BundleOverwriteAction": "upgrade",
        }]))
        postinstall = scripts_dir / "postinstall"
        postinstall.write_text(
            "#!/bin/bash\nset -e\n"
            'login_user=$(/usr/bin/stat -f%Su /dev/console)\n'
            'install_dir="${DSTROOT:-${2:-/Library/Input Methods}}"\n'
            'app="${install_dir}/SquirrelExpanded.app"\n'
            'exe="${app}/Contents/MacOS/Squirrel"\n'
            'lsreg="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"\n'
            'if [ -n "${login_user}" ] && [ "${login_user}" != "root" ]; then\n'
            '  login_uid=$(/usr/bin/id -u "${login_user}" 2>/dev/null || true)\n'
            '  if [ -n "${login_uid}" ]; then\n'
            '    /bin/launchctl asuser "${login_uid}" /usr/bin/sudo -u "${login_user}" "${exe}" --quit >/dev/null 2>&1 || true\n'
            '  fi\n'
            '  /usr/bin/pkill -u "${login_user}" -f "SquirrelExpanded\\.app/Contents/MacOS/Squirrel" >/dev/null 2>&1 || true\n'
            '  user_home=$(/usr/bin/dscl . -read "/Users/${login_user}" NFSHomeDirectory 2>/dev/null | /usr/bin/awk \'{print $2}\')\n'
            '  if [ -n "${user_home}" ] && [ -f "${app}/Contents/SharedSupport/lua/lunar.db" ] && [ ! -e "${user_home}/Library/RimeExpanded/lua/lunar.db" ]; then\n'
            '    /usr/bin/sudo -u "${login_user}" /bin/mkdir -p "${user_home}/Library/RimeExpanded/lua"\n'
            '    /usr/bin/sudo -u "${login_user}" /bin/cp "${app}/Contents/SharedSupport/lua/lunar.db" "${user_home}/Library/RimeExpanded/lua/lunar.db"\n'
            '  fi\nfi\n'
            'if [ -n "${login_user}" ] && [ "${login_user}" != "root" ] && [ -n "${login_uid}" ]; then\n'
            '  if [ -x "${lsreg}" ]; then\n'
            '    /bin/launchctl asuser "${login_uid}" /usr/bin/sudo -u "${login_user}" "${lsreg}" -f "${app}" >/dev/null 2>&1 || true\n'
            '  fi\n'
            '  /bin/launchctl asuser "${login_uid}" /usr/bin/sudo -u "${login_user}" "${exe}" --register-input-source >/dev/null 2>&1 || true\n'
            '  /bin/launchctl asuser "${login_uid}" /usr/bin/sudo -u "${login_user}" "${exe}" --enable-input-source >/dev/null 2>&1 || true\n'
            '  /bin/launchctl asuser "${login_uid}" /usr/bin/sudo -u "${login_user}" "${exe}" --select-input-source >/dev/null 2>&1 || true\n'
            'else\n'
            '  "${exe}" --register-input-source >/dev/null 2>&1 || true\n'
            'fi\n',
            encoding="utf-8",
        )
        postinstall.chmod(0o755)
        subprocess.check_call([
            "pkgbuild", "--root", str(pkg_root),
            "--component-plist", str(tmp_dir / "component.plist"),
            "--identifier", new, "--version", numeric_version,
            "--install-location", "/Library/Input Methods", "--scripts", str(scripts_dir), str(pkg_out),
        ])

def make_release_dmg(source_app, dmg_out, installer_binary, override_binary=None, arch_label="universal"):
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        dmg_root = tmp_dir / "dmg_root"
        dmg_root.mkdir()
        installer_app = dmg_root / "安装我的输入法.app"
        inst_contents = installer_app / "Contents"
        (inst_contents / "MacOS").mkdir(parents=True)
        (inst_contents / "Resources").mkdir(parents=True)
        inst_exe = inst_contents / "MacOS/MyIMEInstaller"
        shutil.copy2(installer_binary, inst_exe)
        inst_exe.chmod(0o755)
        icon_src = source_app / "Contents/Resources/Rime.icns"
        if icon_src.is_file():
            shutil.copy2(icon_src, inst_contents / "Resources/Rime.icns")
        embedded_app = inst_contents / "Resources/SquirrelExpanded.app"
        subprocess.check_call(["ditto", str(source_app), str(embedded_app)])
        if override_binary is not None:
            staged_exe = embedded_app / "Contents/MacOS/Squirrel"
            shutil.copy2(override_binary, staged_exe)
            staged_exe.chmod(0o755)
            run("codesign", "--force", "--sign", "-", embedded_app)
            run("codesign", "--verify", "--deep", "--strict", embedded_app)
        inst_info = {
            "CFBundleDevelopmentRegion": "zh_CN",
            "CFBundleDisplayName": "安装我的输入法",
            "CFBundleExecutable": "MyIMEInstaller",
            "CFBundleIconFile": "Rime",
            "CFBundleIdentifier": f"{new}.Installer",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": "安装我的输入法",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": numeric_version,
            "CFBundleVersion": numeric_version,
            "LSMinimumSystemVersion": "13.0",
            "NSHighResolutionCapable": True,
            "SquirrelDisplayVersion": display_version,
            "SquirrelBuildArch": arch_label,
        }
        (inst_contents / "Info.plist").write_bytes(plistlib.dumps(inst_info))
        run("codesign", "--force", "--sign", "-", installer_app)
        run("codesign", "--verify", "--deep", "--strict", installer_app)
        if dmg_out.exists():
            dmg_out.unlink()
        subprocess.check_call([
            "hdiutil", "create",
            "-volname", f"我的输入法 {display_version}",
            "-srcfolder", str(dmg_root),
            "-ov", "-format", "UDZO", "-imagekey", "zlib-level=9",
            str(dmg_out),
        ])

def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

try:
    if is_release:
        if release_dir.exists():
            shutil.rmtree(release_dir)
        release_dir.mkdir(parents=True)
        safe_ver = re.sub(r"[^A-Za-z0-9._-]", "-", display_version)
        release_files = []
        if args.pkg:
            if args.arch == "split":
                for slice_arch in ("x86_64", "arm64"):
                    pkg_path = release_dir / f"MyIME-{safe_ver}-macos-{slice_arch}.pkg"
                    make_release_pkg(app, pkg_path, override_binary=compiled_slices[slice_arch])
                    release_files.append(pkg_path)
            else:
                pkg_path = release_dir / f"MyIME-{safe_ver}-macos-{args.arch}.pkg"
                make_release_pkg(app, pkg_path)
                release_files.append(pkg_path)
        if args.dmg:
            installer_slices = {}
            for slice_arch in target_slices:
                inst_bin = slice_tmp / f"MyIMEInstaller-{slice_arch}"
                compile_installer_slice(slice_arch, inst_bin)
                installer_slices[slice_arch] = inst_bin
            if args.arch == "split":
                for slice_arch in ("x86_64", "arm64"):
                    dmg_path = release_dir / f"MyIME-{safe_ver}-macos-{slice_arch}.dmg"
                    make_release_dmg(app, dmg_path, installer_binary=installer_slices[slice_arch],
                                     override_binary=compiled_slices[slice_arch], arch_label=slice_arch)
                    release_files.append(dmg_path)
            else:
                inst_final = slice_tmp / "MyIMEInstaller-final"
                if len(target_slices) == 2:
                    run("lipo", "-create", installer_slices["x86_64"], installer_slices["arm64"], "-output", inst_final)
                else:
                    shutil.copy2(installer_slices[target_slices[0]], inst_final)
                dmg_path = release_dir / f"MyIME-{safe_ver}-macos-{args.arch}.dmg"
                make_release_dmg(app, dmg_path, installer_binary=inst_final, arch_label=args.arch)
                release_files.append(dmg_path)
        sums_path = release_dir / "SHA256SUMS.txt"
        sums_lines = [f"{sha256_file(p)}  {p.name}\n" for p in release_files]
        sums_path.write_text("".join(sums_lines), encoding="utf-8")
        for p in [*release_files, sums_path]:
            print(p)
finally:
    shutil.rmtree(slice_tmp, ignore_errors=True)
