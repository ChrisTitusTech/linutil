---
title: Getting Started with Linutil
description: Run Linutil with one curl command or install it from the AUR, openSUSE, Cargo or Nix, then learn its CLI flags and shortcuts.
weight: 1
---

## Welcome to Linutil!

Linutil is a distro-agnostic Linux toolbox built in Rust. It provides an interactive terminal UI (TUI) for installing applications, configuring your system, and running common Linux setup tasks — all from one place.

## System Requirements

Before running Linutil, ensure your system meets these requirements:

- **Operating System**: Any modern Linux distribution (Arch, Fedora, Debian, Ubuntu, openSUSE, Alpine, Void, Solus, etc.)
- **Architecture**: x86_64 or aarch64
- **Shell**: Bash or a compatible POSIX shell
- **Internet Connection**: Required for downloading applications and scripts
- **curl**: Pre-installed on most distributions

## Running Linutil

Linutil runs directly from a single curl command — no installation required.

### Stable Branch (Recommended)

```bash
curl -fsSL https://christitus.com/linux | sh
```

### Dev Branch (Latest Features)

```bash
curl -fsSL https://christitus.com/linuxdev | sh
```

> [!NOTE]
> The dev branch may contain untested features. Use the stable branch for day-to-day use.

## Installing Linutil Locally

If you prefer a persistent local install, Linutil is available through several package managers.

### Arch Linux (AUR)

```bash
# Using paru
paru -S linutil

# Using yay
yay -S linutil

# Stable pre-compiled binary
paru -S linutil-bin
```

### openSUSE

```bash
sudo zypper install linutil
```

### Cargo

```bash
cargo install linutil_tui
```

### Nix

With flakes enabled, you can run it straight from the repository. This builds and starts Linutil without adding it to your profile:

```bash
nix run github:ChrisTitusTech/linutil
```

> [!NOTE]
> Cargo installs require manual updates via `cargo install --force linutil_tui`, or use the built-in **Linutil Updater** script inside the tool.

## CLI Arguments

View all available options:

```bash
linutil --help
```

### Options

| Flag | Description |
|------|-------------|
| `-c`, `--config <path>` | Path to a TOML config file (see [Automation](../automation/)) |
| `-t`, `--theme <theme>` | Theme to start with: `terminal` (the default), `default` (Linutil), `compatible`, `nord`, `tokyo-night`, `one-dark`, `monochrome`, `lucent-orng`, `github`, `material` or `flexoki` |
| `-y`, `--skip-confirmation` | Skip the confirmation prompt before running commands |
| `-s`, `--size-bypass` | Bypass the minimum terminal size check |
| `-m`, `--mouse` | Enable mouse interaction |
| `-r`, `--bypass-root` | Don't show the warning when Linutil is run as root |
| `-u`, `--override-validation` | Show every entry, even ones that aren't supported on your system (unsafe) |

When using the curl command, pass flags after `sh -s --`:

```bash
curl -fsSL https://christitus.com/linux | sh -s -- --theme nord
```

## Navigating the TUI

Once Linutil launches, you'll see a tree-style menu on the left and a description panel on the right.

### Keyboard Shortcuts

Shortcuts are lowercase only. Press `?` for the full list inside Linutil.

| Key | Action |
|-----|--------|
| `↑` / `↓` or `k` / `j` | Move up/down in the list |
| `Enter` or `→` | Open a folder / run a command |
| `←`, `h`, or `Esc` | Go to the parent folder |
| `Tab` / `Shift+Tab` | Next / previous category |
| `1`–`9` | Jump to a category |
| `/` | Search |
| `p` | Script preview (`p` or `Esc` closes it) |
| `d` | Command description (`d` or `Esc` closes it) |
| `v` | Multi-selection mode |
| `Space` | Select a command in multi-selection mode |
| `t` | Next theme |
| `s` | Toggle the stars |
| `?` | Help (`?` or `Esc` closes it) |
| `q` or `Ctrl+C` | Quit Linutil |

At supported action menus, `Esc` goes back. While a command runs, `Ctrl+C` cancels it; repeated presses escalate if needed. Other keys, including `Esc`, go to the command. After it finishes, `l` saves the log, `PageUp`/`PageDown` scroll, and other keys close the window.

If background work remains, the window shows a warning. Use `Ctrl+C` to stop it or `Ctrl+D` to leave. Leaving may allow that work to continue.

### Menu Structure

Linutil is organized into these main categories:

- **Applications Setup** — Install popular Linux software
- **Gaming** — Gaming dependencies, emulators, game configs
- **Security** — Firewall setup and hardening
- **System Setup** — Distro-specific configuration (Arch, Fedora, Debian, Ubuntu, etc.)
- **Utilities** — Monitor control, printers, Bluetooth, WiFi, and more

## Your First Steps

Here are recommended actions for new users:

### 1. Browse and Install Applications

1. Navigate to **Applications Setup**
2. Browse categories (browsers, developer tools, communication apps, etc.)
3. Select an application and press `Enter` to run the install script

### 2. Set Up Your Distro

1. Navigate to **System Setup**
2. Find your distribution (Arch, Fedora, Debian, Ubuntu)
3. Run distro-specific scripts like AUR helpers, RPM Fusion, or package updates

### 3. Configure Utilities

1. Navigate to **Utilities**
2. Set up monitors, manage Bluetooth/WiFi, or configure services

## Troubleshooting First Run

### Script Won't Download

If the curl command fails, check your internet connection or try:

```bash
curl -fsSL https://github.com/ChrisTitusTech/linutil/releases/latest/download/start.sh | sh
```

### Permission Errors

Most scripts require sudo access. Linutil will prompt for your password when needed.

### Terminal Size Warning

If you get a terminal size warning, resize your terminal to be larger, or use the `--size-bypass` flag:

```bash
curl -fsSL https://christitus.com/linux | sh -s -- --size-bypass
```

## Next Steps

- [Application Setup](../store/) — Learn about installing software
- [System Setup](../tweaks/) — Distro-specific configuration
- [Features & Utilities](../features/) — Security, gaming, and utilities
- [Automation](../automation/) — Run Linutil with a config file
- [FAQ](../../faq/) — Common questions and answers
