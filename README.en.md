# 🍱 ShellBento · Terminal Ops Toolbox

**One toolbox, served for your system.** 🩺 Check first, 👀 preview changes, and 🛡️ keep a rollback path where supported.

> 🎯 **In one line**: 25 Shell scripts including the installer for Linux / OpenWrt / macOS ops. Flagships: `kernel_optimization.sh` (BBR / sysctl tuning with `--plan` preview and transactional rollback — no more blind overwrites 🚫) and `Auto_Upgrade_Nginx.sh` (Nginx source builds with official signature verification 🔐 and automatic rollback on failure ↩️). Plus FRP 🚇, SSL certificates 🔒, health checks 🩺, DNS 🧠 and log analysis 📊.

[![ShellBento CI](https://github.com/BuBuXSY/ShellBento/actions/workflows/shell-tools-lint.yml/badge.svg)](https://github.com/BuBuXSY/ShellBento/actions/workflows/shell-tools-lint.yml)
[![Tools](https://img.shields.io/badge/tools-25-blue.svg)](README.en.md)
[![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20OpenWrt-green.svg)](README.en.md)
[![License](https://img.shields.io/badge/license-MIT-orange.svg)](LICENSE)

<p align="center">
  <img src="assets/demo-terminal.svg" alt="ShellBento terminal demo: dashboard and --plan preview" width="100%" />
</p>

🌐 [中文说明](README.md)

[🖥️ Terminal setup and plugins](#terminal-setup)

## 🚀 Quick start

New certificates issued by `install_cert.sh` use ECDSA P-384 (`ec-384`) by default. Use `sudo ./install_cert.sh --keylength ec-256` for compatibility. Existing renewals retain their configured key type. P-384 is not post-quantum; configure and verify hybrid TLS key exchange separately at the public HTTPS endpoint.

**🐧 Linux / macOS / WSL / OpenWrt:** download the stable entry point from `main`, clone the toolbox, and open its menu. Press `o` for the read-only system check.

```sh
u=https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/install.sh; f=$(mktemp) && { curl -fsSL "$u" -o "$f" || wget -qO "$f" "$u"; } && sh "$f" --apply --open
```

To inspect first, run the download portion separately, then `less "$f"` and `sh "$f"` (plan only). The default location is `~/.local/share/ShellBento`; existing directories are not overwritten. Add `--install-deps` to install missing Git/Bash with your configured package manager; no repositories are added. Root-only OpenWrt requires `--allow-openwrt-root` on the final `sh` command. Omit `--open` outside an interactive terminal.

**🪟 Native Windows PowerShell** (Git required): clone and run a read-only hardware check. It does not change settings.

```powershell
git clone https://github.com/BuBuXSY/ShellBento.git; if ($LASTEXITCODE -eq 0) { & .\ShellBento\optimize_windows.ps1 }
```

To customize the terminal, enter the checkout and run `.\setup_terminal.ps1` to choose Fastfetch or Oh My Posh.

## ⚡ Try it in one minute (read first, run second 👀)

Every script runs standalone — no need to clone the whole repo. We **do not recommend `curl | bash`** 🙅 — download, read, then run:

```bash
# ⭐ Flagship: kernel tuning — preview the plan first, writes nothing
curl -O https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/kernel_optimization.sh
less kernel_optimization.sh
bash kernel_optimization.sh --scene vps --plan

# 🩺 Read-only health snapshot, zero side effects
curl -O https://raw.githubusercontent.com/BuBuXSY/ShellBento/main/system_health_snapshot.sh
bash system_health_snapshot.sh --format json
```

Or grab everything and use the interactive toolbox 🧰:

```bash
git clone https://github.com/BuBuXSY/ShellBento.git
cd ShellBento
./shell_tools.sh --dashboard
```

From the ShellBento menu, press `d` for readiness checks or `t` for the optional setup wizard. The launcher detects Linux, OpenWrt, macOS, and WSL, then shows only tools enabled on that platform. Direct scripts and the full `--list` catalog remain available. `--run` rejects tools not enabled on the detected platform. Detection alone never installs anything or changes configuration.

```bash
./shell_tools.sh --platform
./shell_tools.sh --list --available
./shell_tools.sh --diagnose
./shell_tools.sh --doctor
./shell_tools.sh --doctor update_frp.sh
```

`--doctor` checks the platform, script files, interpreters, and common commands without running the tools or installing dependencies. A selected tool returns 1 if blocked; the full inventory is informational. It does not verify permissions, versions, or network access.

`--diagnose` is read-only: it runs router diagnostics on OpenWrt, a health snapshot on Linux/macOS/WSL, and platform inspection on native Windows Bash or an unknown system. OpenWrt still requires Bash; individual tools may require additional dependencies.

### 🧭 Device-aware optimization (read-only by default)

Press `o` or run `./shell_tools.sh --optimize`. It reads local CPU, memory, storage, and platform capabilities; it does not benchmark the Internet or change settings by default.

- 📡 **OpenWrt:** preview or adjust the rates on one already enabled, named CAKE/fq_codel SQM queue. Use wired measurements for both rate inputs; there is no guessed bandwidth. It leaves firewall/offload policy untouched, keeps a backup, and attempts recovery if configuration or queue verification fails.
- 🐧 **Linux:** preview or apply `balanced` or an eligible hardware-recommended TuneD profile. No extra sysctl changes, dependency installs, or host tuning from WSL/containers.
- 🍎 **macOS:** enable the current user's Finder path bar as a reversible usability preference, not a performance claim.
- 🪟 **Windows:** `.\optimize_windows.ps1` inspects the device and available power plans. `-Balanced -Apply` switches only to an existing Balanced plan after confirmation, saving the previous plan. No services, updates, startup entries, or apps are disabled.

For Bash, add `--apply` to a single selected action and enter `APPLY`. Use `--optimize --restore <backup-directory>` to preview undo; add `--apply` to confirm. The Windows undo command is `.\optimize_windows.ps1 -Restore <backup-file> -Apply`. Restore refuses settings that changed after the backup. OpenWrt previews check for pending SQM changes, flow offload, and a live queue; blocked previews explain why without writing anything. For router changes, stay connected over LAN or console and compare loaded latency and throughput before/after.

<a id="terminal-setup"></a>

### 🖥️ Optional terminal setup

**Starting fresh? Preview, then apply.** Run these from your checkout on Linux, macOS, or WSL, or press `t` in the toolbox for the interactive wizard.

```bash
# 1. Review the plan without changing your machine
./shell_tools.sh --setup-terminal --zsh-plugins --fzf --starship --plan
# 2. If the plan looks right, apply as a normal user; reopen Zsh afterward
./shell_tools.sh --setup-terminal --zsh-plugins --fzf --starship --apply
# Prefer Powerlevel10k? Preview this alternative instead of Starship
./shell_tools.sh --setup-terminal --zsh-plugins --powerlevel10k --plan
```

| Option | What it does |
|---|---|
| `--oh-my-zsh` | Framework with `git`, `extract`, and the default `robbyrussell` prompt |
| `--zsh-plugins` | Includes the framework and enables `cp`, `command-not-found`, `zsh-autosuggestions`, `zsh-completions`, and `zsh-syntax-highlighting`. Completion definitions are available before the framework initializes completion; syntax highlighting loads last. |
| `--fzf` | Installs just the fuzzy finder executable, without changing key bindings or completion |
| `--starship` / `--powerlevel10k` | Choose one prompt; Powerlevel10k also selects Oh My Zsh |
| `--fastfetch` / `--pokemonsay` | Independently installable; not added to shell startup |

**Already customized Zsh? Keep your setup.** Existing installations are never pulled or updated. ShellBento only migrates a byte-for-byte match for its old generated profile and creates backups. If you already have a custom prompt or separate `compinit` setup, integrate manually. For fzf alone, run `./shell_tools.sh --setup-terminal --fzf --apply`. New framework, plugin, and Powerlevel10k checkouts use pinned commits from their official projects. Installation does not load downloaded code or change your login shell. Homebrew, APT, DNF/YUM, Pacman, Zypper, and APK are supported where packages are available. No software sources are added. This wizard does not support OpenWrt.

On Windows, run `.\setup_terminal.ps1` to choose Fastfetch and/or Oh My Posh with a simple theme that does not need a Nerd Font. Explicit switches preview unless you add `-Apply`.

```powershell
.\setup_terminal.ps1 -Fastfetch -OhMyPosh
```

PowerShell execution policy and terminal fonts are not changed. Use WSL for Pokemonsay and Oh My Zsh.


## 📊 Compare before and after

Capture twice on the same device under comparable workloads. Collection does not need Python; the comparison needs Python 3 and the full checkout. Copy OpenWrt snapshots to a computer if Python is not installed on the router.

```bash
./system_health_snapshot.sh --format json > before.json
# Repeat under the same workload after a change.
./system_health_snapshot.sh --format json > after.json
./system_health_snapshot.sh --compare before.json after.json
```

In the Windows checkout, run `.\optimize_windows.ps1 -Snapshot | Out-File -Encoding utf8 before.json`, then repeat for `after.json`. Compare with `py -3 .\lib\snapshot_compare.py before.json after.json` (or use `python`). Missing readings are `n/a`, not zero. These are observations, not a performance benchmark; measure SQM loaded latency and throughput separately.


## 🩹 Local maintenance workflow (first supported action)

Inspection is read-only by default. The v1 JSON reports a severity and stable issue codes. Unavailable service counts are `null`, not zero. By default a completed scan exits 0; with `--strict`, warnings or missing readings exit 1 and critical issues exit 3. Bad arguments exit 2, blocked actions exit 3, and transaction, validation, or audit failures exit 4.

```bash
./shell_tools.sh --run system_self_heal.sh -- --plan --format json
./shell_tools.sh --run system_self_heal.sh -- --workflow tuned-balanced
# Only apply in a native Linux maintenance window:
sudo ./system_self_heal.sh --workflow tuned-balanced --apply
# Preview undo with the reported backup ID before adding --apply.
sudo ./system_self_heal.sh --rollback BACKUP_ID
```

The action requires running TuneD, a verified original profile, and a local recommendation of `balanced`. Apply and undo both require typing `APPLY` in a terminal. ShellBento records intent before changing the profile, verifies it afterward, and checks resource status again. It attempts recovery on verification failure but will not overwrite an intervening change. Only the latest transaction can be undone. The private local log `/root/.shellbento-self-heal/audit.jsonl` records hostname, timestamp, version, change, and outcome; nothing is uploaded. This workflow does not install services, inspect remote hosts, or delete files.


## 🌐 Read-only fleet checks

Copy the [example inventory](examples/hosts.example.json) to your own `hosts.json`. Only list hosts you are authorized to inspect. Use configured OpenSSH aliases with already verified host keys. Store IDs, aliases and groups, not passwords, keys or commands.

```bash
# Validate and list selected hosts without connecting
./remote_inspection.sh --inventory hosts.json --group lab
# Opt in to read-only SSH and save a local JSON report
./remote_inspection.sh --inventory hosts.json --collect --group lab --jobs 3 --format json > health-before.json
# Compare new issues, repeats, and recoveries
./remote_inspection.sh --inventory hosts.json --collect --group lab --baseline health-before.json --format csv
```

The controller needs Python 3 and OpenSSH (WSL works for Windows). Each selected host needs a ShellBento checkout at the default path, `~/.local/share/ShellBento`. This mode only runs the fixed JSON health snapshot. It does not deploy files, elevate privileges, accept new host keys, or discover other hosts. An inventory can contain up to 64 hosts, with three concurrent sessions and a 12-second per-host timeout by default. Exit codes: 0 for a valid plan or all healthy, 1 for an issue or unavailable reading, 2 for bad input. The default memory and system-disk thresholds are 90%. Use the same host IDs and thresholds when comparing. No automatic notifications or repairs are enabled; the legacy `--host` mode remains unchanged.


## 🕒 Scheduled read-only checks and event deduplication

Copy the [schedule config](examples/scheduling/fleet-schedule.example.json) to `~/.config/shellbento/fleet-schedule.json`, with your reviewed `hosts.json` next to it. Select one authorized group. Validate offline first (no SSH and no state writes):

```bash
python3 lib/fleet_schedule.py --config "$HOME/.config/shellbento/fleet-schedule.json"
```

Create the configured private `state_dir` with mode `0700` (for example, `install -d -m 700 "$HOME/.local/state/shellbento/lab"`). Check SSH aliases, keys and scope before manually adding `--run`. Use separate directories for separate group policies. Changes to targets or thresholds refuse to overwrite the existing baseline; choose a fresh state directory.

Reports confirm a state after **two consecutive observations** by default. The first healthy reading is quiet. A gap over 90 minutes resets unconfirmed counts, not confirmed states. Only new issues, confirmed issue-state changes and recoveries are emitted to local stdout as JSONL. The last 128 events also persist in private `fleet-state.json`. Overlapping runs skip rather than starting another SSH batch. No automatic repairs or external notifications.

- **Linux systemd user timer:** review the [service](examples/scheduling/shellbento-fleet.service) and [timer](examples/scheduling/shellbento-fleet.timer), check local paths, then copy them into `~/.config/systemd/user/` and manually reload and enable the timer. It runs twice an hour; read events in the user journal. To stop: `systemctl --user disable --now shellbento-fleet.timer`.
- **cron / OpenWrt cron:** adapt the [cron example](examples/scheduling/crontab.example) to local absolute paths and rotate the local log. An OpenWrt controller needs Python 3 and OpenSSH; a router being observed does not need Python for its snapshot. Remove the cron line to stop.

📊 Connect existing health reports to monitoring: [Prometheus textfile export](docs/prometheus.md).

## 📈 Fleet trends and rollback center

These tools read only the local files you select. They do not connect over SSH, install dependencies, or modify devices. Python 3 is required.

- **Fleet trends**: Compare complete fleet JSON snapshots over time, using stable host IDs. An alert transition log is not a substitute for full snapshots. [Usage and missing-data handling](docs/fleet-trends.md)
- **Rollback center**: List backups under approved roots and preview supported differences and restores. Nothing is executed, deleted, or overwritten; some legacy formats are inventory-only. [Supported backups and safety boundaries](docs/rollback-center.md)

## 🏆 Why this toolbox?

| ✨ Highlight | 🔧 How it works |
| --- | --- |
| 🔐 **Signature / hash verification** | Nginx sources verified against the official signature + pinned fingerprint; acme.sh, OpenSSL, PCRE2, zlib pinned by version + SHA-256; FRP downloads checked against official checksums with tar path-traversal protection. Zero `curl \| bash` in the whole repo 🚫 |
| ↩️ **Transactional rollback** | Downloads land in isolated temp dirs, staged then atomically swapped; failed Nginx / FRP starts restore the previous binary; kernel tuning writes backups + a runtime recovery script 💾 |
| 👀 **Dry-run / `--plan` preview** | Write-capable scripts show the plan before touching your system: `kernel_optimization.sh --plan`, `Auto_Upgrade_Nginx.sh --plan`, `cleanup_junk.sh` previews by default 🧹 |

## 🎪 Tool catalog (25 Shell scripts + the PowerShell wizard and extras)

<details>
<summary>🧰 Toolbox & self-check (4)</summary>

| 🔧 File | 🎯 Purpose | ⚠️ Notes |
| --- | --- | --- |
| `install.sh` | 🍱 Installer | Preview by default; explicitly apply to clone into a new directory |
| `shell_tools.sh` | 🧰 Interactive toolbox | Categories, health dashboard, parameter preview, change confirmation |
| `shell_tools_lint.sh` | 🧪 Repository self-check | ShellCheck + userscript smoke test |
| `platform_check.sh` | 🧭 Platform detection | Linux / macOS / OpenWrt, package & service managers |
| `shell_security_scan.sh` | 🛡️ Shell security scan | Read-only; dangerous pattern hints |

</details>

<details>
<summary>🔧 Write-capable ops (root, 6)</summary>

| 🔧 File | 🎯 Purpose | ⚠️ Notes |
| --- | --- | --- |
| `kernel_optimization.sh` | ⭐ Linux kernel & network tuning | root; server scenes; `--plan` preview, backup & recovery |
| `Auto_Upgrade_Nginx.sh` | ⭐ Build / upgrade Nginx from source | root; official signature check; transactional rollback |
| `install_cert.sh` | 🔐 Issue, renew & deploy SSL certs | root; pinned & verified acme.sh; new issuance defaults to ECDSA P-384 |
| `update_frp.sh` | 🚇 Install, update, uninstall FRP | OpenWrt / Linux; first install does not auto-start |
| `update_Country.sh` | 🌏 Update GeoIP Country.mmdb | Conditional download; atomic swap |
| `cleanup_junk.sh` | 🧹 Junk & cache cleanup | Preview by default; age/size based |

</details>

<details>
<summary>🩺 Read-only inspection & diagnostics (8)</summary>

| 🔧 File | 🎯 Purpose | ⚠️ Notes |
| --- | --- | --- |
| `server_security_audit.sh` | 🛡️ Server security audit | Read-only; strict exit codes |
| `system_health_snapshot.sh` | 🩺 System health snapshot | Read-only; text / JSON; strict mode |
| `system_self_heal.sh` | 🩹 Self-heal assistant | Read-only diagnosis; fix suggestions |
| `router_diagnostics.sh` | 🛜 Router diagnostics | Read-only; forwarding, conntrack, routes, MTU |
| `remote_inspection.sh` | 🌐 Remote inspection hub | SSH read-only checks; preview support |
| `server_benchmark.sh` | 🚀 Performance benchmark | Read-only; text / JSON |
| `disk_usage_analyzer.sh` | 💽 Disk usage analysis | Read-only; multi-directory |
| `ssl_cert_monitor.sh` | 🔐 SSL expiry monitor | GNU / BSD date compatible |

</details>

<details>
<summary>🌐 Network / DNS / logs (5) + 💾 backup (1)</summary>

| 🔧 File | 🎯 Purpose | ⚠️ Notes |
| --- | --- | --- |
| `collect_repeat_dns.sh` | 🧠 Analyze repeated mosdns queries | Plain-text config; atomic rule updates; single-instance lock |
| `enhanced-doh-test.sh` | 🧪 DoH endpoint latency & capability test | Table / JSON / CSV |
| `nginx_access_analyzer.sh` | 📊 Nginx access log analysis | Read-only; WeCom webhook push |
| `search_ip.sh` | 🔍 High-frequency DNS client IPs in Nginx logs | IP cache; WeCom webhook push |
| `server_status_report.sh` | 📊 Server status report | `--dry-run` support |
| `system_config_backup.sh` | 💾 Critical config backup | Mode `600`; SHA-256 verified |

</details>

<details>
<summary>🧩 Extras (non-Shell, 2)</summary>

| 🔧 File | 🎯 Purpose | ⚠️ Notes |
| --- | --- | --- |
| `setup_terminal.ps1` | 🪟 Windows terminal wizard | Preview Fastfetch / Oh My Posh; use `-Apply` to install |
| `Mactype助手增强版 (Edge优化)-1.0.0.user.js` | ✨ Edge font rendering enhancer | Tampermonkey / Violentmonkey |
| `VPS_nginx_CDN_伪装网址.conf` | 🧱 HTTPS camouflage & reverse-proxy template | Replace domain, cert and ports before use |

</details>

## 📚 More

- 📖 Full documentation (Chinese): [README.md](README.md)
- 📝 Changelog: [CHANGELOG.md](CHANGELOG.md)
- 🛡️ Security policy: [SECURITY.md](SECURITY.md)
- 🤝 Contributing: [CONTRIBUTING.md](CONTRIBUTING.md)

> 💡 Output contract: JSON/CSV goes to stdout only, status to stderr; `NO_COLOR` is honored; exit codes are `0` ok / `1` findings / `2` usage error — built for automation 🤖.
