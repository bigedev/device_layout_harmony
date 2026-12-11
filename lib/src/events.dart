/// 原生推送事件。名称与通道契约一一对应（`onWindowBreakpointChanged` 等）。
sealed class HarmonyMetricsEvent {
  const HarmonyMetricsEvent();
}

/// `onWindowBreakpointChanged`：窗口尺寸变化后 150ms 防抖上报。
class HarmonyBreakpointEvent extends HarmonyMetricsEvent {
  const HarmonyBreakpointEvent({
    this.widthBreakpoint,
    this.heightBreakpoint,
  });

  /// 宽度断点原值 0–4；缺省表示原生没给出。
  final int? widthBreakpoint;

  /// 高宽比断点原值 0–2。
  final int? heightBreakpoint;

  @override
  String toString() =>
      'HarmonyBreakpointEvent(widthBp: $widthBreakpoint, heightBp: $heightBreakpoint)';
}

/// `onPostureChanged`：折叠状态或折叠显示模式变化。
class HarmonyPostureEvent extends HarmonyMetricsEvent {
  const HarmonyPostureEvent({this.foldStatus, this.displayMode});

  final int? foldStatus;
  final int? displayMode;

  @override
  String toString() =>
      'HarmonyPostureEvent(foldStatus: $foldStatus, displayMode: $displayMode)';
}

/// `onDensityChanged`：显示密度变化（显示缩放跨档时逻辑宽度随之改变）。
class HarmonyDensityEvent extends HarmonyMetricsEvent {
  const HarmonyDensityEvent(this.devicePixelRatio);

  final double devicePixelRatio;

  @override
  String toString() => 'HarmonyDensityEvent(devicePixelRatio: $devicePixelRatio)';
}
