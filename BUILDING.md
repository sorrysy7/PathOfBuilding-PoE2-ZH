# 构建与验证

安装器只使用 Go 标准库。仓库包含中文插件及版本适配器、字形图集、手工词表、转换字典、Mac 启动器源码和许可。打包阶段无需上游游戏资源。

## 生成两个平台的安装 ZIP

在 Apple Silicon Mac 上安装 Go、Python 3 和 Xcode Command Line Tools。在仓库根目录运行下列命令。首版使用 Go 1.27.0 编译，安装包支持 macOS 13 及以上。

```sh
python3 tools/package.py
```

脚本编译本机 C++ 启动器，执行 Go 单元测试，以 `CGO_ENABLED=0` 构建两个平台的安装器，并将 ZIP 和 SHA256SUMS.txt 输出到 `dist/`。脚本先编译两个平台的启动器并绑定兼容清单摘要。构建完整安装器请运行上述脚本，单独执行 go build 不会生成所需的两个启动器。再分发请保留原始声明和许可。

## 版本隔离

- 在 Core/引擎版本 中保存通过 SHA-256 核验的原始组件。Windows 完整保留原版原文件。Mac 仅取所需资源，原始 Lua 和 manifest 内容不变，使用单独的 Apple Silicon 运行库。
- 在 Plugins/插件版本 下安装独立模块。运行目录按文件清单摘要生成，启动器先检查本机兼容清单和文件摘要，再把运行副本的原版 Launch.lua 以 OriginalLaunch.lua 保留。Bootstrap 作为运行副本入口，检查启动及界面适配点后在内存中加载。计算模块使用原版。
- 启动器在成功渲染 3 帧后才切换记录。新候选未完成初始化并退出时，尝试之前可用的本地组合。插件与原版有不兼容改动时必须适配并重新验证。仅兼容相同启动器协议，原生 ABI 改变时须同时更新启动器。保留旧应用作为独立回退路径。
- 安装器可用 -reuse 原独立版路径 指定要复用的本机原版。Mac 传入 .app，Windows 传入 PoB2-ZH 文件夹。默认尝试上次成功启动的同引擎安装源。复用校验失败时不自动信任本机文件，使用 -full 可重新获取已批准原包。密钥及程序代码不经词库通道传输。
- 兼容清单的 files 是 14 个适配点的原始文件 SHA-256。reuse 中的原版和字体目录摘要按相对路径逐字节排序，对每个文件依次写入 UTF-8 相对路径、零字节、SHA-256 原始 32 字节，再求整体 SHA-256。更换版本要同步更新 sources.go、兼容表、版本专用适配器、词表和测试辅助文件的固定摘要。

## 自动检查

- upstream.yml 每 6 小时及手动检查上游发布，仅比较新旧原包，不执行候选代码。tools/check_upstream.py 可用 --base 和 --candidate 比较本地文件，--strings 可在本地导出英文候选。检查通过不代表自动批准。
- candidates.yml 在主分支改动或手动触发时构建两平台候选安装器，并用合成构筑对照同版本引擎。仅保留安装器和摘要供人工审核，不发布 Release。使用 python3 -B tools/test_candidate.py --app 已构建的应用路径 --headless-src 上游源码的src目录 可离线复测。
- zh-words.yml 仅发布兼容的纯数据词包。写入权限限主仓库 main 的发布任务。所有 GitHub 工作流在合入默认分支并启用 Actions 后运行。

## 本地原包安装

把以下上游文件按原文件名放在安装器可执行文件旁。安装器优先使用本地文件，缺失时联网。若要禁止联网，命令行添加 `-offline`。可加 `-batch` 在完成时直接退出。文件名、下载 URL、SHA-256 与大小限制见 [sources.go](sources.go)。

- 两个平台都需要 [PathOfBuildingCommunity-PoE2-Portable.zip](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.26.0/PathOfBuildingCommunity-PoE2-Portable.zip)。Mac 复用其中的 Lua、字体和数据，跳过 Windows 的 EXE 和 DLL。
- Mac 还需要 [PathOfBuilding-Mac-PoE2.dmg](https://github.com/stevschmid/PathOfBuilding-Mac/releases/download/mac-v0.1.4/PathOfBuilding-Mac-PoE2.dmg)。通过 macOS 的 hdiutil 在临时目录转换镜像，无需挂载。提取的 7 个动态库、图标、证书会再次逐一校验。运行库偏移仅适用于该版本。
- 两个平台都需要 [zh_TW 目录](https://github.com/woolkingx/PathOfBuilding-PoE2-i18n/tree/8bca2c7351c7f18cd8eb4b5ba345e0b49f3c11ed/locale/zh_TW/LC_MESSAGES) 中的 `pob.po`、`stats.po`、`items.po`、`passives.po`、`skills.po`，请下载原始字节，避免编辑器更改换行。

## 词条热更新

[维护流程及版本规则](hotfix/README.md) 适用于 zh.3 和独立版 1.0.0。客户端只接收纯文本，工具和工作流负责校验与生成累计词表。更换客户端兼容版本时，应同步修改工作流、词表文件名、生成器和 WordPack.lua 中的版本号，保留旧客户端的发布文件。

## 维护与测试

- [dictionary.go](dictionary.go) 读取固定格式的 PO，过滤数值不一致的条目，生成 Lua 词典和数值模板。[lang/ui.json](lang/ui.json) 存放界面译文，[lang/manual.json](lang/manual.json) 提供人工修订。[Additional.lua](overlay/ZhCN/Additional.lua) 在界面加载时应用补充词条、数值模板及按技能标识索引的说明，优先于生成词库。[Rules.lua](overlay/ZhCN/Rules.lua) 处理动态文案与中文换行。译文只用于显示与搜索。
- [适配器](plugins) 与 [中文插件](overlay/ZhCN) 分离。Lua 修改以 v0.26.0 为基准。更新上游时须复查涉及的控件、账号入口、商店请求和更新逻辑，重新验证原包摘要与镜像偏移。
- 修改字形时可安装 Pillow、fonttools，使用 [Font.txt](overlay/ZhCN/Font.txt) 中指定版本的字体运行 `python3 tools/mkatlas.py lang/ui.json lang/manual.json --font /path/to/font.ttf --out overlay/ZhCN`。图集排列取决于文本频率，发布版已包含成品。保留字形和字体许可。
- 打包后可执行 `go test -count=1 ./...`。集成测试另设环境变量 `POB_TEST_ORIGINALS` 指向含上述已校验文件的可写测试目录，执行 `go test -count=1 -run TestLocalPortable -v`，成功后会在指定目录保留新生成的 Windows 便携版。测试不覆盖已有目录。
- 提交前检查 ZIP 完整性，核对下载摘要和 Windows 原始二进制，复查应用签名，并验证导入、保存重载、中文搜索、切换语言及两端计算结果。不提交测试用的个人构筑。
