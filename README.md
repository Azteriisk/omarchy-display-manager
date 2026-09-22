# Omarchy Display Manager (azterisk.display-manager)

An interactive, visual display manager and positioning extension plugin for Omarchy Linux and Hyprland.

![Display Manager](https://raw.githubusercontent.com/Azteriisk/omarchy-display-manager/main/assets/preview.png)

## Features

- **Dynamic Multi-Monitor Discovery**: Automatically detects all connected displays, resolutions, and supported refresh rates directly from Hyprland.
- **Extend vs. Duplicate (Mirror) Modes**: Choose whether each monitor extends the desktop or duplicates another monitor (e.g. on a 3-monitor setup, mirror one screen while extending between the other two).
- **Interactive Drag and Drop Canvas**: Click and freely drag connected displays in real-time to arrange your multi-monitor layout visually.
- **Per-Monitor Rotation & Scaling**: Rotate displays independently (0°, 90°, 180°, 270°) and select fractional or integer scaling presets (1x, 1.25x, 1.5x, 2x).
- **Dynamic Workspace Distribution**: Automatically distributes workspaces 1-10 across active extended displays while properly handling mirrored outputs.
- **Non-Destructive Persistence & Safety Backup**: Writes monitor layouts directly to `~/.config/hypr/monitors.lua` between sentinel markers, preserving existing user configurations, with automatic backup to `monitors.lua.bak`.
- **Complete Control Suite**: Built-in backlight brightness slider, UI text scaling, and instant live preview.

## Installation

### Method 1: Omarchy Plugin Manager (Recommended)
```bash
omarchy plugin add https://github.com/Azteriisk/omarchy-display-manager.git --enable --yes
```

### Method 2: Git Clone and 1-Line Setup
```bash
git clone https://github.com/Azteriisk/omarchy-display-manager.git ~/.config/omarchy/plugins/azterisk.display-manager && ~/.config/omarchy/plugins/azterisk.display-manager/install.sh
```

## Manual Installation

1. Clone or Copy to Plugins Directory:
   ```bash
   mkdir -p ~/.config/omarchy/plugins/
   git clone https://github.com/Azteriisk/omarchy-display-manager.git ~/.config/omarchy/plugins/azterisk.display-manager
   ```

2. Enable in ~/.config/omarchy/shell.json:
   Add or swap "azterisk.display-manager" in the right section of your bar layout:
   ```json
   {
     "version": 1,
     "bar": {
       "layout": {
         "right": [
           { "id": "omarchy.tray" },
           { "id": "omarchy.network" },
           { "id": "omarchy.audio" },
           { "id": "azterisk.display-manager" },
           { "id": "omarchy.power" }
         ]
       }
     }
   }
   ```

3. Restart the Shell:
   ```bash
   omarchy restart shell
   ```

## Uninstallation

```bash
~/.config/omarchy/plugins/azterisk.display-manager/uninstall.sh
```

## Repository Structure

```
azterisk.display-manager/
├── manifest.json   # Plugin manifest specification (schemaVersion: 1)
├── Panel.qml       # Quickshell UI panel, drag and drop canvas, bar widget
├── Model.js        # Coordinate transformations, scale math and smart snapping
├── install.sh      # 1-command installer script
├── uninstall.sh    # Clean uninstaller script
└── README.md       # Documentation and usage guide
```

## Author
Created by Azteriisk for the Omarchy community.
