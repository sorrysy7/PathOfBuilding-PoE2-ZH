"""Install an approved local builder into a disposable Mac or Windows environment and run parity.

Offline checks can use --app /path/PoB2-ZH.app --headless-src /path/upstream/src.
Only use a trusted app built locally. By default all builds are synthetic.
Optional XML fixtures are read locally and never sent to the upstream monitor.
"""
import argparse
import base64
import gzip
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.request import urlopen
from zipfile import ZipFile

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
COMMIT = "3d6df1a6600976d50131baa5698e606f31e51db5"
SQUIRE_TESTS = {
    "SQUIRE_INPUTS": "SquireSkills",
    "SQUIRE_ENGINE": "SquireEngine",
    "SQUIRE_ACTIONS": "SquireCombat",
}
STUBS = {
    "HeadlessWrapper.lua": "c23402983ee99e683108f3da7182a67837fd76bf3594ae5cb91906ce691e16ad",
    "_SimpleGraphic.def.lua": "2466cf30b4ebd7633a499374aacba812dc8093c679c6158e47fa8e023e5957fe",
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def headless(folder, source):
    folder.mkdir()
    for name, expected in STUBS.items():
        if source:
            data = (source / name).read_bytes()
        else:
            url = f"https://raw.githubusercontent.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/{COMMIT}/src/{name}"
            with urlopen(url, timeout=60) as response:
                data = response.read(1024 * 1024)
        require(hashlib.sha256(data).hexdigest() == expected, "上游测试辅助文件校验失败 " + name)
        (folder / name).write_bytes(data)


def install(tmp, env):
    dist = ROOT / "dist"
    win = os.name == "nt"
    installer = tmp / ("PoB2-ZH-Builder.exe" if win else "PoB2-ZH-Builder")
    checksums = []
    for platform in ("macOS-arm64", "Windows-x64"):
        prefix = "PoB2-ZH-" + platform
        archive = dist / (prefix + ".zip")
        checksums.append(hashlib.sha256(archive.read_bytes()).hexdigest() + "  " + archive.name)
        with ZipFile(archive) as z:
            require(z.testzip() is None, "候选安装器 ZIP 已损坏")
            exe = "PoB2-ZH-Builder" + (".exe" if platform == "Windows-x64" else "")
            binary = z.read(prefix + "/" + exe)
            if not win:
                require(binary == (dist / exe).read_bytes(), "候选包中的程序与构建产物不匹配")
            if (platform == "Windows-x64") == win:
                installer.write_bytes(binary)
                installer.chmod(0o700)
    require((dist / "SHA256SUMS.txt").read_text().splitlines() == checksums, "安装器摘要不符")
    subprocess.run([installer, "-batch"], check=True, env=env, cwd=tmp, timeout=4200)
    return tmp / ("PoB2-ZH" if win else "PoB2-ZH.app")


def stage(resources, tmp, windows=False):
    cfg = (ROOT / "compatibility.json").read_bytes()
    require((resources/"compatibility.json").read_bytes() == cfg, "应用与工作区兼容清单不同")
    table = json.loads(cfg)
    layout = json.loads((resources / "layout.json").read_bytes())
    engine, plugin = layout["Engine"], layout["Plugin"]
    release = layout.get("Release") or plugin
    require(all(re.fullmatch(r"\d+\.\d+\.\d+", s) for s in (engine, plugin, release)), "版本号无效")
    if windows:
        require((resources/"PoB2-ZH.exe").is_file() and layout["Files"].get("lua51.dll") ==
                "b11ad41b03d7aabe379fc38c1a490cfc53d7ab7d4d99c5bfadbbb27c09883e29",
                "Windows 启动器或原版 0.28.0 LuaJIT 不符")
    else:
        info = plistlib.loads((resources.parent / "Info.plist").read_bytes())
        require(info["CFBundleShortVersionString"] == release == info["CFBundleVersion"], "应用与运行清单的发行版本不一致")
    spec = table["versions"][table["stable"]]
    require(engine == table["stable"] and spec["status"] == "stable" and plugin == spec["plugin"]
            and layout["ABI"] == "pob2-sg-1", "未经批准的运行组合")
    core = resources / "Core" / engine
    addon = resources / "Plugins" / plugin
    original, localized = tmp / "original", tmp / "localized"
    for key, expected in spec["files"].items():
        target = "OriginalLaunch.lua" if key == "Launch.lua" else key
        require(layout["Files"].get(target) == expected, "受保护的原版文件摘要不符 " + key)
    # Mirror internal/slots.sourceName without writing into the application.
    for name, digest in layout["Files"].items():
        require("\\" not in name and ":" not in name and not set(name.split("/")) & {"", ".", ".."},
                "运行文件路径无效")
        if name == "Launch.lua":
            source = addon / "Bootstrap.lua"
        elif name.startswith(("Adapter/", "ZhCN/")):
            source = addon / name
        else:
            source = core / ("Launch.lua" if name == "OriginalLaunch.lua" else name)
        require(not source.is_symlink() and source.resolve().is_relative_to(resources), "运行文件路径越界")
        data = source.read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, "运行文件摘要不符 " + name)
        dest = localized / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        if source.is_relative_to(core):
            base = original / source.relative_to(core)
            base.parent.mkdir(parents=True, exist_ok=True)
            os.link(dest, base)
    return engine, release


