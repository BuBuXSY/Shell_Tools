# ♻️ 统一回滚中心 / Rollback center

在受支持的 POSIX 环境里，用一个入口盘点明确指定的本地备份根目录，比较受支持的变更记录并预览恢复。**不会运行恢复命令、提权、解包、删除或覆盖文件。** 真正恢复仍由原工具的单独维护流程处理。

Use one read-only entry point on a supported POSIX system. It inventories explicitly selected local backup roots and previews supported changes. It does not execute restores, elevate privileges, extract archives, delete, or overwrite files. Live restoration remains a separate step in the original tool.

```bash
./shell_tools.sh --rollback-center --help
./shell_tools.sh --rollback-center --root "$HOME/.shellbento-optimize" list
./shell_tools.sh --rollback-center --root "$HOME/.shellbento-optimize" diff BACKUP_ID
./shell_tools.sh --rollback-center --root "$HOME/.shellbento-optimize" preview BACKUP_ID
```

请用自己的实际备份根目录替换示例路径，并使用 `list` 返回的 ID。选择能在当前权限下读取的窄范围目录，不要为了盘点整个系统而提权。可以对每个授权目录重复 `--root`。不要把备份清单或输出公开；即使不含原始配置，它仍可能包含敏感的环境信息。

Substitute your actual backup directories and use the ID returned by `list`. Pass narrowly scoped roots readable under your current account. Repeat `--root` when needed. Keep backup inventories private even when they do not contain raw settings.

- **结构化差异与恢复预览 / Structured previews**: Linux TuneD、自愈的 TuneD 记录、macOS Finder、OpenWrt SQM（不显示配置原文）。Windows 电源计划备份 JSON 可复制到受支持的 POSIX 环境离线查看；回滚中心本身不在原生 Windows 上运行。
- **只盘点 / Inventory only**: 现有 Nginx、内核调优和常规系统配置归档。不会解包，也不读取其中的原始配置。
- **备份年龄 / Backup age**: 可加 `--older-than-days 30` 标出文件修改时间达到阈值的记录。该标记不是保留策略，也不会清理任何东西。
- **本地路径 / Local paths**: 只访问指定根目录中的第一层，拒绝符号链接。macOS 常见的 `/tmp` 和 `/var` 可能是别名；确认实际目录在授权范围内后，可进入目录用 `pwd -P` 取得物理路径。切勿把谨慎选择的目录换成根目录。
- **差异口径 / What differs**: `diff` 比较备份记录里的变更前后，不比较当前机器的实时配置。 `preview` 只说明会尝试恢复哪个设置，不能证明当前系统仍适合回滚。查看后如需实际恢复，应在原环境核对配置状态并遵守原工具的确认流程。
