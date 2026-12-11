/// HarmonyOS / OpenHarmony window facts for `device_layout`.
///
/// 把原生侧读到的折叠姿态、窗口断点、保留区与显示密度交给核心库；通道不可用时
/// 一切字段降级，核心库行为与纯 Dart 一致。
library;

export 'src/channel.dart';
export 'src/events.dart';
export 'src/harmony_facts.dart';
export 'src/scope.dart';
