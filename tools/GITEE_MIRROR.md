# GitHub 自动同步到 Gitee

日常发布只操作 GitHub。[同步记录](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/actions/workflows/gitee-mirror.yml) · [国内发行页](https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH/releases)

| GitHub 上的操作 | Gitee 自动跟进的内容 |
| --- | --- |
| 合入主分支 | main 分支、插件和词库分支、已发布的引擎适配包分支、正式版本标签 |
| 正常发布双平台正式版 | 同名发行页、说明、两份安装器和 SHA256SUMS.txt |
| 用 publish_plugins.py 发布插件 | 插件通过签名校验、推送并读回成功后通知镜像任务 |
| 使用中文词库发布工作流 | 词库发布任务成功后通知镜像任务 |

引擎更新使用可选的 `engine-updates` 分支。该分支在首次发布适配包后自动加入同步，未发布时不影响安装器或其他更新。插件和引擎适配包仍在本机签名。工作流不会读取签名私钥，也不会上传本地完整程序、外部原件、缓存或存档。只在 GitHub 维护项目，避免在镜像仓库独立提交。

## 正式版

请先创建形如 `v1.8.0` 的稳定标签，将两个安装器 `PoB2-ZH-Windows-x64.zip`、`PoB2-ZH-macOS-arm64.zip` 和 `SHA256SUMS.txt` 一起发布到 GitHub Release。可先在草稿中备齐附件，再发布。镜像只处理 v1.7.1 及之后的稳定版，跳过草稿、预发布和其他附件。请保留发布过的文件和标签，替换安装器时使用新版本号。

镜像根据 GitHub 附件 SHA-256 和发布清单核验原件。创建国内发行页时，将当前版本的安装器和文件链接换成 Gitee 地址。上传完成后从公开地址重新下载比对。重复运行会检查并补齐缺失的附件，不强推、不删标签、不覆盖同名附件或手动修改过的发行说明。

## 重试与检查

每次运行都会读取最新的正式分支和版本列表。发布中断、手工直接推送更新分支或遗漏通知时，每六小时的计划任务会补查一次。GitHub 排队、网络或服务端限流可能造成延迟。需要立即补查时，在 [Actions](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/actions/workflows/gitee-mirror.yml) 选择 Run workflow 和 main。手工运行还会重新下载最新正式版的全部附件，并在独立任务中用客户端的匿名下载逻辑对照 Gitee 和 GitHub 插件包的签名、版本与字节。若仓库同步成功但公开接口限流，可稍后再次核验。正常同步会检查已完成发行版的附件列表及公开校验清单。

- 若 GitHub 上已有插件但通知失败，可重新运行同步工作流，不用增加插件修订号。
- 出现分支分歧或同名标签冲突时，先核对两端历史。同步不会自动覆盖 Gitee 上的额外提交。
- 如遇网络错误，检查运行日志后重试。匿名访问 Gitee API 可能限流，工作流对 Gitee API 使用独立授权。
- 本机执行 `python3 -B tools/gitee_mirror.py --refs-only` 可匿名核对分支和标签，不会写入。发布用户无需在本机保存 Gitee 令牌。

## 管理授权

[环境 gitee-mirror](https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH/settings/environments) 只允许 main 分支部署。密钥 `GITEE_TOKEN` 存放在此环境。发行标签只发送固定通知，实际同步在 main 上执行。工作流不在拉取请求中使用密钥，GitHub 仓库令牌在同步任务中只有内容读取权限。

请使用专用 Gitee 令牌并尽量缩小权限。projects 权限可能涵盖该账户能管理的其他仓库。请妥善控制主分支与工作流的写入权限，主分支上的代码可在同步任务中使用该令牌。令牌失效或撤销时，在环境设置中替换同名密钥，再手工运行一次。请勿把令牌放入仓库、命令行参数、公开日志或聊天。

要暂停自动同步，将仓库 Actions 变量 `GITEE_MIRROR_ENABLED` 设为 `false`。要彻底停用，再删除环境密钥并在 Gitee 撤销专用令牌。恢复时将变量设为 `true` 并手工运行一次。
