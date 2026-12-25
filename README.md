# ESCA Settings

Every setting of the DX-U2100 in one place (design board 2): an overview of
the categories with a line from each service, then each page beside a rail.

| Page | From |
|---|---|
| Network | the four Ethernet ports, their address and use (`Settings1.Ethernet` `ListLinks`, `SetLinkConfig`, `ConfirmIpConfig`); the LTE modem (`Settings1.Modem`) |
| Bluetooth & BLE | the adapter (`Settings1.Bluetooth`), paired and nearby BLE sensors, pairing and the phone setup (`Ble1`) |
| Cloud & updates | registration and connection (`Cloud1`), update history (`Log1`, kind `update`) |
| Power & thermal | readings and 24 h history (`Health1`), the level (`Guard1`), the power mode (`Power1`) |
| Log | the event log, filtered, exported to USB (`Log1`) |
| AI & models | models and where they run (`Inference1`), other boards (`Capability1`), the AI server (`AiServer1`) |
| Android | state, memory and apps (`Android1`), its preferences |
| System | time (`Settings1.System`), theme and brightness preferences, about, restart (`Power1`) |

Settings keeps no state of its own: each page is the services' answer and
reloads when they signal a change. Another application can open a page:
esca-appmanagerd passes `--page=logs` (network, bluetooth, cloud, power,
logs, ai, android, system).

A changed address must be confirmed (Keep) within a minute or esca-settingsd
puts the old one back, so a mistake cannot cut the board off the network.

## Layout

    lib/backend.dart          the services, behind an interface
    lib/settings_screen.dart  overview and rail
    lib/pages/                one file per group of pages
    lib/kit/                  the shared ESCA look, copied from ESCA Home

## Building and testing on the development host

    flutter pub get
    flutter analyze
    flutter test

`ESCA_BUS=session` runs it on the session bus, `ESCA_THEME=light` in the
light theme. `test_screenshots/` renders every page in both themes.

The Raspberry Pi 4 version (Wi-Fi, Ethernet, Bluetooth pages) stays on the
`flutter` branch.
