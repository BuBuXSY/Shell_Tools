# 🍱 ShellBento · 终端运维工具箱

**一箱工具，按系统上桌。** 🩺 先体检，👀 再预览，🛡️ 可回滚的操作留好退路。

> **一句话定位**：ShellBento 把系统巡检、Nginx、证书、FRP、DNS 与日志分析放进同一个工具台。Linux、macOS、OpenWrt 和 WSL 按平台启用；涉及系统改动，请先看工具的预览与备份说明。

[![ShellBento CI](https://github.com/BuBuXSY/ShellBento/actions/workflows/shell-tools-lint.yml/badge.svg)](https://github.com/BuBuXSY/ShellBento/actions/workflows/shell-tools-lint.yml)
[![Tools](https://img.shields.io/badge/工具数量-25-blue.svg)](README.md)
[![Platform](https://img.shields.io/badge/平台-Linux%20%7C%20macOS%20%7C%20OpenWrt-green.svg)](README.md)
[![License](https://img.shields.io/badge/许可证-MIT-orange.svg)](LICENSE)
[![Security Policy](https://img.shields.io/badge/security-policy-brightgreen.svg)](SECURITY.md)

🌐 [English README](README.en.md) · 🖼️ 社交预览图见 `assets/social-preview.svg`（仓库 Settings → Social preview 上传同名 PNG 即可）

<p align="center">
  <img src="assets/demo-terminal.svg" alt="ShellBento 终端演示：工具台仪表盘与 --plan 预览" width="100%" />
</p>

[🖥️ 终端美化与插件](#terminal-setup)

## 🚀 快速开始

**🐧 Linux / macOS / WSL / OpenWrt**：从 `main` 下载入口、检出工具箱并打开菜单。菜单里按 `o` 做只读体检。

```sh
u=https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/install.sh; f=$(mktemp) && { curl -fsSL "$u" -o "$f" || wget -qO "$f" "$u"; } && sh "$f" --apply --open
```

想先审阅脚本，可分开执行下载步骤，再用 `less "$f"` 查看并执行 `sh "$f"`（只看计划）。默认目录为 `~/.local/share/ShellBento`，不会覆盖已有目录。缺 Git 或 Bash 时，可显式加 `--install-deps` 用本机包管理器安装；不会加源。OpenWrt 只有 root 时，确认后给最后的 `sh` 命令加 `--allow-openwrt-root`。非交互终端去掉 `--open`。

**🪟 Windows 原生 PowerShell**（需已装 Git）：检出后先做只读体检，不更改设置。

```powershell
git clone https://github.com/BuBuXSY/ShellBento.git; if ($LASTEXITCODE -eq 0) { & .\ShellBento\optimize_windows.ps1 }
```

需要终端美化时，再进入仓库运行 `.\setup_terminal.ps1`，独立选择 Fastfetch / Oh My Posh。

## ⚡ 单个脚本试用（先看后跑）

多数运维脚本能独立下载运行；工具台与新机向导建议检出完整仓库。本项目**不推荐 `curl | bash`**——先下载、看一遍、再执行：

```bash
# 旗舰：内核调优，先预览计划，不写系统
curl -O https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/kernel_optimization.sh
less kernel_optimization.sh
bash kernel_optimization.sh --scene vps --plan

# 只读巡检，零副作用
curl -O https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/system_health_snapshot.sh
bash system_health_snapshot.sh --format json
```

或直接检出稳定版使用交互式工具台：

```bash
git clone https://github.com/BuBuXSY/ShellBento.git
cd ShellBento
./shell_tools.sh --dashboard
```

### 🧭 按设备优化（默认只读）

在菜单按 `o` 或运行 `./shell_tools.sh --optimize`。工具以这台设备的 CPU、内存、磁盘、平台和可用组件生成建议；不联网跑测速，不把缺失指标当成 0，默认不修改任何设置。Windows 原生在 PowerShell 运行 `.\optimize_windows.ps1`，可检查电源方案、磁盘、内存和启动项数量。

| 平台 | 首批可应用的项目 | 防误改与撤销 |
|---|---|---|
| 📡 OpenWrt | 调已有且已启用的单个 SQM 队列的下载/上传速率 | 不启用新队列、不改防火墙/分流；需自测带宽后填值，运行时检查配置和队列，验证失败尝试恢复 |
| 🐧 Linux | 切换现有 TuneD 到 `balanced` 或筛选后的本机推荐配置 | 不安装/启动 TuneD、不叠加 sysctl；WSL/容器不执行主机调优；保留旧配置并验证 |
| 🍎 macOS | 开启本用户 Finder 路径栏 | 属于使用偏好，不是跑分优化；不强制重启 Finder；原值缺失时撤销会移除自加的值 |
| 🪟 Windows | 切换到本机已有的「平衡」电源方案 | 不新建电源方案、不处理 Defender、更新、启动项或卸载应用；可还原旧方案 |

```bash
./shell_tools.sh --optimize                   # 先读本机基线
./shell_tools.sh --optimize --tuned balanced  # 仅预览
./shell_tools.sh --optimize --finder-pathbar  # 仅预览
# OpenWrt 示例值，不是推荐值；替换为实测结果和本机具名队列。
./shell_tools.sh --optimize --sqm wan --download-kbps 90000 --upload-kbps 9000
```

确认单项操作后才追加 `--apply`，在终端输入 `APPLY`。OpenWrt 预览会检查未提交的 SQM 配置、流量卸载和实时队列；条件不满足会说明原因，不写入设置。调整前保留局域网或控制台访问；同一台有线设备对比满载延迟与吞吐。要撤销，先运行 `./shell_tools.sh --optimize --restore <输出的备份目录>` 预览，再追加 `--apply`。已被其他软件改过的值不会强行覆盖。

```powershell
.\optimize_windows.ps1                    # 读取基线
.\optimize_windows.ps1 -Balanced          # 仅预览
.\optimize_windows.ps1 -Balanced -Apply   # PowerShell 询问后应用
# 撤销：.\optimize_windows.ps1 -Restore <输出的备份文件> -Apply
```

<a id="terminal-setup"></a>

### 🖥️ 新机终端向导

**新机首选：先预览，再应用。** Linux / macOS / WSL 在仓库目录按下列命令运行，或在工具台按 `t` 交互勾选。

```bash
# 1. 先看将装什么，不改本机
./shell_tools.sh --setup-terminal --zsh-plugins --fzf --starship --plan
# 2. 确认后，再用普通用户应用；生效于下次打开 Zsh
./shell_tools.sh --setup-terminal --zsh-plugins --fzf --starship --apply
# 更喜欢 Powerlevel10k？先预览这个替代方案（不和 Starship 同选）
./shell_tools.sh --setup-terminal --zsh-plugins --powerlevel10k --plan
```

| 选项 | 会做什么 |
|---|---|
| `--oh-my-zsh` | 基础框架与 `git`、`extract`，默认主题 `robbyrussell` |
| `--zsh-plugins` | 含框架，另启用 `cp`、`command-not-found`、`zsh-autosuggestions`、`zsh-completions` 和 `zsh-syntax-highlighting`；先挂载补全定义，再由框架初始化，语法高亮最后加载 |
| `--fzf` | 只装模糊搜索命令，不绑键或注入补全 |
| `--starship` / `--powerlevel10k` | 任选其一；Powerlevel10k 会同时选择 Oh My Zsh |
| `--fastfetch` / `--pokemonsay` | 可独立安装，不默认加入启动动画 |

**已有配置：默认保留。** 已安装组件不拉取更新；只有能逐字识别的旧版 ShellBento 生成文件才会备份后迁移。若已有自定义提示符或独立 `compinit`，向导会停止接入，请手动合并；只想装 fzf 可单独运行 `./shell_tools.sh --setup-terminal --fzf --apply`。新下载的框架、插件和 Powerlevel10k 使用官方仓库固定提交；安装过程不加载下载的代码、不改默认 Shell。支持 Homebrew、APT、DNF/YUM、Pacman、Zypper、APK，不自动加源；OpenWrt 不提供此向导。

Windows 在 PowerShell 运行 `.\setup_terminal.ps1`，可勾选 WinGet 安装 Fastfetch / Oh My Posh（附普通字体可用的主题）。明确选项不带 `-Apply` 时同样只预览：

```powershell
.\setup_terminal.ps1 -Fastfetch -OhMyPosh
```

不会修改 PowerShell 执行策略或自动安装字体。Pokemonsay / Oh My Zsh 用 WSL 版。


## 📊 调整前后对比

在同一台设备、相近负载下各采一次。采集不需要 Python；只有对比需要 Python 3 和完整仓库，OpenWrt 可把两份 JSON 拷到电脑比较。

```bash
./system_health_snapshot.sh --format json > before.json
# 调整后，按相同条件再采一次
./system_health_snapshot.sh --format json > after.json
./system_health_snapshot.sh --compare before.json after.json
```

Windows 在仓库目录用 `.\optimize_windows.ps1 -Snapshot | Out-File -Encoding utf8 before.json`，调整后用同样的命令写到 `after.json`，再运行 `py -3 .\lib\snapshot_compare.py before.json after.json`（或 `python`）。对比显示负载、可用内存、系统盘，以及平台支持的启动项或服务数。缺失显示 `n/a`，不会算成 0。内存、盘符和进程会随负载变化；这不是跑分，SQM 仍需单独测满载延迟和吞吐。


## 🩹 本机运维闭环（首个工作流）

巡检默认只读。v1 JSON 有 `severity` 和稳定的 `issues` 代码，采集不到的服务计数是 `null`，不是零。普通巡检有告警也返回 0；`--strict` 下，告警或数据不足为 1，严重为 3。参数错误为 2，变更被阻止为 3，验证或审计失败为 4。

```bash
./shell_tools.sh --run system_self_heal.sh -- --plan --format json
./shell_tools.sh --run system_self_heal.sh -- --workflow tuned-balanced
# 在原生 Linux 维护窗口明确确认才运行：
sudo ./system_self_heal.sh --workflow tuned-balanced --apply
# 使用输出的备份 ID；先预览，追加 --apply 才确认恢复。
sudo ./system_self_heal.sh --rollback BACKUP_ID
```

只接受已运行的 TuneD、本机确实推荐 `balanced`、且原配置可验证的情况。应用与回滚都要在终端输入 `APPLY`。执行前保存配置名和意图，执行后检查生效状态，再跑一次只读巡检。验证失败时尝试恢复；有额外变更则不覆盖。最近一次事务以外的备份只供审阅，不允许直接恢复。审计在本机管理员私有目录 `/root/.shellbento-self-heal/audit.jsonl`，记录主机名、时间、版本、变更和结果，不上传。没有安装服务、扫描远端或自动清理。


## 🌐 多主机只读巡检

从 [主机清单示例](examples/hosts.example.json) 复制自己的 `hosts.json`。只登记你有权检查的主机；`ssh_alias` 使用已配置、已核对主机指纹的 OpenSSH 别名。清单只放 ID、别名和分组，不放密码、私钥或命令。

```bash
# 离线预览：验证清单与分组，不建立连接
./remote_inspection.sh --inventory hosts.json --group lab
# 显式选择一个分组后开始，只读采集到本地 JSON
./remote_inspection.sh --inventory hosts.json --collect --group lab --jobs 3 --format json > health-before.json
# 对比历史结果，区分新异常、重复异常与恢复
./remote_inspection.sh --inventory hosts.json --collect --group lab --baseline health-before.json --format csv
```

控制端需要 Python 3 和 OpenSSH（Windows 可用 WSL）；每台被查主机需要已部署默认位置的 ShellBento（`~/.local/share/ShellBento`）。新模式只调用固定的 JSON 快照，不部署文件、不提权、不接受新主机密钥、不发现或扫描其它主机。最多 64 台，默认 3 路并发、每台 12 秒。缺数据、超时和失败单列；退出码 0 为预览正常或全部健康、1 为存在异常或缺数据、2 为参数/清单错误。默认内存和系统盘阈值均为 90%；比较前后需保持同一设备 ID 和阈值。状态仅写报告，不自动推送或修复。旧 `--host` 用法不变。


## 🕒 定时只读巡检与异常去重

[配置示例](examples/scheduling/fleet-schedule.example.json) 放到 `~/.config/shellbento/fleet-schedule.json`，同目录放已经审阅过的 `hosts.json`；只选择一个授权分组。先用不带 `--run` 的命令验配置，不连接主机、不写状态：

```bash
python3 lib/fleet_schedule.py --config "$HOME/.config/shellbento/fleet-schedule.json"
```

手动试跑前，先创建配置里独立的 `state_dir`，权限设为 `0700`（如 `install -d -m 700 "$HOME/.local/state/shellbento/lab"`）。确认 SSH 别名、主机指纹和范围后，再加 `--run`。每个分组或不同告警策略用不同的状态目录；清单目标或阈值改变时不会悄悄替换原基线。

默认同一种状态连续出现 **2 次** 才确认，第一次正常保持安静。相邻采集间隔超过 90 分钟时，未确认的计数会重置；已经确认的状态仍保留。只在新增异常、已确认的异常变化或恢复时向 stdout 输出 JSONL；重复结果不输出。最近 128 条事件持久保存到私有 `fleet-state.json`，重叠的任务直接跳过。只读 SSH 不修复主机，也不向外部发送通知。

- **Linux systemd 用户定时器**：审阅 [service](examples/scheduling/shellbento-fleet.service) 和 [timer](examples/scheduling/shellbento-fleet.timer)，核对 Python、仓库与配置路径后，由操作者复制到 `~/.config/systemd/user/`，手动重载并启用。每半小时采集，事件可在用户 journal 读取。停止用 `systemctl --user disable --now shellbento-fleet.timer`。
- **cron / OpenWrt cron**：参考 [cron 示例](examples/scheduling/crontab.example) 填实际绝对路径，使用本地日志，注意定期轮换。OpenWrt 作为控制端需要 Python 3 和 OpenSSH 客户端；只作为被巡检端不需要额外安装 Python。删除对应 cron 行即可停止。

📊 将现有巡检 JSON 接入监控：[Prometheus 指标导出](docs/prometheus.md)。

## 📈 跨主机趋势与回滚中心

这两个工具只处理你指定的本地文件，不会连 SSH、安装依赖或修改设备。需要 Python 3。

- **跨主机趋势**：用同一组稳定的主机 ID 保存多次完整巡检 JSON，然后按时间比较。异常事件日志不能替代完整快照。[用法和缺失数据说明](docs/fleet-trends.md)
- **统一回滚中心**：在指定备份根目录列出备份、查看状态差异和恢复预览。不会执行、删除或覆盖文件；部分旧格式只能盘点。[支持的备份和安全边界](docs/rollback-center.md)

## 🏆 三大亮点

| 亮点 | 怎么做到的 |
| --- | --- |
| 🔐 **签名 / 哈希校验** | Nginx 源码验官方签名 + 固定指纹；acme.sh、OpenSSL、PCRE2、zlib 钉版本 + 固定 SHA-256；FRP 下载查官方 checksum 并防 tar 路径穿越。安装入口先下载查看，再显式执行 |
| ↩️ **事务回滚** | 下载进独立临时目录、暂存后原子替换；Nginx / FRP 启动失败恢复升级前二进制；内核调优生成备份与运行时恢复脚本 |
| 👀 **dry-run / `--plan` 预览** | 提供预览的写入类脚本包括：`kernel_optimization.sh --plan`、`Auto_Upgrade_Nginx.sh --plan`、`cleanup_junk.sh` 默认只预览不删文件 |

## 🎪 工具总览（25 个 Shell 脚本 + PowerShell 向导与附赠文件）

<details>
<summary>🧰 安装、工具台与自检（5）</summary>

| 文件 | 用途 | 运行特性 |
| --- | --- | --- |
| `install.sh` | 🍱 用户目录安装入口 | 默认只预览；`--apply` 才检出仓库 |
| `shell_tools.sh` | 统一交互式工具台 | 自动识别平台；最多 23 个注册工具、健康仪表盘、修改确认 |
| `shell_tools_lint.sh` | 仓库脚本自检 | ShellCheck + userscript 冒烟测试 |
| `platform_check.sh` | 平台适配检查 | 识别 Linux / macOS / OpenWrt、包管理器与服务管理器 |
| `shell_security_scan.sh` | Shell 安全扫描 | 只读；危险模式提示 |

</details>

<details>
<summary>🔧 可写入的运维操作（6）</summary>

| 文件 | 用途 | 运行特性 |
| --- | --- | --- |
| `kernel_optimization.sh` | ⭐ Linux 内核与网络参数优化 | root；多种服务器场景；`--plan` 预览、备份与恢复脚本 |
| `Auto_Upgrade_Nginx.sh` | ⭐ 源码编译安装 / 升级 Nginx | root；官方验签；失败事务回滚 |
| `install_cert.sh` | 申请、续期、部署 SSL 证书 | root；固定校验 acme.sh 来源 |
| `update_frp.sh` | 安装、更新、卸载 FRP | OpenWrt / Linux；首装不启动 |
| `update_Country.sh` | 更新 GeoIP Country.mmdb | 条件下载；原子替换 |
| `cleanup_junk.sh` | 垃圾缓存清理 | 默认预览；按天数/大小清理；交互写入或移除 cron |

</details>

<details>
<summary>🩺 只读巡检与诊断（8）</summary>

| 文件 | 用途 | 运行特性 |
| --- | --- | --- |
| `server_security_audit.sh` | 服务器安全巡检 | 只读；支持严格退出码 |
| `system_health_snapshot.sh` | 系统健康快照 | 只读；text / JSON；可选严格模式 |
| `system_self_heal.sh` | 故障自愈助手 | 只读诊断；生成修复建议 |
| `router_diagnostics.sh` | 软路由诊断 | 只读；转发、conntrack、路由和 MTU |
| `remote_inspection.sh` | 远程巡检中心 | SSH 只读巡检；支持预览 |
| `server_benchmark.sh` | 性能基准测试 | 只读；text / JSON |
| `disk_usage_analyzer.sh` | 磁盘空间占用分析 | 只读；支持多目录 |
| `ssl_cert_monitor.sh` | SSL 证书有效期巡检 | GNU / BSD 日期兼容 |

</details>

<details>
<summary>🌐 网络 / DNS / 日志（5）+ 💾 备份（1）</summary>

| 文件 | 用途 | 运行特性 |
| --- | --- | --- |
| `collect_repeat_dns.sh` | 分析 mosdns 重复查询域名 | 纯文本配置；原子更新规则；单实例锁；不清空源日志 |
| `enhanced-doh-test.sh` | 测试 DoH 节点延迟和能力 | 表格 / JSON / CSV |
| `nginx_access_analyzer.sh` | Nginx 访问日志分析 | 只读；可推送企业微信 |
| `search_ip.sh` | 分析 Nginx 高频 DNS 访问 IP | IP 缓存；可推送企业微信 |
| `server_status_report.sh` | 服务器状态报告 | 支持 `--dry-run` |
| `system_config_backup.sh` | 系统关键配置备份 | 权限 `600`；SHA-256 校验 |

</details>

<details>
<summary>🧩 PowerShell 向导与附赠（3）</summary>

| 文件 | 用途 | 运行特性 |
| --- | --- | --- |
| `setup_terminal.ps1` | 🪟 Windows 终端向导 | 预览 Fastfetch / Oh My Posh；`-Apply` 才安装 |
| `Mactype助手增强版 (Edge优化)-1.0.0.user.js` | Edge 字体渲染增强 | Tampermonkey / Violentmonkey |
| `VPS_nginx_CDN_伪装网址.conf` | HTTPS 伪装与反向代理模板 | 使用前替换域名、证书和端口 |

</details>

## ⚡ 快速开始

<p align="center">
  <img src="assets/shellbento-wave.svg" alt="ShellBento animated terminal wave" width="100%" />
</p>

> ✨ **酷炫但不打扰自动化**：终端模式可以显示 spinner、步骤条和颜色；JSON/CSV、cron、管道输出保持干净，动画只写入 stderr。GitHub 会播放上方 SVG 的波形动画，旧版客户端仍可看到静态标题。

### 📡 实时主机状态

README 中的状态表可以随当前主机刷新，不需要手工改数字：

```bash
./shell_tools.sh --dashboard --format markdown
./shell_tools.sh --dashboard --format json | jq '{score: .health_score, load: .load, memory_mb: .memory_available_mb, disk: .root_disk}'
```

交互终端可使用实时模式：

```bash
./shell_tools.sh --watch 2
```

示例输出：

| 指标 | 当前值 |
| --- | --- |
| 💚 健康评分 | 100/100 |
| 🧠 负载 | 0.20 |
| 💾 可用内存 | 1024 MB |
| 💽 根分区 | 42% |
| 🐧 内核 | `6.x` |
| 🧰 工具模块 | 24 |

> 💡 示例数值仅用于展示格式；执行命令即可获得当前机器的实时数据。

```bash
git clone https://github.com/BuBuXSY/ShellBento.git
cd ShellBento
chmod +x ./*.sh
./shell_tools_lint.sh
./platform_check.sh
./cleanup_junk.sh
```

`shell_tools.sh` 是统一入口：按 `d` 做运行前检查，按 `t` 打开新机向导。自动识别 Linux、OpenWrt、macOS 和 WSL，菜单只显示当前平台启用的工具。原来的独立脚本仍可直接运行；`--list` 保留完整目录，`--run` 会拒绝在不适配的平台启动脚本。菜单中的修改类工具仍需确认；自动识别系统不会自动安装、升级或修改配置。

`--diagnose` 只做只读检查：OpenWrt 走软路由诊断，Linux/macOS/WSL 走系统健康快照，Windows 原生 Bash 或未知平台仅做平台探测。OpenWrt 仍需先安装 Bash，其他依赖按工具而定。

```bash
./shell_tools.sh
./shell_tools.sh --platform
./shell_tools.sh --list --available
./shell_tools.sh --diagnose
./shell_tools.sh --doctor
./shell_tools.sh --doctor update_frp.sh
./shell_tools.sh --list
./shell_tools.sh --dashboard
./shell_tools.sh --dashboard --format json | jq .
./shell_tools.sh --dashboard --format markdown
./shell_tools.sh --watch 2
./shell_tools.sh --run system_health_snapshot.sh -- --format json

# 资源故障诊断与性能评分
./system_self_heal.sh --format json | jq .
./server_benchmark.sh --format json | jq .
./router_diagnostics.sh --format json | jq '{severity, recommendation, forwarding: .ipv4_forwarding}'
./remote_inspection.sh --host user@example.com --format json
```

`--doctor` 只检查平台、脚本文件、解释器和常用命令，不运行目标脚本也不安装依赖。按工具检查时，发现缺文件、缺依赖或平台不支持会返回 1；完整报告返回 0。不把基础检查通过当作权限、版本和网络都已验证。

查看任一脚本的参数：

```bash
./script_name.sh --help
```

## 🛠️ 常用命令

### 🧭 先识别平台

```bash
./platform_check.sh
./platform_check.sh --json | jq .
```

| 平台 | 自动适配 | 需要人工确认 |
| --- | --- | --- |
| 🐧 Linux | `/proc`、systemd/发行版包管理器、Nginx/FRP 服务路径 | 内核调优和系统写入仍需 root |
| 🍎 macOS | BSD `date`、`df`、`find`、`sysctl/vm_stat`、Homebrew 检测 | Linux 专属 systemd/内核/Nginx 部署脚本会先拒绝并给替代建议 |
| 📡 OpenWrt | BusyBox ash、opkg、procd、FRP 原生服务路径 | 运行工具台前先安装 Bash（例如 `opkg install bash`） |

### 🎛️ 预览与交互

系统变更脚本都提供预览入口，适合先审阅再执行：

```bash
./Auto_Upgrade_Nginx.sh --plan
./kernel_optimization.sh --scene vps --plan
./kernel_optimization.sh --status
./install_cert.sh --plan
./system_config_backup.sh --plan
./update_frp.sh --action install --role frpc --plan
./update_Country.sh --status
./cleanup_junk.sh --interactive
./cleanup_junk.sh --run --yes --days 14 --max-size 200M
```

`cleanup_junk.sh` 的默认行为是预览，不删除文件。它只处理超过保留天数和大小阈值、且文件名属于临时/缓存/旧日志类别的文件；每轮同时限制最大文件数和总字节数。`--interactive` 可选择每天、每周或每月写入 cron，也可以用 `--remove-cron` 移除本工具写入的任务。

`kernel_optimization.sh --status` 只读显示当前内核版本、CPU/内存、BBR 与默认队列状态、持久化配置是否存在以及最近备份；不会要求 root，也不会写入系统。`--plan` 会按所选场景列出主要调优策略。

交互执行时，脚本会读取 DMI/设备树型号、云厂商与虚拟化标识、CPU 架构和内存、IPv4 转发及 conntrack 状态，给出场景建议（SBC、低配/普通 VPS、主路由或裸机）。建议只会预填选择，用户可以确认采用，也可以进入手动菜单；命令行 `--scene` 始终优先。若参数无法应用，退出前会直接列出失败/跳过原因、影响和备份/运行时恢复路径，不需要先翻日志。

分析脚本支持直接参数和交互模式：

```bash
./disk_usage_analyzer.sh --target /var/log --top 20 --depth 2
./nginx_access_analyzer.sh --log-file /var/log/nginx/access.log --window 60 --no-push
./enhanced-doh-test.sh --interactive
./ssl_cert_monitor.sh --interactive
./system_health_snapshot.sh --interactive
```

仪表盘三种格式使用同一评分。根分区使用率达到 80%、可用内存低于或等于 10%、一分钟负载达到在线逻辑 CPU 数，每项扣 25 分。指标缺失时评分显示未知，JSON 中为 `null`。JSON 的 `load` 和 `memory_available_mb` 为数值或 `null`。

### 系统变更类

这些脚本会修改系统配置或服务，建议先在测试机执行。

```bash
# 安装 / 升级 Nginx
sudo ./Auto_Upgrade_Nginx.sh --channel stable

# 按服务器场景优化内核
sudo ./kernel_optimization.sh --scene vps

# 交互式申请或续期证书
sudo ./install_cert.sh

# 安装 FRP 客户端
sudo ./update_frp.sh --action install --role frpc

# 更新 GeoIP Country.mmdb
sudo ./update_Country.sh

# 备份系统关键配置
sudo ./system_config_backup.sh
```

Nginx 源码编译默认在 `/var/tmp` 创建私有临时目录；若该位置空间不足，会尝试 `/tmp`。所选文件系统需至少有 2GB 可用空间。可用 `sudo NGINX_BUILD_ROOT=/data ./Auto_Upgrade_Nginx.sh --channel stable` 指定其他已有目录；编译结束后脚本会清理临时目录。

OpenSSL 4.x 构建前会检查常见配置路径的 `ssl_ecdh_curve`。若预检发现 `secp256k1`，可以改为 `ssl_ecdh_curve X25519:secp384r1;`，然后重新运行。安装前，新二进制仍会执行 `nginx -t` 检查现有配置。用 `--no-njs` 可以关闭默认编入的 njs。

首次安装时，如果系统还没有 `/etc/nginx/nginx.conf`，脚本会部署默认 HTTP 站点，使用 `/usr/share/nginx/html` 作为站点根目录，并加载 `conf.d/*.conf` 和 `sites-enabled/*`。配置默认隐藏版本号并开启常见文本类型的 gzip 压缩。已有的 `nginx.conf` 会保留。需要配置域名、HTTPS 或反向代理时，可参考下方的 Nginx 模板。

### 只读巡检类

```bash
# 磁盘 Top 占用
TARGETS="/ /var/www /opt" TOP_N=20 ./disk_usage_analyzer.sh

# 安全巡检；发现风险时返回 1
EXIT_ON_WARNING=1 ./server_security_audit.sh

# 证书巡检；30 天内过期即告警
WARN_DAYS=30 EXIT_ON_WARNING=1 ./ssl_cert_monitor.sh
./ssl_cert_monitor.sh --remote-host example.invalid --remote-port 443

# 服务器报告预览，不推送
./server_status_report.sh --dry-run

# 只读系统健康快照；JSON stdout 可直接交给 jq
./system_health_snapshot.sh --format text
./system_health_snapshot.sh --format json | jq .
./system_health_snapshot.sh --strict --load-warn 2 --memory-warn-percent 90 --disk-warn-percent 90 --inode-warn-percent 90

LOG_FILE=/var/log/nginx/access.log TOP_N=20 ./nginx_access_analyzer.sh
LOG_FILE=/var/log/nginx/access.log WINDOW_MINUTES=60 BUCKET_MINUTES=15 ./nginx_access_analyzer.sh
```

### 网络与 DNS 类

```bash
# 测试 DoH 节点并输出机器可读 JSON
./enhanced-doh-test.sh -d example.com -t 5 -f json
./enhanced-doh-test.sh --endpoint https://resolver.example.invalid/dns-query --max-concurrency 4

# 分析高频 DNS 访问 IP，不执行推送
./search_ip.sh --log-file /var/log/nginx/access.log --no-push

# 使用指定 mosdns 监控配置
./collect_repeat_dns.sh --config ./dns_monitor.conf
```

## 🎨 控制台输出与机器可读结果

新增工具使用低噪声 NOC 风格状态标签。`COLOR_MODE=auto`（默认）仅在 stderr 为 TTY、未设置 `NO_COLOR` 且 `TERM` 不是 `dumb` 时启用 ANSI；`COLOR_MODE=never`（或支持的工具的 `--no-color`）始终禁用 ANSI；`COLOR_MODE=always` 始终启用 ANSI，并优先于 `NO_COLOR` 与 `TERM=dumb`。机器可读的 JSON / CSV 始终仅写入 stdout；人类状态信息写入 stderr。

公共 UI 辅助库负责可选的展示效果；独立运维脚本在库缺失时通常可降级显示。统一入口的新机向导依赖 `lib/terminal_setup.sh`，请使用完整检出。

## 🧪 和同类 GitHub Shell 项目的差异

参考 [testssl.sh](https://github.com/testssl/testssl.sh)（TLS 深度检测）、[Bash-it](https://github.com/Bash-it/bash-it)（Shell 扩展框架）和 [bashtop](https://github.com/aristocratos/bashtop)（Linux/macOS/FreeBSD 资源监控）的公开项目定位，本项目还需要持续补强的方向是：

- 🧩 更完整的跨平台 CI：现有 GitHub Actions 在 Ubuntu 和 macOS 运行同一套自检；OpenWrt 的 procd/opkg 实机验证仍需补充，不能把 Linux 测试当作 OpenWrt 实测。
- 📦 分发：已提供只写用户目录的 Git 安装入口；Homebrew tap、OpenWrt package 和 release tarball 尚未发布。
- 🔐 签名发布：下载校验已覆盖多个更新脚本，后续可增加 release checksum 签名和 SBOM。
- 🧪 更广的行为矩阵：当前有 Bats、ShellCheck、userscript 冒烟测试，后续可为每个写入类脚本加入临时根目录事务测试。
- 🧭 运行时诊断：`--doctor` 已检查平台、脚本和常用依赖；服务活性、权限与代理等高级检查暂未统一。

这些项目提供了很好的参考：`testssl.sh` 强调跨平台和机器可读输出，`Bash-it` 强调模块化与可安装性，`bashtop` 强调 Linux/macOS/FreeBSD 兼容；ShellBento 当前定位则是安全的运维变更、巡检和更新闭环。

## ⚙️ 配置方式

脚本优先使用命令行参数；批量部署或定时任务可使用环境变量。

| 脚本 | 常用环境变量 |
| --- | --- |
| `collect_repeat_dns.sh` | `DNS_MONITOR_CONFIG` |
| `disk_usage_analyzer.sh` | `TARGETS`、`TOP_N`、`MAX_DEPTH` |
| `nginx_access_analyzer.sh` | `LOG_FILE`、`TOP_N`、`MAX_LINES` |
| `search_ip.sh` | `NGINX_LOG_FILE`、`NALI_CACHE_FILE`、`WEBHOOK_URL` |
| `server_security_audit.sh` | `EXIT_ON_WARNING` |
| `server_status_report.sh` | `WEBHOOK_URL`、`SERVER_STATUS_CACHE_FILE`、`SERVER_STATUS_LOG_FILE` |
| `ssl_cert_monitor.sh` | `WARN_DAYS`、`CERT_DIRS`、`EXIT_ON_WARNING` |
| `system_config_backup.sh` | `BACKUP_DIR`、`EXTRA_PATHS`、`KEEP_DAYS` |
| 推送类脚本 | `WEBHOOK_URL` 或 `WECHAT_WEBHOOK_URL` |

`collect_repeat_dns.sh` 配置使用 `KEY=VALUE` 纯文本格式，不再执行或支持 Bash 数组/命令替换；`BLACKLIST_DOMAINS` 使用重复键（每行一个模式）。配置必须是非符号链接普通文件。锁默认为 `/run/lock/collect_repeat_dns.lock`，测试或受限环境可用 `DNS_MONITOR_LOCK_FILE` 覆盖。通知 webhook 仅接受 `https://`。


```bash
export WEBHOOK_URL="https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=xxx"
```

`TARGETS`、`CERT_DIRS` 和 `EXTRA_PATHS` 当前使用空格分隔，因此路径本身不能包含空格。

## 🧷 关键运行语义

- `install_cert.sh` 新签发默认使用 ECDSA P-384（`ec-384`）；有兼容需求时可用 `sudo ./install_cert.sh --keylength ec-256`。普通续期不迁移既有证书曲线。P-384 不是抗量子算法；混合 TLS 密钥交换由浏览器连接的 HTTPS 入口单独配置和验证。
- `install_cert.sh` 默认从官方 tag 下载 `acme.sh 3.1.3`，并校验 SHA-256 `efd12b265252f8875269960b6b31830731ccce2b3e6ff8e7ecfbee21fde35ab4`。覆盖 `ACME_SH_VERSION` 时必须同时提供对应的 `ACME_SH_SHA256`，否则拒绝安装。
- `Auto_Upgrade_Nginx.sh` 会校验 Nginx 官方源码签名及签名者固定指纹。默认 OpenSSL 4.1.1、`--openssl lts` 对应的 3.5.10、PCRE2 和 zlib 使用固定发布包 SHA-256。其余显式指定的 OpenSSL 版本先解析官方 tag。每次构建查询静态模块上游版本。NDK、headers-more、set-misc、ngx_cache_purge 和 njs 取最高的正式数字版本标签，ngx_brotli 和 GeoIP2 取上游默认分支最新提交。Brotli 库沿用 ngx_brotli 指定的子模块提交。下载时校验本次解析出的提交，实际提交写入构建清单。查询失败会停止升级。
- `update_frp.sh` 首次安装会生成权限为 `0600` 的本地回环占位配置并注册服务，但不会 enable/start。请先更换 token 或 OIDC、核对地址和端口、执行 `frpc verify -c /etc/frp/frpc.toml` 或 `frps verify -c /etc/frp/frps.toml`，再手动启动；升级已有安装时保留原服务启用/运行状态，失败则回滚事务。
- `update_Country.sh` 只有在本地 MMDB 的结构检查与上次保存的 SHA-256 同时匹配时才发送 ETag / Last-Modified 条件请求；替换和失败回滚都在目标目录内暂存后原子切换。
- `collect_repeat_dns.sh` 只轮转自身的监控日志，不会截断、覆盖或删除 MosDNS 正在写入的源查询日志。旧配置中的 `TRUNCATE_SOURCE_LOG=true` 已停用，仅产生告警；源日志请交给 MosDNS 或 `logrotate` 管理。
- `server_security_audit.sh` 的 `EXIT_ON_WARNING=1` 会在发现安全风险或检查不完整时返回 `1`；默认模式仍输出告警，但返回 `0`。
- `ssl_cert_monitor.sh` 的 `EXIT_ON_WARNING=1` 会在证书即将过期、已过期、无法解析、目录扫描不完整或未找到证书时返回 `1`；证书按 SHA-256 指纹去重后统计。
- `server_status_report.sh` 和 `search_ip.sh` 在正常推送模式下缺少 webhook 或推送失败都会返回 `1`。只有显式使用 `--dry-run` 或 `--no-push` 才按本地预览模式成功退出。

## 🚦 退出码

多数脚本遵循以下约定：

| 状态码 | 含义 |
| --- | --- |
| `0` | 执行成功，或只读检查未启用严格告警退出 |
| `1` | 运行失败、网络 / 服务失败，或严格模式发现告警 |
| `2` | 参数错误；`system_config_backup.sh` 也用它表示部分备份成功 |

自动化任务应同时检查进程退出码和企业微信接口返回的 `errcode`。

## 🔐 安全设计

- 下载内容先进入独立临时目录，并按来源校验固定 SHA-256、官方签名、固定 commit、文件类型和归档路径后再安装。
- Nginx、FRP、GeoIP 和备份更新使用暂存文件与原子替换，降低中断后留下半成品的风险。
- Nginx / FRP 服务启动失败时保留或恢复升级前二进制。
- `install_cert.sh` 要求证书目录为非符号链接目录并收紧至 `0750`；私钥会在部署后验证并设为 `0600`，证书和完整链为 `0644`。目录 `0755` 本身不等同于泄露私钥，但该工具现在默认采取更严格的最小访问策略。
- `install_cert.sh` 在部署后会解析 `nginx -T`，确认活动配置实际引用新证书和私钥；如果 Nginx 仍引用旧路径，操作会失败并给出修复路径，避免“文件更新成功但外网仍返回旧证书”。
- 只有 DNS API 模式会安装 acme.sh 自动续期 cron。手动 DNS 模式需要人工添加 TXT 记录，因此脚本会明确提示不能无人值守续期。
- `kernel_optimization.sh` 先在目标目录中生成并原子替换持久化文件，保留文件存在状态、配置备份和运行时恢复脚本。失败时会清理候选文件并明确报告备份/恢复位置；运行时内核参数只能补偿性恢复，不能提供内核级原子事务保证。
- 所有企业微信 webhook 仅接受 HTTPS，并限制 curl 协议及重定向为 HTTPS。
- 日志分析与 webhook 推送会清理控制字符、转义 JSON，并检查企业微信应用层状态。
- 备份脚本拒绝根目录和路径穿越输入，归档默认权限为 `600`。

## 🌐 Nginx 模板

`VPS_nginx_CDN_伪装网址.conf` 是一份完整配置模板。使用前至少修改：

1. `user nginx`；Debian / Ubuntu 软件包安装通常改为 `user www-data`。
2. `example.com` 与 `/etc/nginx/ssl` 下的证书路径。
3. `camouflage_host` 伪装站域名。
4. `xray_backend`、`xui_backend` 的端口和分流路径。
5. `resolver`，按服务器实际 DNS 环境调整。

部署前必须验证：

```bash
sudo nginx -t -c /path/to/VPS_nginx_CDN_伪装网址.conf
```

## 🧩 Userscript

`.user.js` 文件可通过 Tampermonkey 或 Violentmonkey 安装。当前实现处理了：

- `document-start` 阶段 `<head>` 尚未创建的情况。
- Edge 首次运行和快捷预设未打开设置面板时的空节点访问。
- DPI 变化检测、字间距关闭后的无效 CSS，以及关闭设置时恢复未保存预览。

## 🧪 开发与验证

完整本地检查：

```bash
sudo apt-get install bats shellcheck
./shell_tools_lint.sh
./shell_tools_lint.sh --static-only
shellcheck --severity=warning ./*.sh lib/*.sh
bats tests/*.bats
node ./tests/userscript_smoke_test.js
git diff --check
```

`shell_tools_lint.sh` 会检查：

- Shell 语法与 shebang 对应的解释器。
- ShellCheck warning 级问题（本机已安装时）。
- 检查 Shell 脚本及公共库中变量紧邻非 ASCII 字符的写法，要求使用 `${name}` 明确边界，避免旧编码 locale 下误解析变量名。
- 在本机已安装的 C、UTF-8、ISO-8859-1、GBK locale 下检查语法；参数展开中的中文默认值也使用引号包裹，例如 `${name:-"未知"}`。
- 统一脚本头部、emoji / 彩色输出和可执行权限。
- Userscript metadata、JavaScript 语法与 `document-start` 冒烟测试。
- 使用 Bats 验证所有 Shell 工具的帮助入口和无副作用参数校验路径。

GitHub Actions 会安装 Bats 与 ShellCheck 后执行同一套检查。未安装 Bats 的本地环境仍可运行静态检查，但会跳过行为测试。

## 🤝 参与贡献

欢迎提交 bug 报告、兼容性修复和独立可复用的运维工具。提交前请阅读 [贡献指南](CONTRIBUTING.md)、[安全策略](SECURITY.md) 和 [变更日志](CHANGELOG.md)，并执行 `./shell_tools_lint.sh`。

ShellBento 的贡献约定：新脚本应明确副作用、提供 `--help`、校验外部下载内容，并避免提交密钥、真实域名或机器配置。

## 🧭 兼容性

- 只读巡检、磁盘分析、DoH 测试、证书巡检、平台探针和多数日志工具支持 Linux / macOS / OpenWrt 的可用子集。
- `update_frp.sh` 支持 Linux 服务管理和 OpenWrt BusyBox `ash` / procd；macOS 会给出 launchd/Homebrew 替代建议。
- `system_health_snapshot.sh` 在 Linux 使用 `/proc`，在 macOS 使用 `sysctl` / `vm_stat`，在精简 OpenWrt 上对缺失数据报告告警而不伪造数值。
- `ssl_cert_monitor.sh` 兼容 GNU 与 BSD 风格 `date`，证书搜索按平台选择 `find -xdev` 或 BSD 可用参数。
- `disk_usage_analyzer.sh` 提供 GNU `find -printf` 的 `wc` 回退；`server_status_report.sh` 提供 Linux `/sys` 和 macOS 路由/内存回退。
- `kernel_optimization.sh`、`Auto_Upgrade_Nginx.sh`、`install_cert.sh`、`update_Country.sh` 的写入路径面向 Linux；在 macOS/OpenWrt 会先拒绝并给出平台替代方案。
- `cleanup_junk.sh` 在三类平台都优先使用安全预览；Linux/OpenWrt/macOS 均可通过 cron 运行，默认受保护目录和符号链接会被跳过。
- `search_ip.sh` 如需显示 IP 归属地，建议安装 `nali`；不安装时仍输出频次分析。

## 📜 License

本项目使用 [MIT License](LICENSE)。
