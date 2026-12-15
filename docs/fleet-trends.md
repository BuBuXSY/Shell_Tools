# 📈 多主机历史趋势 / Fleet trends

用已保存的 v1 多主机巡检报告进行离线对比，不连接远程主机、不采集新数据，也不依赖外部服务。跨日期保留相同的主机 ID 和采集范围；主机重装、更换或 ID 被复用时应从新的基线开始。

Compare saved v1 fleet collection reports offline. Keep host IDs and scope consistent. Start a new baseline if an ID starts referring to a different machine. No remote connections are made.

```bash
./shell_tools.sh --fleet-trends --help
./shell_tools.sh --fleet-trends --group lab health-before.json health-after.json
./shell_tools.sh --fleet-trends --format json health-before.json health-after.json
./shell_tools.sh --fleet-trends --format csv health-before.json health-after.json
```

在 Windows 的原生终端可直接调用 Python / On native Windows, call Python directly:

```powershell
python .\lib\fleet_trends.py --format json health-before.json health-after.json
```

完整报告可由 `remote_inspection.sh --inventory hosts.json --collect --group lab --format json` 生成。仅在你有授权时运行该采集命令；它和趋势分析不同，会建立 SSH 连接。报告即使包含故障或超时，对应行仍有用。不要把失败采集当作 CPU、内存或磁盘读数为零。

Save complete reports from the authorized collection command above. A report containing failed or timed-out checks can still be useful. A missing metric is not zero. The scheduler's event log contains transitions, not full snapshots; use the original full reports for trends. Keep the input and exported data private when host IDs or health details are sensitive.

格式说明 / Output details:

- 默认终端输出显示每台主机的最新读数和相对首个有效样本的变化；最新报告未包含该主机会单独标出。百分比的差值用百分点。 / Text shows the latest value and difference from the first valid sample; hosts absent from the latest input are identified.
- JSON 含样本数、最小/最大值、最新值及时间序列；CSV 每台主机每个采集时点一行，缺失指标留空。 / JSON includes summary statistics and each time series. CSV has one row per host and capture time, with blanks for unavailable metrics.
- 2–128 份报告按 UTC 排序，至少两个不同的采集时点。同一主机同一时点的冲突读数会被拒绝。每次采集保留自己的告警阈值；阈值变化前后的状态不要直接当成改善或恶化。 / Reports are sorted in UTC and require at least two distinct capture times. Conflicting observations are rejected. Statuses from different thresholds are not directly comparable.
