# PoB2 简体中文社区版

为 [Path of Building Community · PoE2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) 添加简体中文界面、中文搜索和中英文切换。计算引擎沿用上游 **v0.26.0**。独立的计算修复插件默认启用，可在 F8 中关闭以对照原版结果。

**非官方独立项目** · [下载与更新](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases) · [原版发布页](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/tag/v0.26.0) · [反馈问题](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/issues)

> This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
>
> 本项目与 Grinding Gear Games、原版社区、PoeCharm 均无隶属关系，未获官方背书。

## 从旧版升级

**请先保存构筑，完全退出旧版，再打开新目录中的程序。** 在左下角确认 **ZH 1.4.0**。若启动时提示旧版仍在运行，保存并退出后点「重试」。更新词库只会替换翻译，装备顾问随安装器升级。

## 计算修复与天赋搜索

- **F8 → 计算修复 → 打开** 可查看当前主技能的判定和受影响的技能段。停用后下一个画面会使用原版结果，重新启用后会重算。F7 只负责切换语言。
- 1.4.0 为剔骨、染血之刃、充能斩、旋风斩等 24 个技能条目的 28 个近战段补齐判定。实际增幅来自当前天赋、装备与配置。充能斩的投射物、染血之刃的爆炸等段保留原版逻辑。完整范围见 [规则表](plugins/CalcFixes/Rules.lua)。
- 每次启动或启用都核对引擎版本、计算模块摘要、技能段与原生判定。已修复的技能段自动跳过。未经验证的引擎不会使用旧规则。插件只影响本次运行的试算，不改写技能文件和构筑。
- 之前使用过剔骨 38% 或 18% 临时补偿的玩家，请先在「配置 → 自定义词缀」停用该组。检测到之前提供的英文补偿行时，插件会跳过该构筑的剔骨修复。自行改写的补偿请手动核对。
- **天赋搜索** 可直接输入「砸碎」「近战 伤害 20%」或「Smash 近战」。若输入环境无法传递中文，可使用 Ctrl+V 或右键粘贴。搜索不改变天赋点或构筑内容。

## 插件与装备升级顾问

**F8 打开插件管理，F9 打开装备升级顾问。** 也可以点击左下角的“插件”，打开构筑后点击“装备顾问”。在 Mac 上可能需要配合 Fn 键。开关保存在当前档案。功能插件由安装包提供，未适配当前引擎的插件不能启用。插件发生加载、界面或计算回调错误时可以单独重试或停用。F7 和中文词库仍由基础界面提供。

**查看装备详情**。将鼠标悬停在现装、传奇榜里的装备、六词缀页的稀有目标或手动试穿候选上，顾问会显示与原版装备页相同的装备提示。稀有度颜色、底材、品质、穿戴需求和词缀沿用原版样式。点击可固定查看详情，移开鼠标后仍可阅读。

1. 在“配置”中核对已完成的任务奖励，选好主技能、武器组和敌人设置。首页显示已计入的剧情精魂，点击可进入配置。顾问不代勾剧情奖励，调整后重新打开会重算。
2. **先换哪件**。首页按当前装备的分数从低到高排列。点现装看伤害分、生存分、参照装备和取下时的变化。伤害分等于当前主技能 CombinedDPS 除以同槽最高 DPS 再乘 100，生存分按 TotalEHP 同法计算，总分取可计算项的平均值。两个最高值可以来自不同装备。分数衡量同一构筑的提升空间，不能当作成交价或预期提升百分比。
3. 参照包括现装、原版可获取的传奇及稀有模板。若没有有效参照，会尝试同底材均衡六词缀。等级或职业冲突、主技能失效等方案不参与评分。需要补属性、抗性或精魂的方案可反映潜力，顾问会标明条件。右侧建议优先显示未发现冲突且两项平均收益为正的方案。当前武器组的主副手、护甲和首饰分别评估，药剂、护符和珠宝不在范围内。
4. **传奇榜**。切换伤害榜和生存榜，或勾选“只看可直接换”。点名称查看词缀、物理最大承伤、格挡率与换装限制。默认使用原版资料库中选定的版本和数值，特殊机制、触发条件与手感仍需核对。格挡带来的有效生命提升未必能提高单次承伤。
5. **六词缀**。选择均衡、伤害优先或生存优先，按现装底材和物等试算，物等缺失时按 82 估算，也可主动切换到 82。优先填补需求和抗性缺口，每步重算允许共存的下一条词缀，最多三前缀、三后缀。采用可用最高档的中间值，不带符文。单条增幅相对无显性词缀的同底材，不能相加。整件收益与现装对比。这是逐步筛选的目标清单，不保证全局最优、能买到或能以指定成本打造。
6. **手动试穿与预算**。可从详情加入方案，或粘贴完整英文装备文本。按神圣石填价后可设预算，性价比按两项增幅的均值除以正价格计算。每次试穿后按新构筑重算，支持撤销和重置。试穿与排序只在本地运行，不改现装，不查询市场。
7. **复制到物品列表**。在传奇榜点行末“复制”，或者在六词缀页、候选装备详情中点“复制到物品列表”。顾问会打开原版“物品”页并选中一件独立副本。新物品默认未穿戴，拖到目标栏位或在对应栏位的下拉列表中选择即可。若当前筛选会隐藏新物品，将自动切到全部套装。左下角会提示新增的物品名称和目标栏位。使用武器时，请先核对物品页的武器组 I、II 或 III 与提示一致。复制保留原有装备和正在编辑的物品，不占用剪贴板。在物品页按 Ctrl+Z 可撤销，保存构筑后才能保留这次添加。

