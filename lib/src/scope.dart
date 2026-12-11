import 'dart:async';

import 'package:device_layout/device_layout.dart';
import 'package:flutter/widgets.dart';

import 'channel.dart';
import 'events.dart';
import 'harmony_facts.dart';

/// 把鸿蒙原生窗口事实注入 [DeviceLayoutScope]。
///
/// 放在 [DeviceLayoutScope] 之上：
///
/// ```dart
/// DeviceLayoutHarmonyScope(
///   child: DeviceLayoutScope(
///     config: const DeviceLayoutConfig(platform: PlatformSpecs.harmony),
///     child: MaterialApp(...),
///   ),
/// );
/// ```
///
/// 通道不可用时原样透传 child：姿态 `notFoldable`、保留区为空，与纯 Dart 行为一致。
class DeviceLayoutHarmonyScope extends StatefulWidget {
  const DeviceLayoutHarmonyScope({
    required this.child,
    this.channel,
    this.onFactsChanged,
    super.key,
  });

  final Widget child;

  /// 替换通道客户端（测试或自定义通道用）；null = 默认通道。
  final HarmonyMetricsChannel? channel;

  /// 每次快照更新后回调，便于埋点或把断点原值展示出来。
  final ValueChanged<HarmonyWindowFacts>? onFactsChanged;

  @override
  State<DeviceLayoutHarmonyScope> createState() =>
      _DeviceLayoutHarmonyScopeState();
}

class _DeviceLayoutHarmonyScopeState extends State<DeviceLayoutHarmonyScope> {
  late final HarmonyMetricsChannel _channel =
      widget.channel ?? HarmonyMetricsChannel();
  HarmonyWindowFacts _facts = HarmonyWindowFacts.unavailable;
  StreamSubscription<HarmonyMetricsEvent>? _subscription;

  /// 事件比首次读取更「新」时，丢弃读取结果，避免旧快照覆盖新事件。
  bool _sawEvent = false;

  @override
  void initState() {
    super.initState();
    _subscription = _channel.events.listen(_onEvent);
    _readOnce();
  }

  Future<void> _readOnce() async {
    final facts = await _channel.read();
    if (!mounted || _sawEvent) return;
    _update(facts);
  }

  void _onEvent(HarmonyMetricsEvent event) {
    if (!mounted) return;
    _sawEvent = true;
    _update(_apply(_facts, event));
  }

  void _update(HarmonyWindowFacts facts) {
    if (facts == _facts) return;
    setState(() => _facts = facts);
    widget.onFactsChanged?.call(facts);
  }

  static HarmonyWindowFacts _apply(
    HarmonyWindowFacts facts,
    HarmonyMetricsEvent event,
  ) {
    switch (event) {
      case HarmonyBreakpointEvent():
        return facts.copyWith(
          widthBreakpoint: event.widthBreakpoint,
          heightBreakpoint: event.heightBreakpoint,
          available: true,
        );
      case HarmonyPostureEvent():
        return facts.copyWith(
          foldStatus: event.foldStatus,
          displayMode: event.displayMode,
          available: true,
        );
      case HarmonyDensityEvent():
        return facts.copyWith(
          devicePixelRatio: event.devicePixelRatio,
          available: true,
        );
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final facts = _facts;
    return HarmonyFactsScope(
      facts: facts,
      child: DeviceLayoutNativeFacts(
        posture: facts.posture,
        rawPostureCode: facts.foldStatus,
        reservedRegions: facts.reservedRegions,
        child: widget.child,
      ),
    );
  }
}

/// 向下暴露完整的 [HarmonyWindowFacts]（核心库只消费姿态与保留区，
/// 断点原值与显示模式在这里读取）。
class HarmonyFactsScope extends InheritedWidget {
  const HarmonyFactsScope({
    required this.facts,
    required super.child,
    super.key,
  });

  final HarmonyWindowFacts facts;

  /// 读取并订阅变化；上方没有 [DeviceLayoutHarmonyScope] 时返回 null。
  static HarmonyWindowFacts? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<HarmonyFactsScope>()
      ?.facts;

  /// 读取并订阅变化；没有伴生包时返回全降级快照。
  static HarmonyWindowFacts of(BuildContext context) =>
      maybeOf(context) ?? HarmonyWindowFacts.unavailable;

  @override
  bool updateShouldNotify(HarmonyFactsScope old) => old.facts != facts;
}
