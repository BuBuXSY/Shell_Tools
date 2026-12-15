# 📊 Prometheus textfile export / 指标导出

ShellBento converts an existing v1 health snapshot or a collected fleet report to Prometheus text. No exporter service, port, network connection, Python package, or schedule is created. Use Python 3.8+ and an existing [node_exporter textfile collector](https://github.com/prometheus/node_exporter#textfile-collector), or inspect the text on stdout first.

ShellBento 可以把已有的 v1 健康快照或多主机巡检报告转换成 Prometheus 文本。它不会启动服务、开放端口、联网、安装 Python 包或创建定时任务。需要 Python 3.8+；可先用标准输出预览，再接已有的 node_exporter textfile collector。

```bash
# Local snapshot: choose a stable, non-sensitive ID / 单机快照，选一个固定且不敏感的 ID
./system_health_snapshot.sh --format json > health.json
python3 lib/prometheus_export.py health.json --host-id lab-a

# Fleet report from an earlier collection / 转换已采集的多主机 JSON
python3 lib/prometheus_export.py fleet.json

# Write to a directory already configured in your collector / 写入已有采集目录
python3 lib/prometheus_export.py fleet.json --output /path/to/textfile_collector/shellbento-fleet.prom
```

Windows: `optimize_windows.ps1 -Snapshot` also produces supported JSON. Save it as UTF-8 (with or without BOM), then use `python lib/prometheus_export.py health.json --host-id desk`. A fleet run may exit 1 and still produce a valid report; convert it when that is the expected health status, but not after a usage or collection setup error. Offline plans are rejected.

Windows 的 `optimize_windows.ps1 -Snapshot` 也可用；请用 UTF-8 保存。多主机巡检退出码 1 表示有异常或数据不足，仍可导出有效报告；参数或采集配置出错时不应更新指标文件。离线预览不能导出。

| Gauge | Meaning / 含义 |
| --- | --- |
| `shellbento_snapshot_timestamp_seconds`, `shellbento_fleet_report_timestamp_seconds` | Report capture time, as a metric value / 报告采集时间，作为指标值 |
| `shellbento_fleet_host_status{host_id,status}` | Four 0/1 states per host: ok, warning, unavailable, failed / 每台主机的四种状态 |
| `shellbento_memory_used_ratio`, `shellbento_system_disk_used_ratio` | Reported percent divided by 100; disk can exceed 1 / 百分数除以 100，磁盘可能超过 1 |
| `shellbento_load_1m`, `shellbento_uptime_seconds`, `shellbento_collection_warnings` | Only emitted when present / 仅有数据时输出；warnings 仅导出数量 |

- Missing numbers are omitted, not exported as zero. Failed fleet hosts get status only. Labels include only operator-chosen IDs and fixed status values, not addresses, aliases, groups or diagnostic text.
- Use a collector directory writable only by trusted publishers and readable by the collector. The output is replaced atomically with a new 0644 file. Use separate files for disjoint host sets; do not publish two sets with the same host ID into the same collector.
- Invalid input leaves the previous file intact. A green scrape does not prove a fresh report: for a five-minute collection cadence, an example age check is `time() - shellbento_fleet_report_timestamp_seconds > 900`. Use a separate absent-series check if the file may never have been created.
- 缺失数值不会用 0 补齐。失败主机仅输出状态。指标不包含地址、SSH 别名、分组或诊断文本。
- 只向可信且已配置的目录写入；指标文件权限为 0644，更新是原子替换。同一个采集器内不要重复发布相同主机 ID。
- 输入无效时保留上一份有效文件。采集成功不代表数据还新鲜，建议按巡检周期对报告时间和指标缺失单独做告警。

Format reference: [Prometheus text exposition](https://prometheus.io/docs/instrumenting/exposition_formats/).
