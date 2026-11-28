# BoseControl

### Bose noise control, one click away.

A lightweight macOS menu bar companion for **Bose QuietComfort Headphones (2023)**.
Switch noise-control modes, see which mode is active, and check battery level
from one compact panel.

<p align="center">
  <img src="assets/bosecontrol-popover.png" alt="BoseControl panel showing the Quiet, Aware, Commute, and Home modes" width="480">
</p>

## What it does

- Switch between **Quiet**, **Aware**, **Commute**, and **Home** noise-control modes.
- Read the mode already active on the headphones when BoseControl connects.
- Check the headphone battery level.
- Show a distinct icon for each mode in the popover.

BoseControl only opens its control channel when the headphones are already
connected to your Mac. It does not force a Bluetooth connection or take the
headphones away from another device.

## Get started

### Requirements

- macOS 13 or later
- Swift compiler and Apple frameworks from the Xcode Command Line Tools
- Bose QuietComfort Headphones (2023), paired with and connected to your Mac

### Build and run

1. Build the device probe and find the headphones' Bluetooth address:

   ```sh
   swiftc -O bmapprobe.swift -o bmapprobe -framework IOBluetooth
   ./bmapprobe list
   ```

2. Set `deviceAddress` near the top of `BoseControl.swift` to that address,
   using hyphens between the address pairs.
3. Build and open the app:

   ```sh
   ./build.sh
   open BoseControl.app
   ```

On first launch, macOS may ask you to allow Bluetooth access. The build uses
ad-hoc code signing and does not create a notarized installer.

## BMAP probe

`bmapprobe.swift` is a command-line utility for inspecting paired devices and
exploring the Bose BMAP RFCOMM service.

```sh
./bmapprobe services <address>       # Inspect Bluetooth services
./bmapprobe probe <address> [channel] # Find a BMAP RFCOMM channel
./bmapprobe watch <address> <channel> # Watch reported state changes
```

The probe also provides `send` and `sweep` commands. They send protocol
requests to the headphones; use them only if you understand the data being
sent.

## Notes

- Other Bose models may use different services or protocol behavior.
- `build.sh` recreates `BoseControl.app`; the generated app and probe binary
  are excluded from version control.
- Bluetooth protocol details were determined experimentally and may vary by
  firmware version.
