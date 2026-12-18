# 📝 Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html) once releases are tagged. 🏷️

## 🚧 [Unreleased]

### 🎨 Changed

- New certificate issuance defaults to ECDSA P-384 for both DNS verification paths. Use `--keylength ec-256` to opt out; existing renewals keep their key type.

- Rebranded the toolbox interface and bilingual project materials as **ShellBento**. Existing repository links, script names, and JSON/TSV output stay compatible.

### ✨ Added

- Add an opt-in Oh My Zsh plugin pack, optional fzf CLI, and Powerlevel10k as an alternative to Starship in the terminal setup wizard.

- Added device-aware optimization previews and explicit, reversible actions for an existing OpenWrt SQM queue, Linux TuneD, macOS Finder preferences, and Windows power plans.

- The POSIX installer detects existing package managers and optionally installs only missing Git/Bash prerequisites, including OpenWrt HTTPS support, without adding repositories.

- Added a preview-first `install.sh` for installing the toolbox into a new user directory without sudo or shell profile changes.

- Router diagnostics now classify risk and emit recommendations; remote inspection now supports per-host JSON records including connection failures.
- Self-heal diagnostics now report severity, failed systemd service count, recommendations, and a JSON contract; server benchmarks now include a score and elapsed time.
- Dashboard now supports Markdown output for README/status pages and an interactive `--watch` refresh mode while preserving JSON automation output.
- Shell_Tools dashboard now supports `--dashboard` text output and `--dashboard --format json` for monitoring integrations, with health score, load, memory, root disk, kernel, and module count.
- Expanded Shell_Tools to 23 modules with a dashboard, performance benchmark, router diagnostics, Shell security scan, self-heal recommendations, and SSH read-only inspection. New modules support preview or read-only operation and emoji-rich terminal output.
- Kernel optimization adds a read-only `--status` inspection and scene-specific strategy details to `--plan`, so current capability and persisted configuration can be reviewed before mutation.
- Kernel optimization now recommends a scene from hardware, provider, virtualization, memory, and routing signals while retaining manual selection; failed or degraded runs show actionable reasons and recovery paths before exit.

- Added configurable health thresholds, opt-in remote TLS inspection, Nginx time windows/buckets, and custom HTTPS DoH endpoints with bounded concurrency.
- Expanded Bats coverage for safe validation paths.

- Added a standalone, read-only `system_health_snapshot.sh` with text/JSON output, strict mode, and no-color behavior.
- Added an optional NOC-style UI helper with documented `COLOR_MODE=auto|always|never` precedence (`always` forces ANSI; `auto` honors `NO_COLOR`, `TERM=dumb`, and non-TTY output) without becoming a runtime dependency.
- Fixed DNS monitor default blacklist initialization so ShellCheck warning checks pass.

- Added Bats behavior tests for safe command paths and invalid arguments.
- Added contributor guidance, a security reporting policy, and GitHub issue and pull-request templates.
- Expanded local and CI validation to run Shell behavior tests when Bats is available.
- DNS monitor configuration is now constrained plain text, never sourced, and shared output uses a non-blocking lock.
- Certificate deployment tightens directory and private-key permissions with post-install verification.
- Kernel optimization records persistent-file state and restores persistent files on failed transactions; runtime recovery remains compensating rather than atomic.
- Notification webhooks require HTTPS and curl redirects are restricted to HTTPS.

## 📅 2026-07-11


- Hardened download, validation, rollback, backup, and diagnostic behavior across the toolset.
- Added the repository self-check workflow and userscript smoke tests.
