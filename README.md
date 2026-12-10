# Touch-Viz

Displays visual indicators for touch interactions on iOS.

## Compatibility

- iOS 15.0–26.0.1
- Legacy (rootful), rootless, and roothide jailbreaks

## Build

Requires Xcode 16 and Theos.

```sh
# Legacy (rootful)
source devkit/env.sh
make clean package FINALPACKAGE=1

# Rootless
source devkit/rootless.sh
make clean package FINALPACKAGE=1

# RootHide
source devkit/roothide.sh
make clean package FINALPACKAGE=1
```

The scripts assume `$HOME/theos` and `$HOME/theos-roothide`. Export `THEOS` after sourcing to use another checkout.

## Simulator

Requires [simject](https://github.com/Lessica/simject) and its PreferenceLoader in `/opt/simject`.

```sh
source devkit/simulator.sh
make sim-install                 # build and publish to .simulator/current
devkit/sim-restart.sh <UDID>     # load it into one booted simulator and restart its SpringBoard
```

`sim-install` needs no booted simulator and no sudo once `/opt/simject` is writable; it only links the settings pane there. `sim-restart.sh` loads the tweak into the simulator it is given and into no other. Settings live in the `com.82flex.touchviz` domain of that simulator.

## Credits

- @LeoNatan: [LNTouchVisualizer](https://github.com/LeoNatan/LNTouchVisualizer) (MIT)
- Ivan Izyumkin: [MCEmojiPicker](https://github.com/izyumkin/MCEmojiPicker) (MIT)
