"""从当次构建的应用制作两个可选启动入口，不更新正式分发目录中的文件。"""
import hashlib
import importlib.util
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import zipfile


def build():
    spec = importlib.util.spec_from_file_location("mac", Path(__file__).with_name("package-macos.py"))
    mac = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mac)
    source = Path("target/release/bundle/macos/轻笺.app")
    mac.validate_app(source)
    destination = Path("artifacts/剪贴板测试版")
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination) as temporary:
        staging = Path(temporary)
        clip = staging / "轻笺剪贴板.app"
        note = staging / mac.APP_NAME
        shutil.copytree(source, note, symlinks=True)
        shutil.copytree(source, clip, symlinks=True)
        plist = clip / "Contents/Info.plist"
        info = plistlib.loads(plist.read_bytes())
        binary = clip / "Contents/MacOS" / info["CFBundleExecutable"]
        binary.rename(binary.with_name("qingjian-clipboard"))
        info.update(CFBundleDisplayName="轻笺剪贴板", CFBundleName="轻笺剪贴板", CFBundleExecutable="qingjian-clipboard")
        plist.write_bytes(plistlib.dumps(info))
        for app in (note, clip):
            mac.validate_app(app)
            subprocess.run(["codesign", "--force", "--deep", "--sign", "-", "--identifier", mac.IDENTIFIER, app], check=True)
            subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        instructions = staging / mac.NOTES_NAME
        instructions.write_text(
            "请按用途选择一个入口。轻笺包含笔记和剪贴板，轻笺剪贴板只启动剪贴板。\n"
            "两个入口共用应用标识，请先退出一个再启动另一个。已打开笔记时可直接在剪贴板中选择独立窗口。\n"
            "自动记录和全局快捷键默认关闭。请在剪贴板设置中按需开启。随包的会议速记插件可从笔记的设置中安装。\n\n"
            + mac.OPENING_GUIDE, encoding="utf-8")
        sample = staging / "会议速记插件.json"
        shutil.copyfile(Path("docs") / sample.name, sample)
        archive = destination.name + ".zip"
        entries = mac.inventory(staging)
        with zipfile.ZipFile(staging / archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
            for name, (mode, data) in entries.items():
                entry = zipfile.ZipInfo(name)
                entry.external_attr = mode << 16
                output.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        with zipfile.ZipFile(staging / archive) as check:
            if set(check.namelist()) != set(entries) or any(
                check.read(name) != data or check.getinfo(name).external_attr >> 16 != mode
                for name, (mode, data) in entries.items()
            ):
                raise ValueError("测试包内容或权限损坏")
        digest = hashlib.sha256((staging / archive).read_bytes()).hexdigest()
        (staging / (archive + ".sha256")).write_text(digest + "  " + archive + "\n", encoding="utf-8")
        mac.publish(staging, destination, [note.name, clip.name, instructions.name, sample.name, archive, archive + ".sha256"])
        print("笔记和独立剪贴板均已临时签名并核对压缩内容", destination / archive)


if __name__ == "__main__":
    build()