def verified_plugins(path):
    # Verify and decode the very same bytes even if a new package is built
    # while a local test is running. No update state is read or changed.
    with TemporaryDirectory(prefix="pob2-plugin-test-") as folder:
        snapshot = Path(folder)/"candidate.json"
        with path.open("rb") as stream:
            body = stream.read(4*1024*1024+1)
        require(len(body) <= 4*1024*1024, "插件包超过限制")
        snapshot.write_bytes(body)
        subprocess.run(["go", "run", "./cmd/pluginpack", "verify", "-in", snapshot], cwd=ROOT, check=True)
        data = json.loads(gzip.decompress(base64.b64decode(json.loads(body)["payload"], validate=True)))
        return {name[:-4]: source.encode() for name, source in data["Files"].items()}


def plugin_snapshot(runtime, profile, package=None):
    # Use a marker exclusively in the in-memory update to catch a loader that
    # silently calls the bundled module. Signing and staging are tested in Go.
    paths = list((runtime/"Adapter").rglob("*.lua"))
    paths.extend(runtime/"ZhCN"/(name + ".lua") for name in ("zh", "Rules", "Additional", "Render", "TreeInput"))
    data = bytearray()
    files = verified_plugins(package) if package else {
        path.relative_to(runtime).with_suffix("").as_posix(): path.read_bytes() for path in paths}
    for name, source in sorted(files.items()):
        if name in ("Adapter/Main", "Adapter/Catalog", "Adapter/CalcFixes/Main", "Adapter/GearAdvisor/Main"):
            source = f'POB2_TEST_MARKERS["{name}"] = true\n'.encode() + source
        data += f"{name} {len(source)}\n".encode() + source
    session = profile/"plugin-test"
    session.mkdir()
    (session/"modules.bin").write_bytes(data)
    return dict(POB2_SESSION=session.as_posix(), POB2_MODULE_HASH=hashlib.sha256(data).hexdigest(),
                POB2_ADDONS="1", POB2_TEST_PLUGINS="1",
                POB2_TEST_IMPORT="1" if "Adapter/CalcFixes/ImportRewards" in files else "0",
                POB2_TEST_SQUIRE="1" if "Adapter/CalcFixes/SquireMain" in files else "0",
                POB2_TEST_SQUIRE_IMPORT="1" if "Adapter/CalcFixes/SquireImport" in files else "0",
                POB2_TEST_SQUIRE_LIVE="1" if "Adapter/CalcFixes/SquireLive" in files else "0",
                POB2_TEST_MAGEBLOOD="1" if "Adapter/CalcFixes/Mageblood" in files else "0",
                POB2_TEST_REGALIA="1" if "Adapter/CalcFixes/CraftRegalia" in files else "0",
                POB2_TEST_CRAFT="1" if "Adapter/CalcFixes/CraftMain" in files else "0",
                POB2_TEST_SYNC="1" if "Adapter/CalcFixes/SyncMain" in files else "0",
                **{"POB2_TEST_" + key: "1" if "Adapter/CalcFixes/" + name in files else "0"
                   for key, name in SQUIRE_TESTS.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="使用本地已构建的可信 Mac 应用或 Windows 目录")
    parser.add_argument("--headless-src", type=Path, help="读取指定上游 src 的固定测试文件")
    parser.add_argument("--fixture", type=Path, help="可选的本机 XML，只读测试，不上传或输出角色数据")
    parser.add_argument("--squire-profiles", type=Path, nargs=3, metavar=("双锤XML", "千力长杖XML", "物理长杖XML"),
                        help="额外验证三份本机侍从实装，按顺序提供 XML，仅打印计算指标")
    parser.add_argument("--plugin-package", type=Path, help="对旧启动器验证本地已签名的插件更新包")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="pob2-candidate-") as root:
        tmp = Path(root).resolve()
        profile = tmp / "profile"
        profile.mkdir()
        env = dict(PATH="/usr/bin:/bin:/usr/sbin:/sbin", HOME=str(tmp), TMPDIR=str(tmp), LC_ALL="C")
        win = os.name == "nt"
        if win:
            env = {k: os.environ[k] for k in ("SystemRoot", "WINDIR", "ComSpec", "PATH") if k in os.environ}
            # A real Windows profile keeps Downloads under LocalAppData.
            # Using the installer directory here pre-creates its final target.
            home = tmp/"home"
            local, roaming = home/"AppData/Local", home/"AppData/Roaming"
            for folder in (local, roaming):
                folder.mkdir(parents=True)
            env.update(TEMP=root, TMP=root, HOME=str(home), USERPROFILE=str(home),
                       LOCALAPPDATA=str(local), APPDATA=str(roaming), PYTHONUTF8="1")
        headless(tmp/"stubs", args.headless_src)
        app = args.app.resolve() if args.app else install(tmp, env)
        if win:
            version, release = stage(app, tmp, windows=True)
            native = tmp / "original"
            runner = [sys.executable, "-I", "-B", TOOLS/"windows_parity.py", native]
        else:
            native = app/"Contents/MacOS"
            version, release = stage(app/"Contents/Resources", tmp)
            runner = [tmp / "parity"]
            subprocess.run(["/usr/bin/clang", "-arch", "arm64", "-O2", TOOLS/"parity_main.c",
                            "-L", native, "-lSimpleGraphic", "-Xlinker", "-rpath", "-Xlinker", native,
                            "-o", *runner], check=True, cwd=tmp, env=env)
        for test in ("test_plugin_manager.lua", "test_gear_engine.lua", "test_plugin_panel.lua",
                     "test_cn_import.lua", "test_ninja_import.lua"):
            subprocess.run([*runner, TOOLS/test], cwd=ROOT, env=env, check=True, timeout=30)
        env.update(PARITY_XML=args.fixture.resolve().as_posix() if args.fixture else ":sample:",
                   POB2_TEST_TOOLS=TOOLS.as_posix(), TESTDIR=profile.as_posix(), POB2_PROFILE=profile.as_posix(), POB2_PLUGIN=release,
                   POB2_HEADLESS_SRC=(tmp/"stubs").as_posix(),
                   POB2_NATIVE_PATH=(native/("?.dll" if win else "?.dylib")).as_posix())
        for phase in ("original", "localized", "updated"):
            mode = "localized" if phase == "updated" else phase
            if phase == "updated":
                env.update(plugin_snapshot(tmp/mode, profile, args.plugin_package))
                if args.squire_profiles:
                    require(env["POB2_TEST_SQUIRE_ACTIONS"] == "1", "实装回归需要侍从 2.0 插件")
                    # Lua on Windows may not understand the original UTF-8 filenames.
                    for i, src in enumerate(args.squire_profiles, 1):
                        dest = profile / f"squire-{i}.xml"
                        dest.write_bytes(src.read_bytes())
                        env[f"POB2_SQUIRE_PROFILE_{i}"] = dest.as_posix()
                if not args.app:
                    require(env["POB2_TEST_CRAFT"] == "1", "候选安装器缺少涂油与增幅器")
            boot = {}
            if phase == "localized" and b"POB2_MANAGED_ENGINE" in (tmp/mode/"Launch.lua").read_bytes():
                session = profile/"engine-test"
                session.mkdir()
                boot = dict(POB2_MANAGED_ENGINE="1", POB2_SESSION=session.as_posix())
            result = subprocess.run([*runner, TOOLS/"check_parity.lua"], cwd=tmp/mode, check=True,
                                    env=dict(env, PARITY_MODE=mode, **boot), encoding="utf-8", stdout=subprocess.PIPE,
                                    timeout=420)
            if boot:
                require("PASS\tmanaged engine" in result.stdout, "独立引擎启动检查失败")
                print("PASS: managed engine readiness without a plugin snapshot")
            require(f"PASS\t{mode}\t{version}\t" in result.stdout, "未完成同版计算校验")
            if phase == "updated":
                require("PASS\tplugin snapshot" in result.stdout, "插件包未成功激活")
                for key in ("BRIDGE", "HIDDEN", "SETS"):
                    require(key+"\t" in result.stdout, "未完成天赋规划回归 " + key)
                if env["POB2_TEST_IMPORT"] == "1":
                    require("IMPORT\t" in result.stdout, "未完成导入时保留任务奖励回归")
                if env["POB2_TEST_CRAFT"] == "1":
                    for key in ("ANOINT", "AUGMENTS", "CRAFT_PANEL"):
                        require(key+"\t" in result.stdout, "未完成涂油与增幅器回归 " + key)
                if env["POB2_TEST_REGALIA"] == "1":
                    for key in ("CORRUPT_SOCKETS", "REGALIA_VARIANTS", "REGALIA"):
                        require(key+"\t" in result.stdout, "未完成华服和腐化孔回归 " + key)
                if env["POB2_TEST_SQUIRE"] == "1":
                    for key in ("SQUIRE", "SQUIRE_OWNER", "SQUIRE_GEAR"):
                        require(key+"\t" in result.stdout, "未完成侍从插件回归 " + key)
                if env["POB2_TEST_MAGEBLOOD"] == "1":
                    require("MAGEBLOOD\t" in result.stdout, "未完成法师之血回归")
                if env["POB2_TEST_SQUIRE_LIVE"] == "1":
                    require("SQUIRE_LIVE\t" in result.stdout and "GEAR\tSquire" in result.stdout,
                            "未完成侍从联动或装备顾问回归")
                if env["POB2_TEST_SQUIRE_IMPORT"] == "1":
                    for key in ("SQUIRE_IMPORT", "SQUIRE_COMBAT", "SQUIRE_PASTE"):
                        require(key+"\t" in result.stdout, "未完成侍从装备导入和战斗条件回归 " + key)
                for key in SQUIRE_TESTS:
                    if env["POB2_TEST_" + key] == "1":
                        require(key+"\t" in result.stdout, "未完成侍从 2.0 回归 " + key)
                if args.squire_profiles:
                    for i in range(1, 4):
                        require(f"SQUIRE_PROFILE\t{i}\t" in result.stdout, f"未完成侍从实装回归 {i}")
                if env["POB2_TEST_SYNC"] == "1":
                    require("LOCAL_SYNC\t" in result.stdout and "SYNC_HELP\t" in result.stdout,
                            "未完成本地存档、角色同步和导入帮助回归")
                print("PASS: launcher snapshot, startup confirmation and plugin calculation parity")
            for line in result.stdout.splitlines():
                if line.startswith(("SCAN\t", "FIXES\t", "GAINS\t", "TREE\t", "BRIDGE\t", "HIDDEN\t", "SETS\t",
                                    "MIRROR_WORDS\t", "IMPORT\t", "LOCAL_SYNC\t", "SYNC_HELP\t", "ANOINT\t", "AUGMENTS\t", "CRAFT_PANEL\t",
                                    "MAGEBLOOD\t", "SQUIRE_LIVE\t", "GEAR\tSquire",
                                    "SQUIRE_IMPORT\t", "SQUIRE_COMBAT\t", "SQUIRE_PASTE\t", "SQUIRE_ATTRIBUTES\t",
                                    "SQUIRE_INPUTS\t", "SQUIRE_ENGINE\t", "SQUIRE_ACTIONS\t", "SQUIRE_PROFILE\t",
                                    "REGALIA\t", "REGALIA_VARIANTS\t", "CORRUPT_SOCKETS\t", "SQUIRE\t", "SQUIRE_OWNER\t", "SQUIRE_GEAR\t")):
                    print(line)
            if mode == "localized":
                require(f"CLIENT\t{release}\n" in result.stdout, "客户端显示版本不符")
                print("PASS: client version", release, phase)
                require("PASS\tplugin manager," in result.stdout, "未完成插件回归测试")
                require("FIXES\t" in result.stdout, "未完成近战计算插件测试")
                require("TREE\t" in result.stdout, "未完成全树原版对照")
                require("GAINS\t" in result.stdout, "未完成条件天赋回归")
                print("PASS: plugins, gear advisor, native rankings and Chinese search")
            print(result.stdout.strip().splitlines()[-1])


if __name__ == "__main__":
    main()
