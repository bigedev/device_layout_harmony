# Changelog

[简体中文](https://github.com/bigedev/device_layout_harmony/blob/main/CHANGELOG.cn.md) | **English**

## 0.1.0 - 2026-12-11

First release.

- `DeviceLayoutHarmonyScope` feeds HarmonyOS / OpenHarmony fold posture, fold display mode,
  window breakpoints, reserved regions and display density into `DeviceLayoutScope`.
- `HarmonyMetricsChannel` exposes the raw channel: one snapshot read plus a debounced event stream.
- Degrades silently when the channel is missing or a system call fails: posture falls back to
  `notFoldable` and reserved regions to an empty list, with no exceptions and no log flood.
- `HarmonyWindowFacts.foldable` is now tri-state (`true` / `false` / `null`): a non-foldable
  device always reports a raw fold status of 0, so `posture` resolves to `notFoldable` instead
  of `unknown`.
