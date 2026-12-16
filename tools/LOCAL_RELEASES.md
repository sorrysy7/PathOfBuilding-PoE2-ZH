# 本地版本保留

每次完成双端打包，并用校验文件验证新包后，运行以下命令。把路径替换为实际的发布目录，目录名应为 `releases`。

```sh
python3 -B tools/prune_local_releases.py /path/to/releases
python3 -B tools/prune_local_releases.py /path/to/releases --apply
```

第一条列出将保留和清理的版本。第二条重新验证并清理。保留最近三个通过校验的完整版本，按数字版本号排序。请把录屏、个人构筑和其他资料保存在发布目录之外。

脚本只处理目录名符合 `PoB2-ZH-主版本.次版本.修订号` 的本地双端发行包。遇到未知文件、符号链接、应用改动或校验不符，会保留该目录并返回非零状态。Git 历史、GitHub Releases 和应用的存档、备份与运行时槽位均独立管理。
