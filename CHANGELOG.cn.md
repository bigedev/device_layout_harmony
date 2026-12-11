# 变更日志

**English** | [简体中文](https://github.com/bigedev/device_layout_harmony/blob/main/CHANGELOG.cn.md)

## 0.1.0 - 2026-12-11

首次发布。

- `DeviceLayoutHarmonyScope` 把鸿蒙的折叠姿态、折叠显示模式、窗口断点、保留区与显示密度
  注入 `DeviceLayoutScope`。
- `HarmonyMetricsChannel` 暴露原始通道：一次快照读取 + 一条带防抖的事件流。
- 通道缺失或系统调用失败时静默降级：姿态回退 `notFoldable`、保留区回空列表，不抛异常、不刷屏。
- `HarmonyWindowFacts.foldable` 改为三态（`true` / `false` / `null`）：不可折叠设备上折叠状态原值恒为 0，据此把 `posture` 判定为 `notFoldable`，而不是 `unknown`。
