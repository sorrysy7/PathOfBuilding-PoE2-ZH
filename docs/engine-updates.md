# 1.8.0 正式版升级与原版引擎更新

**Windows x64 与 Apple Silicon Mac 从 1.7.1 或更早版本升级，都需要重新下载安装器一次。** 1.8.0 引入新版启动器，安装后直接使用原版 0.28.0。旧版插件更新、词库更新和手动覆盖 Core 都无法更新启动器。

| 平台 | 1.8.0 安装器 | 安装后启动 |
| --- | --- | --- |
| Windows x64 | [Gitee](https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/PoB2-ZH-Windows-x64.zip) · [GitHub](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/PoB2-ZH-Windows-x64.zip) | `PoB2-ZH\PoB2-ZH.exe` |
| Mac arm64 | [Gitee](https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/PoB2-ZH-macOS-arm64.zip) · [GitHub](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/PoB2-ZH-macOS-arm64.zip) | `PoB2-ZH.app` |

[安装和离线准备说明](../README.md) · [校验清单 · Gitee](https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/SHA256SUMS.txt) · [校验清单 · GitHub](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/download/v1.8.0/SHA256SUMS.txt)

## 从旧版升级到 1.8.0

1. 在旧版保存流派，按 **Ctrl+U → 备份存档**，再完全退出。旧版没有备份按钮时请复制 Builds 文件夹。自定义目录里的存档另存副本。
2. 保留旧应用，完整解压到新目录。Windows 双击 `PoB2-ZH-Builder.exe`，Mac 双击 `Install.command`。安装后打开新版，按 **Ctrl+U**，确认「正在运行的原版」为 **0.28.0**，中文客户端为 **1.8.0**。
3. 首次创建新档案时会从上次成功使用的独立档案复制已保存的流派和语言偏好。请核对主技能、武器组和下表各项，再另存为新文件。两个版本的修改不会互相同步，旧版可能读不全新版数据。

| 核对项目 | 0.28.0 中的变化 |
| --- | --- |
| 剔骨等近战技能 | 此前补齐的 24 个技能条目、28 个近战段已由原版判定。插件跳过这些修复。若曾手填剔骨 38% 或 18% 等临时补偿，请在「配置 → 自定义词缀」停用，避免重复加成。 |
| 条件天赋 | 低血时受击、过去 20 秒使用需要荣耀的技能、拥有图腾时的最大元素抗性由原版处理。旧荣耀选项可迁移。旧「低血受击」和新版条件的作用范围不同，请按场景设置「低血」与「近期被击中」。插件仍补充 93 条原版未完整解析的描述，包括本次消耗狂怒球的三种额外元素伤害。 |
| 任务奖励 | 到天赋树核对，或按 **F9 → 任务精魂** 跳转。三处剧情奖励分别为 30、30、40 点，另有恩惠可提供 10 点。仅已点亮的奖励生效，各武器组共用。顾问显示的 110 点上限不含装备。 |
| 涂油与增幅器 | 1.0 天赋树直接读取原版 **963** 个配方。保留中文材料搜索、同名节点编号、项链换油净收益排序和增幅器试算。可在物品页核对不败亡者已镶嵌孔数，模拟腐化多一孔。空孔不会增加华服的按孔属性。 |
| 武器组与侍从 | 武器大师的免费武器精通分配交给原版。天赋规划继续提供按组对比和隐藏点提示。按 **F6** 可单独给侍从换装，估算旋风击与风雷钟的单体伤害。 |

### 旧流派的奖励如何保留

0.26.0 将奖励存在配置组里，部分默认值不会写进存档。载入可识别的旧档时，1.8.0 将 16 种有对应关系的奖励映射到天赋树，保留明确关闭的项目。切换配置或重新打开存档不会再加一遍。已有新版奖励节点时优先沿用树上的分配。无可识别的旧字段时请手动核对，旧七柱任务也没有可直接换算的对应项。

重新导入同一角色时，勾选 **保留当前任务奖励**，当前树的分配和奖励选择只会带到导入后的活动天赋树。对比流派使用自身的奖励。勾选 **仅更新角色** 时会自动保留当前奖励。

## 以后如何独立更新引擎

**更新管理 → 检查原版** 会刷新安装源 Core 的版本信息，并查询原版 GitHub 的正式版。实际运算使用「正在运行的原版」所示的独立副本。即使手动把 Core 更新到 0.27.0，运行版也可能仍显示 0.26.0。检查版本不会下载或切换引擎。旁边的 **?** 在离线时也能打开说明。

**Ctrl+U → 原版引擎更新 → 检查适配包** 用于升级。上游有新版时，中文适配仍需要独立测试和签名。安装 1.8.0 后若提示「尚无适用于此版本的更新」，可继续使用 0.28.0。

