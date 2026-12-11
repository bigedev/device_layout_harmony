# device_layout_harmony

[English](https://github.com/bigedev/device_layout_harmony/blob/main/README.md) | 简体中文

[`device_layout`](https://github.com/bigedev/device_layout) 的鸿蒙伴生包。从平台侧读取窗口事实——折叠姿态、窗口断点、保留区与显示密度——注入 `DeviceLayoutScope`，纯 Dart 核心库因此不需要任何原生依赖。

## 读取哪些事实

| 事实 | 原生来源 | 说明 |
|---|---|---|
| 折叠姿态 | `display.getFoldStatus()` | 0 unknown、1 expanded、2 folded、3 half-folded，11–23 为双轴组合值 |
| 折叠显示模式 | `display.getFoldDisplayMode()` | 0 unknown、1 full、2 main、3 sub、4 coordination |
| 宽度断点 | 窗口宽度（vp） | 0 xs / 1 sm / 2 md / 3 lg / 4 xl |
| 高度断点 | 窗口高 ÷ 宽 | 0 sm / 1 md / 2 lg |
| 保留区 | `display.getCurrentFoldCreaseRegion()` | 逻辑像素，相对窗口 |
| 显示密度 | `display.densityPixels` | 与 Flutter 的 `devicePixelRatio` 同值 |

所有长度都以 Flutter 逻辑像素过通道：插件内只做一次 px ÷ `densityPixels`，Dart 侧原样使用。

## 安装

```yaml
dependencies:
  device_layout:
    git: https://atomgit.com/eltoro/device_layout.git
  device_layout_harmony:
    git: https://atomgit.com/eltoro/device_layout_harmony.git
```

## 用法

把 `DeviceLayoutHarmonyScope` 放在 `DeviceLayoutScope` 之上，下层继续读 `DeviceLayout.of(context)`：

```dart
DeviceLayoutHarmonyScope(
  child: DeviceLayoutScope(
    config: const DeviceLayoutConfig(platform: PlatformSpecs.harmony),
    child: MaterialApp(home: const HomePage()),
  ),
);
```

折叠姿态与保留区自动进入 `WindowMetrics`：

```dart
final d = DeviceLayout.of(context);
d.metrics.posture;          // WindowPosture.halfOpened / folded / ...
d.metrics.rawPostureCode;   // 原生 FoldStatus 原值
d.metrics.reservedRegions;  // 折痕 / 铰链矩形，逻辑像素

HingeSafeArea(child: content); // 按保留区补 padding，无保留区时零开销
```

断点原值与显示模式从伴生包自己的作用域读取：

```dart
final facts = HarmonyFactsScope.of(context);
facts.widthBreakpoint;   // 0–4
facts.heightBreakpoint;  // 0–2
facts.displayMode;       // 原生 FoldDisplayMode 原值
facts.foldable;          // true / false / null（未读到）
facts.available;         // 通道缺失时为 false
```

不可折叠设备上 `getFoldStatus()` 恒为 0，`posture` 因此按 `foldable` 判定：`false` → `notFoldable`，`null` 且原值 0 才是 `unknown`。

## 通道契约

通道名固定；每个方法与事件的载荷都是一个 `Map`。

| 方法 / 事件 | 方向 | 载荷 |
|---|---|---|
| `getWindowBreakpoint` | Dart → ArkTS | `{widthBp: int, heightBp: int}` |
| `getPosture` | Dart → ArkTS | `{foldable: bool, rawStatus: int, displayMode: int}` |
| `getReservedRegions` | Dart → ArkTS | `[{left, top, width, height}]`，逻辑像素 |
| `onWindowBreakpointChanged` | ArkTS → Dart | `{event: 'windowBreakpoint', widthBp, heightBp}` |
| `onPostureChanged` | ArkTS → Dart | `{event: 'posture', rawStatus, displayMode}` |
| `onDensityChanged` | ArkTS → Dart | `{event: 'density', devicePixelRatio}` |

三个事件共用一条事件通道（`device_layout/metrics/events`），用载荷里的 `event` 字段区分。窗口尺寸变化先做 150ms 防抖，再上报断点。

## 降级

插件缺失、通道关闭、`PlatformException` 或载荷类型不符都不会抛异常，也不会每帧刷日志：

- 姿态回退 `WindowPosture.notFoldable`，`rawPostureCode` 为 null；
- 保留区回退空列表，`HingeSafeArea` 不补任何 padding；
- `HarmonyWindowFacts.available` 表示通道是否真正应答过。

安全区仍取 `MediaQuery.viewPadding`，本包不重复上报。

## 边界

- 断点在插件内按官方默认阈值计算（320 / 600 / 840 / 1440vp，高宽比 0.8 / 1.2）。Flutter 插件拿不到 ArkUI 的 `UIContext`，因此厂商自定义的断点阈值不体现。
- `getCurrentFoldCreaseRegion()` 在部分版本上区域不准（引擎自己也保持禁用）。保留区原样上报，只用于几何避让，不参与栏数判断。
- 不提供连续铰链角度：鸿蒙有 `foldAngleChange`，但双轴设备上的语义还不够稳定，不作为公开能力。

## 示例

`example/` 是最小片段：一个页面读取注入的快照，把鸿蒙侧的事实（通道状态、折叠状态、显示模式、
断点原值、姿态、保留区）和解析出的标准并排打出来。

完整示例在核心包里：`device_layout/example` 以路径依赖引入本包，并用 `DeviceLayoutHarmonyScope`
包裹整个应用。它在三套平台标准之间切换、展示解析结果、用同一棵组件树重排 1 / 2 / 3 栏，并列出宽度
样本。没有插件的平台上，面板显示 `channel unavailable`，页面退回纯 Dart 行为。

## 许可证

MIT，见 [LICENSE](LICENSE)。
