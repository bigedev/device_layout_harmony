# device_layout_harmony

English | [简体中文](https://github.com/bigedev/device_layout_harmony/blob/main/README.cn.md)

HarmonyOS / OpenHarmony companion for [`device_layout`](https://github.com/bigedev/device_layout). It reads window facts from the platform — fold posture, window breakpoints, reserved regions and display density — and feeds them into `DeviceLayoutScope`, so the pure-Dart core stays free of native dependencies.

## What it reads

| Fact | Native source | Notes |
|---|---|---|
| Fold posture | `display.getFoldStatus()` | 0 unknown, 1 expanded, 2 folded, 3 half-folded, 11–23 dual-axis combinations |
| Fold display mode | `display.getFoldDisplayMode()` | 0 unknown, 1 full, 2 main, 3 sub, 4 coordination |
| Width breakpoint | window width in vp | 0 xs / 1 sm / 2 md / 3 lg / 4 xl |
| Height breakpoint | window height ÷ width | 0 sm / 1 md / 2 lg |
| Reserved regions | `display.getCurrentFoldCreaseRegion()` | Logical pixels, relative to the window |
| Display density | `display.densityPixels` | Same value Flutter reports as `devicePixelRatio` |

Every length crosses the channel in Flutter logical pixels: the plugin divides native px by `densityPixels` once, and the Dart side uses the values as-is.

## Install

```yaml
dependencies:
  device_layout:
    git: https://atomgit.com/eltoro/device_layout.git
  device_layout_harmony:
    git: https://atomgit.com/eltoro/device_layout_harmony.git
```

## Usage

Put `DeviceLayoutHarmonyScope` above `DeviceLayoutScope`; everything below keeps reading `DeviceLayout.of(context)`:

```dart
DeviceLayoutHarmonyScope(
  child: DeviceLayoutScope(
    config: const DeviceLayoutConfig(platform: PlatformSpecs.harmony),
    child: MaterialApp(home: const HomePage()),
  ),
);
```

Fold posture and reserved regions arrive in `WindowMetrics` without extra work:

```dart
final d = DeviceLayout.of(context);
d.metrics.posture;          // WindowPosture.halfOpened / folded / ...
d.metrics.rawPostureCode;   // native FoldStatus value
d.metrics.reservedRegions;  // crease / hinge rectangles, logical pixels

HingeSafeArea(child: content); // pads around reserved regions, zero cost when empty
```

Breakpoint values and the display mode are available from the companion's own scope:

```dart
final facts = HarmonyFactsScope.of(context);
facts.widthBreakpoint;   // 0–4
facts.heightBreakpoint;  // 0–2
facts.displayMode;       // native FoldDisplayMode value
facts.foldable;          // true / false / null (not read)
facts.available;         // false when the channel is missing
```

On a non-foldable device `getFoldStatus()` always reports 0, so `posture` is decided by
`foldable`: `false` → `notFoldable`, and only `null` with a raw 0 stays `unknown`.

## Channel contract

Channel names are fixed; the payload of every method and event is a `Map`.

| Method / event | Direction | Payload |
|---|---|---|
| `getWindowBreakpoint` | Dart → ArkTS | `{widthBp: int, heightBp: int}` |
| `getPosture` | Dart → ArkTS | `{foldable: bool, rawStatus: int, displayMode: int}` |
| `getReservedRegions` | Dart → ArkTS | `[{left, top, width, height}]`, logical pixels |
| `onWindowBreakpointChanged` | ArkTS → Dart | `{event: 'windowBreakpoint', widthBp, heightBp}` |
| `onPostureChanged` | ArkTS → Dart | `{event: 'posture', rawStatus, displayMode}` |
| `onDensityChanged` | ArkTS → Dart | `{event: 'density', devicePixelRatio}` |

The three events share one event channel (`device_layout/metrics/events`) and are separated by the `event` field. Window resizes are debounced by 150 ms before a breakpoint event is sent.

## Degradation

A missing plugin, a closed channel, a `PlatformException` or a payload of the wrong type never throws and never logs per frame:

- posture falls back to `WindowPosture.notFoldable`, `rawPostureCode` to null;
- reserved regions fall back to an empty list, so `HingeSafeArea` adds no padding;
- `HarmonyWindowFacts.available` reports whether the channel answered at all.

Safe-area insets keep coming from `MediaQuery.viewPadding`; the package does not duplicate them.

## Limits

- Breakpoints are computed inside the plugin from the official default thresholds (320 / 600 / 840 / 1440vp and aspect 0.8 / 1.2). A Flutter plugin has no ArkUI `UIContext`, so vendor-customized breakpoint thresholds are not reflected.
- `getCurrentFoldCreaseRegion()` is documented as inaccurate on some builds (the engine itself keeps it disabled). Regions are reported as-is and used only for geometry avoidance, never to choose a layout.
- Continuous hinge angle is not provided: HarmonyOS exposes `foldAngleChange`, but its semantics across dual-axis devices are not stable enough to publish.

## Example

`example/` is a minimal snippet: one page reads the injected snapshot and prints the HarmonyOS
facts (channel state, fold status, display mode, raw breakpoints, posture, reserved regions) next
to the resolved standard.

The full demo lives in the core package: `device_layout/example` depends on this package by path
and wraps the app in `DeviceLayoutHarmonyScope`. It switches between the three platform standards,
shows the resolved facts, rebuilds 1 / 2 / 3 panes from the same widget tree and lists sample
widths. On a device without the plugin the panel reports `channel unavailable` and the page falls
back to pure-Dart behaviour.

## License

MIT — see [LICENSE](LICENSE).
