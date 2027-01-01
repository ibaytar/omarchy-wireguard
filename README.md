# omarchy-wireguard

A lightweight [Omarchy](https://omarchy.org/) shell bar widget for managing **WireGuard** VPN connections through **NetworkManager (`nmcli`)** — no `sudo` needed when toggling tunnels.

![omarchy-wireguard screenshot](assets/preview.png)

## Features

- Native vector **WireGuard dragon logo** (`QtQuick.Shapes` `CurveRenderer`) that follows your active Omarchy theme
  - Bright when at least one tunnel is connected
  - Dimmed when disconnected
- Popup card listing all WireGuard connections managed by NetworkManager in a **stable alphabetical order** (toggling a profile won't jump it around)
- One-click connect / disconnect per profile, with interface name and IPv4 address for active tunnels
- Supports **multiple simultaneous WireGuard tunnels** (e.g. a split-tunnel server VPN alongside a full-tunnel VPN)
- **Disconnect all** button when more than one tunnel is active
- Empty-state card with a one-click copyable `nmcli connection import` command
- Safe command execution (direct argv arrays, UUID validation, plain-text rendering, sanitized tooltips)
- Live translations: English (`en`) and Turkish (`tr`)

## Requirements

- [Omarchy](https://omarchy.org/) shell (Quickshell)
- `NetworkManager` (`nmcli`)
- `wireguard-tools` (optional, for `wg` diagnostics) and `systemd-resolvconf` (if your configs specify `DNS = ...`)
- `wl-copy` (optional, for the copy button in the empty state)

## Install

```bash
omarchy plugin add https://github.com/ibaytar/omarchy-wireguard --enable
```

To place it next to Tailscale in the right section of the bar:

```bash
omarchy bar move ibaytar.wireguard --section right --after omarchy.tailscale
```

To update later:

```bash
omarchy plugin update ibaytar.wireguard
```

## Importing a WireGuard `.conf` file

Import your `.conf` file into NetworkManager once so you can toggle it from the bar without `sudo`:

```bash
nmcli connection import type wireguard file /path/to/wg0.conf
```

*(Optional)* Prevent automatic connection at boot:

```bash
nmcli connection modify <profile-name> connection.autoconnect no
```

## Usage

- **Left click:** Open the popup card to view and toggle WireGuard profiles
- **Right click:** Quick toggle (disconnects an active tunnel, or connects the last-active / first profile)
- **Middle click:** Refresh connection status

## Security Notes

- No private keys, IP addresses, endpoints, or connection profiles are stored in this plugin.
- All profiles are read dynamically from NetworkManager via `nmcli`.
- Profile names and UUIDs are never interpolated into shell strings; `nmcli` is invoked with argument arrays after UUID format validation.

## License

[MIT](LICENSE)