1. 保存流派，完成或撤销待应用的插件包。点 **检查适配包**，核对起始版本与目标版本。只要没有匹配当前版本和平台的签名包，就继续使用当前引擎。
2. 点 **下载并准备更新**。启动器会复用校验通过的本机文件，缺少原版文件时下载，服务器支持时可断点续传。中途可点 **取消任务**。准备完成后、重启前仍可点 **撤销待切换的引擎**。
3. 显示已备份后，保存最后的修改，完全退出再打开。启动器用独立目录和新档案试运行，通过启动检查后才记为可用版本。试运行失败时会尝试返回已有的可用版本。
4. 重启后再次核对运行版。需要回到上一版本及其档案时，使用 **回退整版**。仅需找回最近一次手动备份中的流派时，使用 **恢复快照**。确认后重启，快照之后的编辑需另行保留。

### 存档和备份在哪里

手动快照和首次复制包含默认 `Builds/` 中已保存的 XML 与语言偏好。旧账户、共享物品、其他设置、自定义路径和未保存的编辑不在范围内。引擎更新前的自动备份不会替代最近一次手动备份。

| 平台 | 正式版数据目录 |
| --- | --- |
| Windows | `%LOCALAPPDATA%\PoB2-ZH\Isolated\` |
| Mac | `~/Library/Application Support/PoB2-ZH/Isolated/` |

数据目录中的 `Profiles/<档案>/Builds/` 存放流派，`Backups/` 存放快照。恢复会创建新档案，保留原档。此前使用 Mac 本地预览版的玩家可从 `~/Library/Application Support/PoB2-ZH/Engine028Preview/Profiles/<档案>/Builds/` 导入已修改的 XML 副本。正式版不自动合并预览档案。

**没有适配包或更新失败时**，保留旧客户端和档案。已覆盖 Core 的用户可将同版完整客户端重装到新目录，请勿修改 Runtime。想先体验上游功能，可在单独目录安装 [Mac 移植版](https://github.com/stevschmid/PathOfBuilding-Mac/releases)或 [Windows 原版便携包](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases)，在原版中自行更新并使用流派副本。

## 离线准备与维护

引擎适配包、功能插件、词库使用独立通道。引擎适配包绑定起始引擎、目标版本、平台、兼容接口、原版 ZIP 摘要和目标文件清单，附带匹配的中文适配代码。引擎包复用并核验本机词典和中文字形图集。Mac 沿用本机应用的原生运行库、字体和启动器。这些组件或兼容接口需要升级时，仍须使用完整客户端。

- 启动器先检查上述数据目录中的 `EngineUpdates/Inbox/`，再查询 GitHub 和 Gitee 的 `engine-updates` 分支。文件名使用**正在运行的起始版本**和平台。以 0.28.0 为例，Windows 会查找 `0.28.0-windows-amd64.json`，Mac 会查找 `0.28.0-darwin-arm64.json`。
- 离线测试需事先取得匹配的签名 JSON 和原版 `PathOfBuildingCommunity-PoE2-Portable.zip`，放入上述 `Inbox/`，保留文件名，再从界面检查适配包。无效的本地 JSON 会阻止本次检查。仅有 ZIP 或修改版本号无法启用新引擎。
- 启动器先复用已校验的运行目录或本机 Core，再检查离线 ZIP 与 `EngineUpdates/Cache/`。缺少原件时从原版 GitHub 发行页或 SourceForge 镜像下载。完整 ZIP 校验大小和 SHA-256，组装后再次核对目标文件。使用原件时请遵守[第三方许可](../NOTICE.txt)，不要公开分发完整安装目录或玩家存档。

维护者先核对[兼容清单](../compatibility.json)，用目标版本完成计算、导入、物品和启动回退测试。以下命令供签名维护者在仓库根目录使用，演示从 0.28.0 升级到未来已适配的更高版本。目标版本由新版程序及其兼容清单决定，原版 ZIP 必须匹配该版本。两个平台的适配包需要分别生成和验证。

```sh
go run ./cmd/pluginpack engine -from 0.28.0 -platform darwin-arm64 \
  -source '新.app/Contents/Resources' -archive '原版.zip' -out '输出目录'

go run ./cmd/pluginpack engine -from 0.28.0 -platform windows-amd64 \
  -source '新版/PoB2-ZH' -archive '原版.zip' -out '输出目录'
```

生成适配包与发布分开进行。使用支持此机制的启动器和隔离档案做离线升级测试，核对迁移、取消、回退和插件兼容性。通过后才可将签名 JSON 放到对应分支。镜像任务在 GitHub 存在该分支后才会将其同步至 Gitee。1.8.0 安装器已提供当前引擎，旧启动器无法使用这个更新通道。
