<p align="center">
  <img src="assets/banner.svg" alt="SSH VPN Connect for macOS — Liquid-glass SSH SOCKS5 tunnel with TLS SNI and Touch ID" width="100%" />
</p>

<p align="center">
  <code>v1.0</code> · <code>macOS 12.0+</code> · <code>Apple Silicon arm64</code> · <code>TLS SNI (LibreSSL)</code> · <code>Touch ID &amp; Keychain</code>
</p>

<p align="center">
  A lightweight, native macOS utility for creating an encrypted <strong>SSH dynamic SOCKS5 VPN tunnel</strong> — wrapped in a dark liquid-glass UI with custom <strong>TLS SNI</strong> support and <strong>Touch ID / Keychain</strong> password saving.
</p>

<p align="center">
  <a href="#-how-it-works">How It Works</a> ·
  <a href="#-features">Features</a> ·
  <a href="#-status-indicator-guide">Status Guide</a> ·
  <a href="#-installation">Installation</a> ·
  <a href="#-build-from-source">Build from Source</a> ·
  <a href="#-faq--troubleshooting">FAQ</a>
</p>

## ⚡ How It Works

<p align="center">
  <img src="assets/tunnel-flow.svg" alt="Animated diagram: Mac Apps -> SOCKS5 Proxy -> Optional TLS SNI Wrap -> SSH Server -> Internet" width="100%" />
</p>

## ✨ Features

| Feature | What It Does |
| :--- | :--- |
| **Liquid-Glass Native UI** | Built with pure Swift & AppKit — minimizable to the Dock (`Cmd+M`) with animated glow orbs and smooth transitions. |
| **Optional TLS SNI** | Leave blank for standard SSH, or enter an SNI hostname to wrap SSH inside TLS via macOS's built-in LibreSSL (`openssl s_client`) for ports like `443` or `8443`. |
| **Keychain + Touch ID** | Toggle **Save password** to store credentials in the **macOS Keychain** (never plaintext on disk). Unlock saved passwords with **Touch ID** or your Mac password. |
| **Show / Hide Password** | Built-in eye icon (`eye` / `eye.slash`) right inside the password field. |
| **Auto SOCKS5 & IP Check** | Automatically toggles the system SOCKS5 proxy on your active network service (`Wi-Fi`) and verifies your public IP. |
| **SSH Key Ready** | Leave the password field blank to connect with your SSH key (`BatchMode=yes`). |

## 🟢 Status Indicator Guide

| Indicator | State | Meaning |
| :---: | :--- | :--- |
| ⚪ Gray | **Not connected** | Idle — ready for your server details. |
| 🟡 Amber (pulsing) | **Connecting...** | Starting SSH tunnel and waiting for the local SOCKS5 port. |
| 🔴 Red | **Connection failed** | Authentication rejected, timeout, or invalid SNI hostname. |
| 🟢 Emerald (pulsing) | **Connected** | Tunnel is active and system SOCKS5 proxy is ON. |

## 🚀 Installation

1. Download **`SSH-VPN-Connect-1.0.zip`** from the latest Release on the [SSH VPN Connect](https://github.com/thejana2010/SSH-VPN-Connect) repository page.
2. Unzip it and drag **SSH VPN Connect.app** into your **Applications** folder.
3. Because this app is distributed outside the Mac App Store without Apple notarization, **first launch** requires right-clicking **SSH VPN Connect.app** → **Open** → **Open** (or allowing it under **System Settings → Privacy & Security**).

## 🔒 Security & Privacy

<details>
<summary><b>How are passwords and settings stored?</b></summary>

- **Passwords:** Never written to disk in plaintext. When you enable **Save password**, credentials are saved directly to the **macOS Keychain** under service `com.thejana.sshvpnconnect` (account `user@host:port`) and only unlocked via **Touch ID** or your Mac password (`LAContext` `.deviceOwnerAuthentication`).
- **Last Connection Config:** Non-sensitive fields (`HOST`, `PORT`, `USER`, `SOCKS`, `SNI`) are saved to `~/.ssh_vpn_last` with strict `chmod 600` permissions.
- **Input Validation:** Optional SNI hostnames are validated against `^[A-Za-z0-9.-]+$` before being passed to `openssl s_client`.
</details>

<details>
<summary><b>How does TLS SNI tunneling work?</b></summary>

When you fill in the optional **SNI** field, the app passes this `ProxyCommand` to macOS's built-in `/usr/bin/ssh`:

```sh
/usr/bin/openssl s_client -quiet -no_ign_eof -connect %h:%p -servername <your-sni>
```

Leave the SNI field blank for standard direct SSH connections (e.g., port `22`).
</details>

## 🛠️ Build from Source

<details>
<summary><b>Compile <code>main.swift</code> locally on your Mac</b></summary>

No Xcode project required — just Apple's Command Line Tools:

```sh
swiftc -O main.swift -o SSHVPNConnect \
  -framework AppKit \
  -framework QuartzCore \
  -framework LocalAuthentication \
  -framework Security
```
</details>

## ❓ FAQ & Troubleshooting

<details>
<summary><b>macOS says the app cannot be opened or is from an unidentified developer</b></summary>

Right-click **SSH VPN Connect.app** → **Open** → **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**.
</details>

<details>
<summary><b>Can I connect using an SSH key instead of a password?</b></summary>

Yes. Leave the **Password** field blank and the app connects with `BatchMode=yes` using your configured SSH key (`~/.ssh/`).
</details>

<details>
<summary><b>What does this app require?</b></summary>

- **macOS 12.0+** (compiled on Apple Silicon `arm64`)
- Built-in macOS `/usr/bin/ssh`, `/usr/bin/openssl`, and `/usr/sbin/networksetup`
</details>

<p align="center">
  Built with ❤️ by <a href="https://github.com/thejana2010">Thejana Sathsara</a>
</p>
