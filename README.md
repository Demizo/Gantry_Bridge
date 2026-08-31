<p align="center">
<img width="200" src="https://github.com/Demizo/Gantry_Bridge/blob/main/assets/logo.png" alt="Gantry Logo">
</p>
<h1 align="center">Gantry Bridge</h1>

Gantry Bridge is an example cross-platform app for interfacing with [Gantry](https://demizo.github.io/Gantry/) applications. The `packages` directory contains reusable Dart packages for interacting with the Stow.

<p align="center">
<img width="800" src="https://github.com/Demizo/Gantry_Bridge/blob/main/assets/screenshot_0.png" alt="Gantry Stow Viewer">
</p>

## Features

- View and edit and application's Stow
- Connect over serial or BLE
- Connect to multiple devices at once

## Usage

1. Build the sample app from [Gantry](https://github.com/Demizo/Gantry) and flash it on a device.
1. Use Gantry Bridge to connect over BLE and/or UART to view and edit the Stow.

## Setup

### Prerequisites

- [Nix](https://nixos.org/download) with flakes enabled
- If you prefer not to use Nix, you can manually install the Flutter toolchain.

### Enter the development shell

```sh
nix develop
```

> Alternatively, with `direnv` installed, run `direnv allow` to automatically enabled the environment when entering the project folder.

Run the application with `flutter run`, or build it for your platform (e.g. `flutter build apk`).

## Packaging

### Nix

```sh
nix build .#default
./result/bin/gantry_bridge
```

### Flatpak

```sh
nix develop
./packaging/flatpak/build.sh
flatpak install --user ./GantryBridge.flatpak
flatpak run com.gantry.GantryBridge
```

### AppImage

```sh
nix develop
./packaging/appimage/build.sh
./GantryBridge-x86_64.AppImage
```

## License

Gantry Bridge is licensed under the Apache 2.0 license, see the ``LICENSE`` file for the full license text.
