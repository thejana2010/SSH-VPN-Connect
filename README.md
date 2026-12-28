# SSH VPN Connect (macOS)

A lightweight, native macOS utility for creating an SSH dynamic SOCKS5 VPN tunnel with a liquid-glass UI, custom TLS SNI support, and Touch ID / Keychain password saving.

## Features
- **Native macOS Window:** Minimizable to the Dock (`Cmd+M`) with a dark liquid-glass UI and glowing status indicators (Gray = Not connected, Amber = Connecting, Red = Error, Emerald = Connected).
- **Optional TLS SNI:** Leave blank for standard SSH, or enter an SNI hostname to wrap SSH inside TLS via macOS's built-in LibreSSL (`openssl s_client`) for SSH-over-TLS/SSL ports (e.g., `443` / `8443`).
- **Secure Password Saving:** Optional **Save password** toggle stores credentials in the **macOS Keychain** (never plaintext on disk). Unlock saved passwords anytime with **Touch ID** or your Mac password.
- **Show / Hide Password:** Built-in eye icon toggle inside the password field.
- **Automatic SOCKS5 Proxy & IP Check:** Enables/disables the system SOCKS5 proxy on your active network service (`Wi-Fi`) and verifies your public IP.
- **SSH Key Support:** Leave the password field blank to connect with your SSH key (`BatchMode=yes`).

## Installation
1. Download `SSH-VPN-Connect-1.0.zip` from the latest GitHub Release.
2. Unzip it and drag **SSH VPN Connect.app** into your **Applications** folder.
3. Because this app is distributed outside the Mac App Store without Apple notarization, **first launch** requires right-clicking **SSH VPN Connect.app** → **Open** → **Open** (or allowing it under **System Settings → Privacy & Security**).

## Requirements
- macOS 12.0+ (built on Apple Silicon `arm64`)
- Built-in macOS `/usr/bin/ssh`, `/usr/bin/openssl`, and `/usr/sbin/networksetup`
