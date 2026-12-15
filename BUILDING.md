# 构建与验证

安装器只使用 Go 标准库。仓库包含中文界面覆盖文件、字形图集、手工词表、转换字典、Mac 启动器源码和许可。打包阶段无需上游游戏资源。

## 生成两个平台的安装 ZIP

在 Apple Silicon Mac 上安装 Go、Python 3 和 Xcode Command Line Tools。在仓库根目录运行下列命令。首版使用 Go 1.27.0 编译，安装包支持 macOS 13 及以上。

```sh
python3 tools/package.py
```

脚本编译本机 C++ 启动器，执行 Go 单元测试，以 `CGO_ENABLED=0` 构建两个平台的安装器，并将 ZIP 和 SHA256SUMS.txt 输出到 `dist/`。在 Windows 上仅编译 Windows 安装器可使用 `go build -trimpath -buildvcs=false -o PoB2-ZH-Builder.exe .`。再分发请一并附上原始声明和许可。

## 本地原包安装

把以下上游文件按原文件名放在安装器可执行文件旁。安装器优先使用本地文件，缺失时联网。若要禁止联网，命令行添加 `-offline`。可加 `-batch` 在完成时直接退出。文件名、下载 URL、SHA-256 与大小限制见 [sources.go](sources.go)。

- 两个平台都需要 [PathOfBuildingCommunity-PoE2-Portable.zip](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.26.0/PathOfBuildingCommunity-PoE2-Portable.zip)。Mac 复用其中的 Lua、字体和数据，跳过 Windows 的 EXE 和 DLL。
- Mac 还需要 [PathOfBuilding-Mac-PoE2.dmg](https://github.com/stevschmid/PathOfBuilding-Mac/releases/download/mac-v0.1.4/PathOfBuilding-Mac-PoE2.dmg)。通过 macOS 的 hdiutil 在临时目录转换镜像，无需挂载。提取的 7 个动态库、图标、证书会再次逐一校验。运行库偏移仅适用于该版本。
- 两个平台都需要 [zh_TW 目录](https://github.com/woolkingx/PathOfBuilding-PoE2-i18n/tree/8bca2c7351c7f18cd8eb4b5ba345e0b49f3c11ed/locale/zh_TW/LC_MESSAGES) 中的 `pob.po`、`stats.po`、`items.po`、`passives.po`、`skills.po`，请下载原始字节，避免编辑器更改换行。

## 维护与测试

- [dictionary.go](dictionary.go) 读取固定格式的 PO，过滤数值不一致的条目，生成 Lua 词典和数值模板。[lang/ui.json](lang/ui.json) 存放界面译文，[lang/manual.json](lang/manual.json) 优先级最高。译文只用于显示与搜索。
- [overlay](overlay) 与上游便携版的相对路径一致。Lua 修改以 v0.26.0 为基准。更新上游时须复查涉及的控件、账号入口、商店请求和更新逻辑，重新验证原包摘要与镜像偏移。
- 修改字形时可安装 Pillow、fonttools，使用 [Font.txt](overlay/ZhCN/Font.txt) 中指定版本的字体运行 `python3 tools/mkatlas.py lang/ui.json lang/manual.json --font /path/to/font.ttf --out overlay/ZhCN`。图集排列取决于文本频率，发布版已包含成品。保留字形和字体许可。
- 打包后可执行 `go test -count=1 ./...`。集成测试另设环境变量 `POB_TEST_ORIGINALS` 指向含上述已校验文件的可写测试目录，执行 `go test -count=1 -run TestLocalPortable -v`，成功后会在指定目录保留新生成的 Windows 便携版。测试不覆盖已有目录。
- 提交前检查 ZIP 完整性，核对下载摘要和 Windows 原始二进制，复查应用签名，并验证导入、保存重载、中文搜索、切换语言及两端计算结果。不提交测试用的个人构筑。
