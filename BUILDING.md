# 构建与验证

安装器只使用 Go 标准库。仓库包含中文插件及版本适配器、字形图集、手工词表、转换字典、Mac 启动器源码和许可。打包阶段无需上游游戏资源。

当前正式版为中文客户端 1.8.0，原版引擎 0.28.0。1.7.1 及更早版本的启动器不支持独立引擎更新。老用户本次请保存构筑，在「更新管理」中选择「备份存档」，另行复制自选目录中的构筑。退出旧版，将新版安装器解压到新目录并运行，保留旧版及其存档。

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
- 兼容清单的 files 记录了界面适配点和装备顾问依赖的原始文件 SHA-256。reuse 中的原版和字体目录摘要按相对路径逐字节排序，对每个文件依次写入 UTF-8 相对路径、零字节、SHA-256 原始 32 字节，再求整体 SHA-256。更换版本要同步更新 sources.go、兼容表、版本专用适配器、词表和测试辅助文件的固定摘要。

## 验证独立引擎更新

1.8.0 是首次支持独立更新的启动器。从 0.28.0 升级到后续已适配版本时，维护者按[离线准备与维护](docs/engine-updates.md#离线准备与维护)使用 `go run ./cmd/pluginpack engine`。分别传入 `-from 0.28.0`、对应的 `-platform`、经过测试的新安装目录 `-source`、目标原版 ZIP `-archive` 和输出目录 `-out`。该命令生成并验签文件，不会自动发布。普通用户安装和本地构建无需执行。

1. 先按 [兼容清单](compatibility.json) 验证目标原包、适配器和插件，在两个平台运行同版对照。只有目标引擎版本更高、平台和启动器 ABI 匹配并通过验签的适配包才允许安装。启动器协议或原生运行库需要变更时，重新发布安装器。
2. [引擎更新模块](internal/enginepack) 按当前运行的引擎版本和平台查询 `engine-updates` 分支。对于 0.28.0 客户端，文件名分别为 `0.28.0-darwin-arm64.json` 和 `0.28.0-windows-amd64.json`。这里的版本是升级起点。适配包携带目标清单和匹配插件，原版文件优先复用经过验证的本机 Core 或缓存，缺少时下载并核对摘要。未发布适配包时无需创建空文件。
3. 运行 `go test -count=1 ./internal/enginepack ./cmd/player`，用 LuaJIT 在仓库根目录运行 `luajit tools/test_plugin_panel.lua`。在测试档案中打开「更新管理」→「原版引擎更新」→「检查适配包」。核对「下载并准备更新」、取消、续传、撤销待切换引擎、重启后试运行和失败回退。确认引擎更新与待应用的插件、恢复快照和整版回退互斥。
4. 「检查原版」只查询上游发布。实际运行版本以「更新管理」顶部为准。不要覆盖 Core、Runtime 或用户存档来模拟切换。发布后按[镜像说明](tools/GITEE_MIRROR.md)核对 GitHub 和 Gitee 两端文件。

## 自动检查

- upstream.yml 每 6 小时及手动检查上游发布，仅比较新旧原包，不执行候选代码。tools/check_upstream.py 可用 --base 和 --candidate 比较本地文件，--strings 可在本地导出英文候选。检查通过不代表自动批准。
- candidates.yml 在主分支改动或手动触发时构建两平台候选安装器，并用合成构筑对照同版本引擎。仅保留安装器和摘要供人工审核，不发布 Release。使用 python3 -B tools/test_candidate.py --app 已构建的应用路径 --headless-src 上游源码的src目录 可离线复测。
- 在 candidates.yml 手工运行时可选择 Windows。此模式在 Intel Mac 交叉构建两个平台的安装器并核对架构，在 Windows x64 下载当次构建、检查两份 ZIP 摘要、安装并用原版 LuaJIT 运行相同的引擎与插件回归。默认自动构建仍用 Apple Silicon。发布插件前也应在本机 Mac 上验证实际签名更新包。Windows 可在可信安装目录外用 `python -X utf8 -B tools/test_candidate.py --app C:/PoB2-ZH --plugin-package dist/0.28.0-1.8.0.json` 复测，升级原版时需重新核对原版 lua51.dll 的摘要。
- zh-words.yml 仅发布兼容的纯数据词包。写入权限限主仓库 main 的发布任务。所有 GitHub 工作流在合入默认分支并启用 Actions 后运行。

## 本地原包安装

把以下原件按原文件名放在安装器旁，或放入同目录下的 `PoB2-Sources`。安装器先读同目录文件，再读该子目录，随后检查当前用户下载缓存，仍缺文件时才联网。用户提供的文件校验失败会停止，已损坏的下载缓存可在联网模式下重建。`-offline` 禁用联网，`-batch` 完成后直接退出，`-full` 跳过旧版应用复用，仍检查本机原件缓存。

运行 `PoB2-ZH-Builder -prepare windows` 可导出六个 Windows 原件。选择 `-prepare mac` 或 `-prepare both` 会多准备一个 Mac 运行库。Windows 的程序名为 `PoB2-ZH-Builder.exe`。可与 `-offline` 合用，不能和 `-reuse` 或 `-full` 合用。导出遇到已存在且内容不同的文件会停止，不覆盖该文件。

文件名、精确字节数和 SHA-256 见 [sources.go](sources.go)。地址和续传逻辑见 [download.go](download.go)。升级引擎时一并复核官方 API 的附件 ID、备用地址、词表提交及长度、摘要和兼容清单。可设置 `POB_TEST_DOWNLOADS_LIVE` 为上游原件目录，再运行 `go test -count=1 -run TestReadOnlyLiveInstallSources -v .` 测试各入口。此项会联网，使用临时文件，每个大文件仅请求末尾 256 KiB，最后检查整份文件的 SHA-256。

- 两个平台都需要 [PathOfBuildingCommunity-PoE2-Portable.zip](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/download/v0.28.0/PathOfBuildingCommunity-PoE2-Portable.zip)。Mac 复用其中的 Lua、字体和数据，跳过 Windows 的 EXE 和 DLL。
- Mac 还需要 [PathOfBuilding-Mac-PoE2.dmg](https://github.com/stevschmid/PathOfBuilding-Mac/releases/download/mac-v0.1.4/PathOfBuilding-Mac-PoE2.dmg)。通过 macOS 的 hdiutil 在临时目录转换镜像，无需挂载。提取的 7 个动态库、图标、证书会再次逐一校验。运行库偏移仅适用于该版本。
- 两个平台都需要 [zh_TW 目录](https://github.com/woolkingx/PathOfBuilding-PoE2-i18n/tree/8bca2c7351c7f18cd8eb4b5ba345e0b49f3c11ed/locale/zh_TW/LC_MESSAGES) 中的 `pob.po`、`stats.po`、`items.po`、`passives.po`、`skills.po`，请下载原始字节，避免编辑器更改换行。

## 词条热更新

[维护流程及版本规则](hotfix/README.md) 对应当前通道 `0.28.0-zh.1`。旧版 `0.26.0-zh.3` 单独保留。词库通道只接收纯文本，工具和工作流负责校验与生成累计词表。更换客户端兼容版本时，应同步修改工作流、词表文件名、生成器和 WordPack.lua 中的版本号，保留旧客户端的发布文件。

## 维护与测试

- [dictionary.go](dictionary.go) 读取固定格式的 PO，过滤数值不一致的条目，生成 Lua 词典和数值模板。[lang/ui.json](lang/ui.json) 存放界面译文，[lang/manual.json](lang/manual.json) 提供人工修订。[Additional.lua](overlay/ZhCN/Additional.lua) 在界面加载时应用补充词条、数值模板及按技能标识索引的说明，优先于生成词库。[Rules.lua](overlay/ZhCN/Rules.lua) 处理动态文案与中文换行。译文只用于显示与搜索。
- [适配器](plugins) 与 [中文插件](overlay/ZhCN) 分离。Lua 修改以 v0.28.0 为基准。更新上游时须复查涉及的控件、账号入口、商店请求和更新逻辑，重新验证原包摘要与镜像偏移。
- 修改字形时可安装 Pillow、fonttools，使用 [Font.txt](overlay/ZhCN/Font.txt) 中指定版本的字体运行 `python3 tools/mkatlas.py lang/ui.json lang/manual.json --font /path/to/font.ttf --out overlay/ZhCN`。图集排列取决于文本频率，发布版已包含成品。保留字形和字体许可。
- 打包后可执行 `go test -count=1 ./...`。集成测试另设环境变量 `POB_TEST_ORIGINALS` 指向含上述已校验文件的可写测试目录，执行 `go test -count=1 -run TestLocalPortable -v`，成功后会在指定目录保留新生成的 Windows 便携版。测试不覆盖已有目录。
- 提交前检查 ZIP 完整性，核对下载摘要和 Windows 原始二进制，复查应用签名，并验证导入、保存重载、中文搜索、切换语言及两端计算结果。不提交测试用的个人构筑。


## 发布插件包

1.8.0 的插件包为 `0.28.0-1.8.0.json`。1.7.0 和 1.7.1 继续使用旧通道 `0.26.0-1.7.0.json`。两个通道的修订号独立递增，不能跨通道复用签名包。改变兼容清单的任何字节都会改变签名包目标。发布正式版、插件或词库后，[GitHub Actions 自动同步 Gitee](tools/GITEE_MIRROR.md)，不再需要单独上传。jsDelivr 只作为签名插件包的备用入口。

1.7.0 起，安装器内置公钥和启动检查。玩家自己构建应用不需要私钥。维护者在仓库根目录运行以下命令。第一条只在 dist 生成并验证快照。第二条会写入 GitHub 的 plugin-updates 分支，示例中的修订号应按当前通道递增。

```sh
python3 -B tools/publish_plugins.py --revision 1
python3 -B tools/publish_plugins.py --revision 1 --publish
```

发布只允许已提交、工作区干净、与线上 main 同步且 candidates.yml 通过的版本。发布工具通过 GitHub CLI 获取已有文件，核对当前签名、文件版本和 Git blob 摘要，写入并读回复核。客户端只访问固定仓库对应原版和启动器的文件，例如 `plugin-updates` 分支根目录的 `0.28.0-1.8.0.json`。GitHub 缓存可能短暂返回旧内容。

维护者的 Ed25519 私钥保存在本机 `~/.config/PoB2-ZH/plugin-signing.key`，需要单独安全备份。不要放入仓库、安装包、日志或 Actions。公钥在 `internal/pluginpack/release.pub`。仅在首次建立独立发行通道时使用空白公钥文件和 `go run ./cmd/pluginpack keygen`。更换或丢失密钥需要分发带新公钥的启动器。签名可验证包的来源，不能替代代码审查，Lua 代码与应用具有相同权限。

[允许更新的文件](internal/pluginpack/pack.go) 覆盖计算修复、装备升级顾问、天赋规划、公共适配器与部分中文显示模块。每个修订包含一份完整快照。保持 compatibility.json 不变，调整插件版本只修改 plugins/Catalog.lua。原版升级使用单独的引擎适配包。改动启动器、更新协议、原生运行库或允许范围时需要新安装器。兼容清单的原始字节摘要、原版、主程序版本和 ABI 必须完全匹配。新通道应更换主程序版本。

只在启动时载入验签过的快照，不修改 Core、安装目录、整版运行槽或存档。启动器按兼容清单分隔活动版、前一版和候选包。试载前记录状态，主界面及插件检查通过后才确认。试载中断或失败后恢复原插件并暂停自动更新。紧急撤回请用更高修订重新签发已验证的代码，客户端不会接受旧修订或同号不同内容。关闭应用前可取消待应用更新。

### 验证天赋规划

天赋规划有独立的 F8 开关。模块位于已签名范围内的 `plugins/CalcFixes/TreeMain.lua`、`WeaponTrees.lua` 和 `HiddenView.lua`，使用 0.28.0 的原始节点、XML 格式和武器精通替换逻辑。任务奖励在各组之间共享，免费精通不占武器组点数。只在 1.0 树启用修复。连接检查先验证同组前置，再检查是否能抵达起点，最后登记退款依赖。此前的顺序会把中心点排除在可用路线外。

本地测试签名插件包时可在现有 `tools/test_candidate.py --app` 命令后加 `--plugin-package dist/0.28.0-1.8.0.json`。脚本会先验签，随后向隔离内存快照加入测试标记，分别验证原版、内置版和更新后版本。合成用例在 `tools/test_bridge.lua`、`tools/test_weapon_trees.lua`、`tools/test_hidden_view.lua`。上游更新时请先复核桥接、武器精通计数与可见性规则，勿将 1.0 树限定直接放宽。

### 验证角色同步和导入帮助

沿用上一节的验签测试。角色同步和导入帮助均在已签名模块目录内，使用原版导入流程，角色同步与帮助的 F8 开关相互独立。检查输出中的 `IMPORT`、`LOCAL_SYNC` 和 `SYNC_HELP`，覆盖 19 个任务奖励节点、只读 XML、八个帮助入口、七页双语图解、角色更新范围、异步下载和失败恢复。链接相关回归使用离线模拟，不提交任何角色信息。

Windows 手工测试从正式版根目录运行 `PoB2-ZH.exe`，记录更新管理中显示的当前修订号，保存测试流派的副本。下载插件更新并正常重启，确认 F8 有七个插件。用副本验证「仅更新角色」和保留奖励，再按需回退插件并重启，检查流派与偏好仍在。按 F6 检查侍从独立装备和伤害估算，确认切换侍从物品不改变角色穿戴。

## 添加内置功能插件

1. 在 `plugins/模块名/Main.lua` 返回一个新表，提供 `:open()`，并按需实现 `:init(app, manager)`、`:tick()` 和 `:shutdown()`。长任务在多帧之间分批执行，停用时释放临时状态。可参考 `plugins/GearAdvisor/`。
2. 在 `plugins/Catalog.lua` 添加唯一的小写英文 ID、版本、API 版本、适配引擎列表、模块名 `Adapter/模块名/Main`、默认开关、中英文名称和摘要。每个已适配的插件都能从 F8 面板打开，无需改动上游启动文件。更新引擎时也要复查新插件所依赖的文件，并记录在 `compatibility.json` 中。
3. 调用 `manager:popup(id, ...)` 打开弹窗，参数同原版 `main:OpenPopup`。用 `manager:guard(id, callback)` 包住额外回调，防止实例停用之后继续响应事件。回调错误会使该插件暂停，重新打开管理器可重试。所有内置 Lua 代码与应用在同一进程运行，故障处理不能阻止恶意行为或死循环。只打包经过审核的代码。
4. 插件开关仅在当前档案下保存，文件为 `PoB2-plugin-<id>.txt`，只接受 on 和 off。新档案使用清单默认值。受支持的功能模块可使用签名插件包升级，词库更新通道不下发代码。
5. 在 Mac 上运行 `python3 -B tools/test_candidate.py --app /路径/PoB2-ZH.app --headless-src /路径/PathOfBuilding-PoE2/src`，覆盖管理器、排序、试穿、回退和原版数值对照。可用 `--fixture /路径/本地构筑.xml` 对另一份构筑做只读回归。公开 CI 使用合成构筑。

### 计算修复和中文输入回归

清单中 `autoStart = true` 的插件随主界面启动，在载入第一个构筑前初始化。停用时必须释放自己注册的回调。其他插件仍然按需加载。

- [计算修复](plugins/CalcFixes/Main.lua) 核对原生支持并保留上游数据和手动配置。0.28.0 已原生支持此前核查的 28 个近战伤害段，插件不再接管技能构造。检查顺序为清单引擎版本、`CalcActiveSkill.lua` 摘要、技能标识与段名、原版 MAIN / CALCS / CALCULATOR 三个模式及当前伤害段的标记。关闭后恢复原函数并通知当前构筑和对比页重算。
- 升级引擎时查看上游检查报告里的技能数据和计算代码改动。在同版原包上运行 [扫描器](tools/scan_skill_flags.lua) 和 [逐段对照测试](tools/test_calc_fixes.lua)，移除上游已修复的规则，再决定是否适配其余项。扫描器列出的是待审范围，空表不能作为给所有伤害段添加近战标记的依据。
- [同版对照](tools/check_parity.lua) 先在停用修复时比较原版数值，再启用插件检查天赋、物品、词缀、开关还原和装备顾问。启用时的数值可随修复变化。测试检查启停插件时技能构造函数保持一致，并核对原版近战加成。
- [天赋输入](overlay/ZhCN/TreeInput.lua) 只在本应用的天赋或配置搜索框获得焦点时尝试恢复丢失的已提交字符。保留原生输入法和快捷键，已有宿主回调时退出。升级 SimpleGraphic 后应在两平台检查输入法预编辑、提交、连续输入、选中替换、回删和重开构筑。无窗口测试覆盖字符转交、粘贴、混合搜索和存档不变。

[条件天赋](plugins/CalcFixes/ConditionalGains.lua) 仅对锁定版本检查缓存和实时解析结果。[规则表](plugins/CalcFixes/Passives.lua) 按原文精确匹配，在原版多行合并后仅补充未识别或部分识别的天赋。完整结果及原版有意留空的列表均保留。0.28.0 原版已经解析 96 条规则中的 3 条，当前插件补充 93 条。插件停用时撤销配置条件与装备回调。原版仍负责天赋分配、武器组、伤害转化和抗性。

[全树对照](tools/scan_passives.lua) 在独立进程中比较节点、职业选项和永恒珠宝替换节点的每条解析结果。[消耗条件测试](tools/test_conditional_gains.lua) 与[场景测试](tools/test_passive_conditions.lua) 覆盖原生支持检测、技能限制、互斥设定、头盔比较和开关恢复。升级原版时，先复查新解析结果，再更新适配版本和测试基准。不要直接放宽版本检测。

### 装备顾问回归

用 `python3 -B tools/test_candidate.py --app /path/to/PoB2-ZH.app --headless-src /path/to/PathOfBuilding-PoE2/src` 对比同版原包。默认使用合成构筑，可另加 `--fixture /path/to/build.xml` 只读检查本地构筑。测试覆盖原版指标与 XML 往返、任务奖励重算、现装分数、传奇覆盖与排序、稀有词缀合法性、界面跳转和连续试穿。切换版本时同时复核原版的任务奖励表和稀有词缀数据。

[装备详情](plugins/GearAdvisor/ItemCard.lua) 复用原版装备提示。更新引擎时，复核 `Classes/ItemsTab.lua` 的 `AddItemTooltip` 及 `TooltipHost`、`Tooltip`、`Control` 的绘制接口。分别在现装、传奇榜、稀有目标和手动试穿候选上悬停并点击，对照原版装备页的稀有度、品质、需求和词缀。再切换语言、栏位与试穿方案，核对显示的装备和当前选择一致。

在 `Preview.lua` 中，主副手的试穿复用原版 `Calcs.getMiscCalculator` 关闭 Full DPS 时的计算步骤，额外读取试穿后的主技能和武器组。升级时对照 `CalcActiveSkill.lua` 的技能限制和 `Calcs.lua` 的计算路径。添加副本使用 [Equipment.lua](plugins/GearAdvisor/Equipment.lua) 调用原版 `AddItem(item, true)`。回归测试覆盖筛选后的定位、未穿戴、原版撤销和重做、未保存编辑保护，以及模拟装备的主技能伤害和有效生命一致性。

## 验证涂油与增幅器

`equipment-craft` 通过 `Adapter/CalcFixes/CraftMain` 加载，可独立启停。0.28.0 使用原版的涂油配方和图标，插件补充材料名搜索、物品试算和比较。旧版 `tools/craft_recipes.py` 只适用于 0.26.0 的备用配方，勿用它覆盖当前配方。

使用前文的 `tools/test_candidate.py` 验证内置模块和对应版本的签名插件包。检查输出中的 ANOINT、AUGMENTS、CRAFT_PANEL。测试覆盖 963 项配方和 96 个排序选项。无装备的测试流派会显示 AUGMENTS 0，独立的装备样本测试仍会执行。

升级引擎时复核 `recipe`、`infoRecipe`、NotableDBControl、物品涂油解析和 ModRunes，检查同名节点、腐化额外孔位、不败亡者的镶嵌加成、武器组和撤销后重读。增幅器通过原版物品重建和替换计算器试算，避免把增幅效果重复抄入显式词缀。
