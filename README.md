<p align="center">
  <img src="assets/banner.svg" alt="SSH VPN Connect for macOS &amp; Windows — Liquid-glass SSH SOCKS5 tunnel with TLS SNI" width="100%" />
</p>

<p align="center">
  <code>v1.0</code> · <code>macOS 12.0+ (arm64)</code> · <code>Windows 7 SP1 – 11</code> · <code>TLS SNI</code> · <code>Keychain / DPAPI</code>
</p>

<p align="center">
  A lightweight, native desktop utility for creating an encrypted <strong>SSH dynamic SOCKS5 VPN tunnel</strong> on <strong>macOS</strong> and <strong>Windows</strong> — wrapped in a matching dark liquid-glass UI with custom <strong>TLS SNI</strong> support and secure password saving.
</p>

<p align="center">
  <a href="#-how-it-works">How It Works</a> ·
  <a href="#-macos-vs-windows">Platforms</a> ·
  <a href="#-status-indicator-guide">Status Guide</a> ·
  <a href="#-installation">Installation</a> ·
  <a href="#-build-from-source">Build from Source</a> ·
  <a href="#-faq--troubleshooting">FAQ</a>
</p>

## ⚡ How It Works

<p align="center">
  <img src="assets/tunnel-flow.svg" alt="Animated diagram: Apps -> SOCKS5 Proxy -> Optional TLS SNI Wrap -> SSH Server -> Internet" width="100%" />
</p>

## 🖥️ macOS vs Windows

Both editions share the **same dark liquid-glass design** (animated cyan/emerald/indigo glow orbs, pulsing status dot, glossy input boxes, eye toggle, glowing **Save password** pill, and red glowing **Disconnect** button).

| Feature | macOS (`main.swift`) | Windows (`windows/`) |
| :--- | :--- | :--- |
| **OS Support** | macOS 12.0+ (Apple Silicon `arm64`) | Windows 7 SP1, 8, 8.1, 10, 11 (`.NET Framework 4.7.2`) |
| **UI Framework** | Native Swift + AppKit | Native C# + WPF (same liquid-glass theme) |
| **SSH Engine** | Built-in `/usr/bin/ssh` | Built-in OpenSSH `ssh.exe` (Win10/11) or `plink.exe` (Win7/8) |
| **TLS SNI Wrapper** | Built-in LibreSSL (`openssl s_client`) | Built-in .NET `SslStream` (no `openssl.exe` required!) |
| **System SOCKS5 Proxy** | `networksetup` (`Wi-Fi`) | Registry `Internet Settings` + `wininet.dll` refresh |
| **Password Storage** | macOS Keychain + **Touch ID** | Windows **DPAPI** (`CurrentUser` encryption) |
| **Public IP Check** | `curl --socks5-hostname` | Built-in pure C# SOCKS5 client |

## 🟢 Status Indicator Guide

| Indicator | State | Meaning |
| :---: | :--- | :--- |
| ⚪ Gray | **Not connected** | Idle — ready for your server details. |
| 🟡 Amber (pulsing) | **Connecting...** | Starting SSH tunnel and waiting for the local SOCKS5 port. |
| 🔴 Red | **Connection failed** | Authentication rejected, timeout, or invalid SNI hostname. |
| 🟢 Emerald (pulsing) | **Connected** | Tunnel is active and system SOCKS5 proxy is ON. |

## 🚀 Installation

### macOS
1. Download **`SSH-VPN-Connect-1.0.zip`** from Releases on the [SSH VPN Connect](https://github.com/thejana2010/SSH-VPN-Connect) repository page.
2. Unzip it and drag **SSH VPN Connect.app** into **Applications**.
3. On first launch, right-click **SSH VPN Connect.app** → **Open** → **Open** (or allow it under **System Settings → Privacy & Security**).

### Windows (Windows 7 SP1 → Windows 11)
1. Download **`SSH-VPN-Connect-Windows-1.0.zip`** from **Actions → Build Windows App** (or the latest Release).
2. Unzip and run **`SSHVPNConnect.exe`**.
3. **Windows 7 / 8 / 8.1 notes:**
   - Ensure **.NET Framework 4.7.2** (or newer) is installed.
   - Because Windows 7/8 doesn't include built-in OpenSSH, place **`plink.exe`** (from PuTTY) in the same folder as `SSHVPNConnect.exe` (or add `ssh.exe` to your `PATH`).
   - Windows 10 & 11 work out of the box with built-in OpenSSH and .NET Framework 4.7.2+.

## 🔒 Security & Privacy

<details>
<summary><b>How are passwords and settings stored?</b></summary>

- **macOS:** Saved passwords go directly to the **macOS Keychain** (`com.thejana.sshvpnconnect`, account `user@host:port`) and unlock via **Touch ID** or your Mac password. Non-sensitive config saves to `~/.ssh_vpn_last` (`chmod 600`).
- **Windows:** Saved passwords are encrypted with **Windows DPAPI** (`ProtectedData.Protect`, `CurrentUser` scope) under `%APPDATA%\SSHVPNConnect\creds\`. Non-sensitive config saves to `%APPDATA%\SSHVPNConnect\config.ini`.
- **Input Validation:** Optional SNI hostnames are validated against `^[A-Za-z0-9.-]+$` on both platforms.
</details>

<details>
<summary><b>How does TLS SNI tunneling work?</b></summary>

- **macOS:** Wraps SSH via `/usr/bin/openssl s_client -quiet -no_ign_eof -connect %h:%p -servername <sni>`.
- **Windows:** Starts a local loopback forwarder using .NET's built-in `SslStream.AuthenticateAsClientAsync(sni)`, so no extra `openssl.exe` download is needed even on Windows 7.
</details>

## 🛠️ Build from Source

<details>
<summary><b>Build on macOS</b></summary>

```sh
swiftc -O main.swift -o SSHVPNConnect \
  -framework AppKit \
  -framework QuartzCore \
  -framework LocalAuthentication \
  -framework Security
```
</details>

<details>
<summary><b>Build on Windows (or via GitHub Actions)</b></summary>

This repo includes `.github/workflows/build-windows.yml`, which automatically compiles **`SSHVPNConnect.exe`** on `windows-latest` whenever `windows/` is updated or a `v*` tag is pushed.

To build locally on Windows with MSBuild:

```powershell
msbuild windows/SSHVPNConnect.csproj /p:Configuration=Release /p:Platform=AnyCPU
```
</details>

## ❓ FAQ & Troubleshooting

<details>
<summary><b>macOS says the app cannot be opened or is from an unidentified developer</b></summary>

Right-click **SSH VPN Connect.app** → **Open** → **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**.
</details>

<details>
<summary><b>Windows says "No SSH client found" on Windows 7 or 8</b></summary>

Download `plink.exe` (PuTTY CLI) and place it in the same folder as `SSHVPNConnect.exe`. On Windows 10/11, make sure the built-in **OpenSSH Client** optional feature is enabled.
</details>

<details>
<summary><b>Can I connect using an SSH key instead of a password?</b></summary>

Yes. Leave the **Password** field blank and both apps connect in batch mode using your configured SSH key.
</details>

<p align="center">
  Built with ❤️ by <a href="https://github.com/thejana2010">Thejana Sathsara</a>
</p>
