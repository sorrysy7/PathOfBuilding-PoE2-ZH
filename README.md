# PoB2 简体中文社区版

为 [Path of Building Community · PoE2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) 添加简体中文界面、中文搜索和中英文切换。用同一份构筑查看天赋、技能、装备、伤害和防御，计算逻辑沿用上游 **v0.26.0**。

**非官方独立项目** · [下载与更新](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases) · [原版发布页](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/tag/v0.26.0) · [反馈问题](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/issues)

> This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
>
> 本项目与 Grinding Gear Games、原版社区、PoeCharm 均无隶属关系，未获官方背书。

## 下载与安装

| 平台 | 下载 ZIP | 解压后双击 | 安装完成后打开 |
| --- | --- | --- | --- |
| macOS 13 及以上，Apple Silicon | [Mac 版](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/PoB2-ZH-macOS-arm64.zip) | `Install.command` | `PoB2-ZH.app` |
| Windows 10 / 11，64 位 x86 | [Windows 版](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/PoB2-ZH-Windows-x64.zip) | `PoB2-ZH-Builder.exe` | `PoB2-ZH\Path of Building-PoE2.exe` |

1. 下载对应平台的 ZIP，完整解压到可写的新文件夹。Windows 建议使用简短的英文路径。请保留文件夹内的文件结构。
2. 双击表中的安装程序。它从 GitHub 下载固定版本的原包和社区翻译，校验 SHA-256，在当前文件夹生成中文版。首次安装约需下载 **Mac 713 MB、Windows 426 MB**，建议留出 3 GB 可用空间。无需输入游戏账号或密码。
3. 提示安装完成后，直接打开生成的应用。之后本地导入、编辑和计算都能离线使用。Mac 可将生成的应用移至“应用程序”。Windows 请保留整个 `PoB2-ZH` 文件夹。

[校验和](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/releases/latest/download/SHA256SUMS.txt) · Mac 可用 `shasum -a 256 PoB2-ZH-macOS-arm64.zip`，Windows 可在 PowerShell 运行 `Get-FileHash .\PoB2-ZH-Windows-x64.zip` 比对。Mac 安装器未经 Apple 公证，生成的应用使用本机临时签名。Windows 安装器未签名。若系统提示无法验证开发者，请先确认下载来源和摘要，也可[从源码构建](BUILDING.md)。无需关闭系统安全功能。

## 导入构筑与查看结果

- 进入“导入/导出”，在构筑分享区域粘贴 PoB2 构筑码，点击导入。已有 XML 存档可放入下方的 Builds 目录，重开应用后选择。
- 在“技能”中选择主技能，在“配置”中设置敌人和增益条件，再到“计算”查看 DPS、有效生命与最大承伤。比较两个方案时保持相同条件。
- 支持天赋、宝石和物品库的中文搜索。输入法无法直接输入时可以粘贴中文。按 **F7** 或点击左下角语言按钮切换中英文，Mac 功能键可尝试 **Fn + F7**。
- 显示翻译可能有遗漏或歧义，未覆盖处显示英文。构筑、内部词缀和计算仍使用原版数据。直接解析国服中文装备文本及国服账号登录不在本版支持范围内。

## 存档与隐私

| 平台 | 默认构筑目录 |
| --- | --- |
| Mac | `~/Library/Application Support/PoB2-ZH/Path of Building (PoE2)/Builds/` |
| Windows 便携模式 | `PoB2-ZH\Builds\` |

公开版不使用上游的 OAuth 客户端。账号直连导入、在线交易查询和实时汇率已停用，可在原版中导出构筑码后导入本版。安装器不会扫描或上传角色存档。使用应用内的在线分享功能时，完整构筑会被发送到你选择的第三方网站，分享前请检查装备、角色名和笔记。

本版固定上游版本，已关闭自动更新。升级时解压到新目录，先备份 Builds，再迁移需要的 XML。Windows 便携版删除文件夹也会删除其中的存档。若出现校验错误，安装器会停止，请检查网络或使用[本地原包安装](BUILDING.md#本地原包安装)。

## 致谢与许可

感谢 **David Gowor（Openarl）** 创立 [Path of Building](https://github.com/Openarl/PathOfBuilding)，感谢 [Path of Building Community](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) 及全体贡献者长期维护 PoE2 构筑工具与计算引擎。本项目在其 Lua 界面上加入中文显示、字形渲染、搜索和输入支持，并提供两个平台的本地安装器。

- 感谢 **Steven Schmid** 的 [PathOfBuilding-Mac](https://github.com/stevschmid/PathOfBuilding-Mac) 和 [SimpleGraphic 移植](https://github.com/stevschmid/PathOfBuilding-SimpleGraphic)，让 Apple Silicon 能运行此工具。
- 感谢 **woolkingx** 及 [PathOfBuilding-PoE2-i18n](https://github.com/woolkingx/PathOfBuilding-PoE2-i18n) 的翻译贡献者。安装时在本地读取繁体中文词库，转换为简体并应用术语修订。感谢 [OpenCC](https://github.com/BYVoid/OpenCC)、[opencc-python](https://github.com/yichen0831/opencc-python) 和 [Noto Sans SC](https://github.com/google/fonts/tree/main/ofl/notosanssc)。
- 感谢 **ZdDroid、Chuanhsing、PoeCharm 与流亡编年史团队** 对中文玩家社区的贡献。[PoeCharm](https://poe2db.tw/cn/PoeCharm) 是独立项目，本仓库没有打包其程序或简中词库。

新增代码采用 [MIT 许可](LICENSE)。第三方组件及字体各自保留原许可，详见 [NOTICE](NOTICE.txt)、[上游许可原文](licenses/PathOfBuilding-PoE2.md)、[第三方声明](licenses/THIRD-PARTY.txt) 和 [字体许可](overlay/ZhCN/OFL.txt)。游戏素材、名称和商标归 Grinding Gear Games 或相应权利人所有。公开安装包不附带原版游戏图片、数据集、微软运行库或玩家存档。请遵守 [GGG 使用条款](https://www.pathofexile.com/legal/terms-of-use-and-privacy-policy) 和 [开发者规范](https://www.pathofexile.com/developer/docs)。

报告问题时请附系统版本、构建号、复现步骤及脱敏截图，避免提交账号、令牌、完整配置或私人构筑。