**主手限制**。顾问显示当前主技能与辅助宝石的武器类型要求，按原版计算结果检查技能能否使用候选武器。改变主技能、切换武器组或令原本参与攻击的主手失效的候选不进入推荐。副手会独立检查，只有技能允许时才可以使用盾牌。没有适配传奇时，仍可试算同底材稀有装备。切换技能或武器组后重新打开顾问会重算。

**物品页的传奇武器**。按伤害、有效生命等数值排序，或筛选“当前可用”时，物品库按当前主技能和武器组试算。指定主手时只参考主手结果。指定副手时也可看到能在副手使用的武器。列表会标出武器种类，仅单侧可用时会标出主手或副手。需要查阅其他流派的装备时，切回按名称排序并选择“不限需求”。

## 独立版 1.4.0

本版包含中文插件 1.4.0、计算修复 1.0.0 和装备升级顾问 2.2.2，沿用原版引擎 0.26.0 和 zh.3 词库通道。旧版客户端继续可用。首次安装请用对应版本的安装包，发布页以实际已发布版本为准。

- 左下角“更新管理”或 **Ctrl+U** 可检查上游版本、更新词库、备份存档、恢复快照或回退。检查原版只读取公开版本号，新版须通过适配和测试后单独发布。
- 默认手动检查词库。开启自动更新后，启动及每隔 12 小时检查一次。可用“试用示例”离线预览词条变化。检查失败时保留可用词库。按 F7 核对英文。
- 升级时将新安装器解压到独立目录。原版及运行库相同且通过校验时，自动复用已安装组件。首次运行会创建独立档案，完成主界面初始化后记录可用版本。回退适用于已成功运行过的独立版，在下次启动时生效。
- [兼容清单](compatibility.json) · [词库发布](hotfix/README.md) · [构建与回归测试](BUILDING.md)

## 下载与安装

| 平台 | 下载 ZIP | 解压后双击 | 安装完成后打开 |
| --- | --- | --- | --- |
| macOS 13 及以上，Apple Silicon | [Mac 版](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/PoB2-ZH-macOS-arm64.zip) | `Install.command` | `PoB2-ZH.app` |
| Windows 10 / 11，64 位 x86 | [Windows 版](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/PoB2-ZH-Windows-x64.zip) | `PoB2-ZH-Builder.exe` | `PoB2-ZH\PoB2-ZH.exe` |

1. 下载对应平台的 ZIP，完整解压到可写的新文件夹。Windows 建议使用简短的英文路径。请保留文件夹内的文件结构。
2. 双击表中的安装程序。它从 GitHub 下载固定版本的原包和社区翻译，校验 SHA-256，在当前文件夹生成中文版。首次安装约需下载 **Mac 713 MB、Windows 426 MB**，建议留出 3 GB 可用空间。无需输入游戏账号或密码。
3. 提示安装完成后，直接打开生成的应用。Windows 请从根目录的 PoB2-ZH.exe 进入中文版。之后本地导入、编辑和计算都能离线使用。Mac 可将生成的应用移至“应用程序”。Windows 请保留整个 `PoB2-ZH` 文件夹。

[校验和](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/SHA256SUMS.txt) · Mac 可用 `shasum -a 256 PoB2-ZH-macOS-arm64.zip`，Windows 可在 PowerShell 运行 `Get-FileHash .\PoB2-ZH-Windows-x64.zip` 比对。Mac 安装器未经 Apple 公证，生成的应用使用本机临时签名。Windows 安装器未签名。若系统提示无法验证开发者，请先确认下载来源和摘要，也可[从源码构建](BUILDING.md)。无需关闭系统安全功能。

