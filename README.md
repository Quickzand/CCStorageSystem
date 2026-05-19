# CCStorageSystem

A ComputerCraft storage system for Minecraft modpacks, inspired by ME Systems. Store items in Sophisticated Storage chests, request them directly to your inventory, and manage everything from a sleek terminal UI — or remotely from a pocket computer.

---

## Features

- **ME-style terminal UI** — search, sort by name/count/recently added, right-aligned counts
- **Click to request** — popup dialog with stack shortcut or custom quantity
- **Deposit tab** — view your player inventory and deposit items back into storage
- **Pocket computer support** — full Storage + Deposit tabs on a pocket computer via rednet
- **Auto-updating** — computers pull the latest code from the server on every reboot
- **Self-hosted** — runs as a Docker container, served over HTTP

---

## Requirements

### Minecraft mods
- [CC: Tweaked](https://modrinth.com/mod/cc-tweaked) — ComputerCraft
- [Sophisticated Storage](https://modrinth.com/mod/sophisticated-storage) — storage chests
- [Advanced Peripherals](https://modrinth.com/mod/advanced-peripherals) — Inventory Manager (for player inventory interaction)

### Server
- Docker + Docker Compose

---

## Setup

### 1. Configure and run the server

```bash
cp .env.example .env
# Edit .env — set CLIENT_SERVER_URL to your public IP/hostname, e.g.:
# CLIENT_SERVER_URL=http://1.2.3.4:5051
docker compose up -d
```

### 2. In-game: main storage computer

Place an Advanced Computer next to your storage chests. Attach:
- **Sophisticated Storage chests** (e.g. on the `left` side)
- **An output chest** (e.g. `top`) — buffer between storage and the Inventory Manager
- **An Inventory Manager** (Advanced Peripherals) — delivers items to the player
- **A wireless/ender modem** — for pocket computer communication

Bootstrap the computer (run once in the CC shell):
```
wget http://<your-server>:5051/startup.lua startup.lua
reboot
```

On first boot it will download all files, create `storage.cfg`, and launch the Storage + Deposit tabs.

Edit `storage.cfg` to match your peripheral names:
```json
{
  "storageChests":  ["left"],
  "outputChest":    "top",
  "invManager":     "inventory_manager_0",
  "invManagerDir":  "right"
}
```

### 3. In-game: pocket computer (optional)

Equip a pocket computer with a wireless/ender modem. Bootstrap it:
```
wget http://<your-server>:5051/startup-pocket.lua startup.lua
reboot
```

This launches three tabs: **Map** (CCMinimap), **Storage**, and **Deposit**.

> **Note:** The pocket startup also pulls files from a CCMinimap server. If you don't use CCMinimap, remove those sync lines from `startup-pocket.lua`.

---

## Environment variables

| Variable | Default | Description |
|---|---|---|
| `HOST_PORT` | `5051` | Port exposed on the host |
| `CLIENT_SERVER_URL` | `http://localhost:5051` | URL baked into Lua files at serve time |
| `CLIENT_COMPUTER_NAME` | _(empty)_ | Optional computer name substituted into Lua |

---

## Project structure

```
CCStorageSystem/
├── computercraft/
│   ├── startup.lua          # Main computer bootloader + auto-updater
│   ├── startup-pocket.lua   # Pocket computer bootloader
│   ├── main.lua             # Storage computer entry point (UI + rednet server)
│   ├── ui.lua               # Storage terminal UI
│   ├── deposit.lua          # Deposit terminal UI
│   ├── storage.lua          # Storage engine (index, request, consolidate)
│   ├── pocket.lua           # Pocket storage tab
│   ├── pocket-deposit.lua   # Pocket deposit tab
│   └── cfgutil.lua          # JSON config utilities
├── server/
│   ├── app.py               # Flask server — serves Lua files with URL substitution
│   └── requirements.txt
├── Dockerfile
├── docker-compose.yaml
└── .env.example
```

---

## How it works

1. **Storage engine** (`storage.lua`) scans configured chests, builds an in-memory index of all items with display names and timestamps. Names are cached to `namecache.json` so `getItemDetail()` is only called once per new item type.
2. **Terminal UI** (`ui.lua` / `deposit.lua`) renders directly to the CC terminal — single header row with search + sort buttons, items fill the rest of the screen.
3. **Rednet server** (`main.lua`) runs in parallel with the UI, handling `list`, `request`, `listplayer`, `deposititem`, and `depositall` commands from pocket computers.
4. **Pocket UIs** send rednet commands to the main computer and render the responses — identical look and feel to the terminal UI.
5. **Auto-updater** — on every reboot each computer fetches its files from the Flask server and reboots if anything changed.
