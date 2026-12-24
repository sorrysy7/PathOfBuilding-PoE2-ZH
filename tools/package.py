"""Build the two public installers from a fixed allowlist. No runtime download."""
from pathlib import Path
from hashlib import sha256
import os
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'dist'
BINARY = 'PoB2-ZH-Builder'
TARGETS = [('darwin', 'arm64', 'macOS-arm64'), ('windows', 'amd64', 'Windows-x64')]


def run(*args, **settings):
    env = dict(os.environ, CGO_ENABLED='0', **settings)
    subprocess.run(args, check=True, cwd=ROOT, env=env)


def add(archive, path, data, mode=0o644):
    info = ZipInfo(path, date_time=(2026, 12, 15, 0, 0, 0))
    info.create_system = 3
    info.external_attr = (0o100000 | mode) << 16
    info.compress_type = ZIP_DEFLATED
    archive.writestr(info, data)


def build(os_name, arch, platform):
    mac = os_name == 'darwin'
    tool = BINARY if mac else BINARY+'.exe'
    run('go', 'build', '-trimpath', '-buildvcs=false', '-ldflags=-s -w',
        '-o', str(OUT / tool), '.', GOOS=os_name, GOARCH=arch)
    name = 'PoB2-ZH-'+platform
    prefix = name+'/'
    path = OUT / (name+'.zip')
    with ZipFile(path, 'w') as archive:
        add(archive, prefix+tool, (OUT/tool).read_bytes(), 0o755)
        if mac:
            add(archive, prefix+'Install.command',
                b'#!/bin/sh\nset -eu\ncd -P "$(dirname "$0")"\nexec ./PoB2-ZH-Builder "$@"\n', 0o755)
            add(archive, prefix+'Prepare-Offline.command',
                b'#!/bin/sh\nset -eu\ncd -P "$(dirname "$0")"\nexec ./PoB2-ZH-Builder -prepare menu "$@"\n', 0o755)
        else:
            add(archive, prefix+'Prepare-Offline.cmd',
                b'@echo off\r\nsetlocal DisableDelayedExpansion\r\n'
                b'"%~dp0PoB2-ZH-Builder.exe" -prepare menu %*\r\nexit /b %errorlevel%\r\n')
        for key in ('README.md','BUILDING.md','compatibility.json','hotfix/README.md',
                    'docs/engine-updates.md','docs/regalia-sockets.md','docs/squire-dps.md','docs/mageblood.md',
                    'docs/import-share.png','docs/import-share.html','NOTICE.txt','LICENSE','overlay/ZhCN/OFL.txt','overlay/ZhCN/Font.txt',
                    'licenses/Apache-2.0.txt','licenses/Go.txt','licenses/MPL-2.0.txt',
                    'licenses/PathOfBuilding-Mac.txt','licenses/PathOfBuilding-PoE2.md',
                    'licenses/SimpleGraphic.txt','licenses/THIRD-PARTY.txt','licenses/Translations.md'):
            add(archive,prefix+key,(ROOT/key).read_bytes())
        instructions = (ROOT/'tools'/('mac.txt' if mac else 'win.txt')).read_text(encoding='utf-8')
        add(archive, prefix+'安装说明.txt',instructions.replace('\n','\r\n').encode('utf-8-sig'))
    with ZipFile(path) as archive:
        assert archive.testzip() is None
    return sha256(path.read_bytes()).hexdigest()+'  '+path.name+'\n'


def main():
    OUT.mkdir(exist_ok=True)
    run('/usr/bin/clang++', '-std=c++17', '-O2', '-mmacosx-version-min=11.0',
        '-arch', 'arm64', '-Wl,-rpath,@executable_path', 'mac/start.cpp', '-o', 'mac/launcher')
    for os_name, arch, platform in TARGETS:
        flags = "-s -w -X main.contract=" + sha256((ROOT / "compatibility.json").read_bytes()).hexdigest() + (" -H=windowsgui" if os_name == "windows" else "")
        run("go", "build", "-trimpath", "-buildvcs=false", "-ldflags="+flags,
            "-o", "generated/player-"+os_name, "./cmd/player", GOOS=os_name, GOARCH=arch)
    run('go', 'test', '-count=1', './...')
    sums = ''.join(build(*target) for target in TARGETS)
    (OUT / 'SHA256SUMS.txt').write_bytes(sums.encode('ascii'))
    print(sums, end='')


if __name__ == '__main__':
    main()
