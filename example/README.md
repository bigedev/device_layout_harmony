# device_layout_harmony_example

Minimal demo for `device_layout_harmony`: one page reads the injected snapshot and prints the
HarmonyOS facts — channel state, fold status, display mode, raw breakpoints, posture, reserved
regions — next to the resolved standard.

Without the plugin (desktop, web, Android, iOS) the channel reports `unavailable` and every
native field falls back to its degraded value.

The full demo — sample widths, 1 / 2 / 3 panes, derived platforms, state preservation — lives in
`device_layout/example`, which depends on this package by path.

## Run

The snippet ships without platform folders, so add the one you want first:

```bash
flutter create --platforms=macos .   # channel unavailable, degraded values
flutter create --platforms=ohos .    # then: flutter build hap --debug
```