## 导入构筑与查看结果

- 进入“导入/导出”，在构筑分享区域粘贴 PoB2 构筑码，点击导入。已有 XML 存档可放入下方的 Builds 目录，重开应用后选择。
- 在“技能”中选择主技能，在“配置”中设置敌人和增益条件，再到“计算”查看 DPS、有效生命与最大承伤。比较两个方案时保持相同条件。
- 支持天赋、宝石和物品库的中文搜索。输入法无法直接输入时可以粘贴中文。按 **F7** 或点击左下角语言按钮切换中英文，Mac 功能键可尝试 **Fn + F7**。
- 显示翻译可能有遗漏或歧义，未覆盖处显示英文。构筑、内部词缀和计算仍使用原版数据。直接解析国服中文装备文本及国服账号登录不在本版支持范围内。

## 存档与隐私

| 平台 | 默认构筑目录 |
| --- | --- |
| Mac | `~/Library/Application Support/PoB2-ZH/Isolated/Profiles/<档案>/Builds/` |
| Windows | `%LOCALAPPDATA%\PoB2-ZH\Isolated\Profiles\<档案>\Builds\` |

公开版不使用上游的 OAuth 客户端。账号直连导入、在线交易查询和实时汇率已停用，可在原版中导出构筑码后导入本版。安装器不会扫描或上传角色存档。使用应用内的在线分享功能时，完整构筑会被发送到你选择的第三方网站，分享前请检查装备、角色名和笔记。

Mac 第一次运行时从旧版默认 Builds 目录备份并复制 XML。Windows 第一次运行时可以将旧 Builds 文件夹的副本放在 PoB2-ZH.exe 旁。已使用独立版时优先沿用上一个独立档案。不会自动迁移旧账号、设置、共享物品或自定义目录。备份前请保存构筑，手动快照仅包含默认 Builds 下的 XML 及语言偏好。恢复会创建新的档案，原档案保留在本机。

若发现新版本不适配，请从更新管理回退，或直接打开原有的 zh.2 / zh.3 应用。独立版与旧版不实时同步。公开安装器不包含任何玩家数据。请勿公开分发含第三方数据和原生运行库的本地完整安装结果。

## 致谢与许可

感谢 **David Gowor（Openarl）** 创立 [Path of Building](https://github.com/Openarl/PathOfBuilding)，感谢 [Path of Building Community](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) 及全体贡献者长期维护 PoE2 构筑工具与计算引擎。本项目在其 Lua 界面上加入中文显示、字形渲染、搜索和输入支持，并提供两个平台的本地安装器。

- 感谢 **Steven Schmid** 的 [PathOfBuilding-Mac](https://github.com/stevschmid/PathOfBuilding-Mac) 和 [SimpleGraphic 移植](https://github.com/stevschmid/PathOfBuilding-SimpleGraphic)，让 Apple Silicon 能运行此工具。
- 感谢 **woolkingx** 及 [PathOfBuilding-PoE2-i18n](https://github.com/woolkingx/PathOfBuilding-PoE2-i18n) 的翻译贡献者。安装时在本地读取繁体中文词库，转换为简体并应用术语修订。感谢 [OpenCC](https://github.com/BYVoid/OpenCC)、[opencc-python](https://github.com/yichen0831/opencc-python) 和 [Noto Sans SC](https://github.com/google/fonts/tree/main/ofl/notosanssc)。
- 感谢 **ZdDroid、Chuanhsing、PoeCharm 与流亡编年史团队** 对中文玩家社区的贡献。[PoeCharm](https://poe2db.tw/cn/PoeCharm) 是独立项目，本仓库没有打包其程序或简中词库。

新增代码采用 [MIT 许可](LICENSE)。第三方组件及字体各自保留原许可，详见 [NOTICE](NOTICE.txt)、[上游许可原文](licenses/PathOfBuilding-PoE2.md)、[第三方声明](licenses/THIRD-PARTY.txt) 和 [字体许可](overlay/ZhCN/OFL.txt)。游戏素材、名称和商标归 Grinding Gear Games 或相应权利人所有。公开安装包不附带原版游戏图片、数据集、微软运行库或玩家存档。请遵守 [GGG 使用条款](https://www.pathofexile.com/legal/terms-of-use-and-privacy-policy) 和 [开发者规范](https://www.pathofexile.com/developer/docs)。

报告问题时请附系统版本、构建号、复现步骤及脱敏截图，避免提交账号、令牌、完整配置或私人构筑。
