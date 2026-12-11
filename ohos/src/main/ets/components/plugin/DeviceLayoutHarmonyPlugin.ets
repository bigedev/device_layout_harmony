import {
  AbilityAware,
  AbilityPluginBinding,
  EventChannel,
  EventSink,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  StreamHandler,
} from '@ohos/flutter_ohos';
import { display, window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const TAG: string = 'DeviceLayoutHarmonyPlugin';
const METHOD_CHANNEL: string = 'device_layout/metrics';
const EVENT_CHANNEL: string = 'device_layout/metrics/events';

/** 窗口尺寸连续变化时先攒 150ms，再上报一次断点。 */
const SIZE_DEBOUNCE_MS: number = 150;

/** 官方宽度断点阈值（vp），对应 WidthBreakpoint 的 xs / sm / md / lg / xl。 */
const WIDTH_BREAKPOINTS: number[] = [320, 600, 840, 1440];

/**
 * 事件流处理器。原生事件只在 Dart 侧真正订阅时才注册，
 * 避免没有页面消费时仍然监听系统回调。
 */
class MetricsStreamHandler implements StreamHandler {
  private owner: DeviceLayoutHarmonyPlugin;

  constructor(owner: DeviceLayoutHarmonyPlugin) {
    this.owner = owner;
  }

  onListen(args: ESObject, events: EventSink): void {
    this.owner.startEvents(events);
  }

  onCancel(args: ESObject): void {
    this.owner.stopEvents();
  }
}

/**
 * 鸿蒙窗口事实插件。
 *
 * 只做「读事实、转单位、上报」，不做任何布局判断：
 * 姿态 / 断点 / 保留区由 Dart 侧的 device_layout 解释。
 *
 * 单位：ArkTS 拿到的窗口尺寸、折痕区域都是 px，这里统一除以
 * `display.densityPixels` 转成逻辑像素（与 vp 数值相同）再上报，
 * Dart 侧原样使用、不再换算。
 */
export default class DeviceLayoutHarmonyPlugin implements
  FlutterPlugin,
  MethodCallHandler,
  AbilityAware {
  private methodChannel: MethodChannel | null = null;
  private eventChannel: EventChannel | null = null;
  private abilityContext: common.UIAbilityContext | null = null;
  private mainWindow: window.Window | null = null;
  private sink: EventSink | null = null;
  private density: number = 0;
  private lastDensity: number = -1;
  private sizeTimer: number = -1;
  private listening: boolean = false;
  private windowListener: ((size: window.Size) => void) | null = null;
  private foldStatusListener: ((status: display.FoldStatus) => void) | null = null;
  private displayModeListener: ((mode: display.FoldDisplayMode) => void) | null = null;
  private displayChangeListener: ((displayId: number) => void) | null = null;

  getUniqueClassName(): string {
    return TAG;
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.methodChannel = new MethodChannel(binding.getBinaryMessenger(), METHOD_CHANNEL);
    this.methodChannel.setMethodCallHandler(this);
    this.eventChannel = new EventChannel(binding.getBinaryMessenger(), EVENT_CHANNEL);
    this.eventChannel.setStreamHandler(new MetricsStreamHandler(this));
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.stopEvents();
    if (this.methodChannel !== null) {
      this.methodChannel.setMethodCallHandler(null);
      this.methodChannel = null;
    }
    this.eventChannel = null;
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    this.detachWindowListener();
    this.mainWindow = null;
    this.abilityContext = binding.getAbility().context as common.UIAbilityContext;
    this.ensureWindow();
  }

  onDetachedFromAbility(): void {
    this.detachWindowListener();
    this.mainWindow = null;
    this.abilityContext = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    // 同步抛异常时必须回结果，否则 Dart 侧 Future 永远挂着。
    try {
      if (call.method === 'getWindowBreakpoint') {
        result.success(this.breakpointPayload());
        return;
      }
      if (call.method === 'getPosture') {
        result.success(this.posturePayload());
        return;
      }
      if (call.method === 'getReservedRegions') {
        result.success(this.reservedRegionsPayload());
        return;
      }
      result.notImplemented();
    } catch (error) {
      const e = error as BusinessError;
      console.error(`${TAG}: 处理 ${call.method} 抛异常 msg=${e.message}`);
      result.error('internal_error', `${call.method} 处理失败：${e.message}`, null);
    }
  }

  startEvents(sink: EventSink): void {
    this.sink = sink;
    this.attachListeners();
  }

  stopEvents(): void {
    this.sink = null;
    this.detachListeners();
  }

  // ---------------------------------------------------------------- 读取快照

  /** 宽度断点 + 高宽比断点。载荷单位：断点枚举原值。 */
  private breakpointPayload(): Map<string, ESObject> {
    const size: window.Size = this.windowSizeVp();
    const payload: Map<string, ESObject> = new Map<string, ESObject>();
    payload.set('widthBp', this.widthBreakpointOf(size.width));
    payload.set('heightBp', this.heightBreakpointOf(size.height, size.width));
    return payload;
  }

  /** 折叠能力、折叠状态原值与折叠显示模式原值。 */
  private posturePayload(): Map<string, ESObject> {
    const payload: Map<string, ESObject> = new Map<string, ESObject>();
    payload.set('foldable', this.isFoldable());
    payload.set('rawStatus', this.foldStatusCode());
    payload.set('displayMode', this.displayModeCode());
    return payload;
  }

  /**
   * 折痕 / 铰链遮挡矩形，逻辑像素。
   *
   * `getCurrentFoldCreaseRegion` 已知有语义问题（区域可能不准、displayId 恒为 0），
   * 引擎自己也因此没有启用它；这里只做「取到就上报、取不到就空数组」，
   * 不用它决定布局，只交给 HingeSafeArea 做几何避让。
   */
  private reservedRegionsPayload(): ESObject[] {
    const regions: ESObject[] = [];
    if (!this.isFoldable()) {
      return regions;
    }
    let crease: display.FoldCreaseRegion;
    try {
      crease = display.getCurrentFoldCreaseRegion();
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 取折痕区域失败 code=${e.code} msg=${e.message}`);
      return regions;
    }
    if (crease === null || crease === undefined) {
      return regions;
    }
    const density: number = this.currentDensity();
    const origin: window.Rect = this.windowOriginPx();
    for (const rect of crease.creaseRects) {
      const width: number = rect.width / density;
      const height: number = rect.height / density;
      if (width <= 0 || height <= 0) {
        continue;
      }
      const item: Map<string, ESObject> = new Map<string, ESObject>();
      item.set('left', Math.max(0, (rect.left - origin.left) / density));
      item.set('top', Math.max(0, (rect.top - origin.top) / density));
      item.set('width', width);
      item.set('height', height);
      regions.push(item);
    }
    return regions;
  }

  // ---------------------------------------------------------------- 单位与判定

  /** 窗口尺寸（vp）。拿不到窗口时退回整屏尺寸，避免分屏下完全没数据。 */
  private windowSizeVp(): window.Size {
    const density: number = this.currentDensity();
    const win: window.Window | null = this.mainWindow;
    if (win !== null) {
      try {
        const rect: window.Rect = win.getWindowProperties().windowRect;
        if (rect.width > 0 && rect.height > 0) {
          return { width: rect.width / density, height: rect.height / density };
        }
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 取窗口尺寸失败 code=${e.code} msg=${e.message}`);
      }
    }
    try {
      const info: display.Display = display.getDefaultDisplaySync();
      return { width: info.width / density, height: info.height / density };
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 取屏幕尺寸失败 code=${e.code} msg=${e.message}`);
      return { width: 0, height: 0 };
    }
  }

  private windowOriginPx(): window.Rect {
    const win: window.Window | null = this.mainWindow;
    if (win !== null) {
      try {
        return win.getWindowProperties().windowRect;
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 取窗口位置失败 code=${e.code} msg=${e.message}`);
      }
    }
    return { left: 0, top: 0, width: 0, height: 0 };
  }

  /**
   * 宽度断点：0 xs / 1 sm / 2 md / 3 lg / 4 xl。
   *
   * 与 ArkUI 的 `UIContext.getWindowWidthBreakpoint()` 同阈值；插件里拿不到
   * ArkUI 的 UIContext，所以按官方默认阈值从窗口宽度计算（厂商自定义阈值不体现）。
   */
  private widthBreakpointOf(widthVp: number): number {
    let breakpoint: number = 0;
    for (let i = 0; i < WIDTH_BREAKPOINTS.length; i++) {
      if (widthVp >= WIDTH_BREAKPOINTS[i]) {
        breakpoint = i + 1;
      }
    }
    return breakpoint;
  }

  /** 高宽比断点：0 sm（<0.8）/ 1 md（0.8–1.2）/ 2 lg（≥1.2）。 */
  private heightBreakpointOf(heightVp: number, widthVp: number): number {
    if (widthVp <= 0) {
      return 0;
    }
    const ratio: number = heightVp / widthVp;
    if (ratio < 0.8) {
      return 0;
    }
    if (ratio < 1.2) {
      return 1;
    }
    return 2;
  }

  private currentDensity(): number {
    try {
      const info: display.Display = display.getDefaultDisplaySync();
      if (info.densityPixels > 0) {
        this.density = info.densityPixels;
      }
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 取显示密度失败 code=${e.code} msg=${e.message}`);
    }
    return this.density > 0 ? this.density : 1;
  }

  private isFoldable(): boolean {
    try {
      return display.isFoldable();
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 查询折叠能力失败 code=${e.code} msg=${e.message}`);
      return false;
    }
  }

  /** 折叠状态原值；与 Dart 侧 postureFromHarmonyStatus 的取值一致。 */
  private foldStatusCode(): number {
    try {
      const status: display.FoldStatus = display.getFoldStatus();
      if (status === display.FoldStatus.FOLD_STATUS_EXPANDED) {
        return 1;
      }
      if (status === display.FoldStatus.FOLD_STATUS_FOLDED) {
        return 2;
      }
      if (status === display.FoldStatus.FOLD_STATUS_HALF_FOLDED) {
        return 3;
      }
      if (status === display.FoldStatus.FOLD_STATUS_EXPANDED_WITH_SECOND_EXPANDED) {
        return 11;
      }
      if (status === display.FoldStatus.FOLD_STATUS_FOLDED_WITH_SECOND_EXPANDED) {
        return 12;
      }
      if (status === display.FoldStatus.FOLD_STATUS_HALF_FOLDED_WITH_SECOND_EXPANDED) {
        return 13;
      }
      if (status === display.FoldStatus.FOLD_STATUS_EXPANDED_WITH_SECOND_HALF_FOLDED) {
        return 21;
      }
      if (status === display.FoldStatus.FOLD_STATUS_FOLDED_WITH_SECOND_HALF_FOLDED) {
        return 22;
      }
      if (status === display.FoldStatus.FOLD_STATUS_HALF_FOLDED_WITH_SECOND_HALF_FOLDED) {
        return 23;
      }
      return 0;
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 取折叠状态失败 code=${e.code} msg=${e.message}`);
      return 0;
    }
  }

  private displayModeCode(): number {
    try {
      const mode: display.FoldDisplayMode = display.getFoldDisplayMode();
      if (mode === display.FoldDisplayMode.FOLD_DISPLAY_MODE_FULL) {
        return 1;
      }
      if (mode === display.FoldDisplayMode.FOLD_DISPLAY_MODE_MAIN) {
        return 2;
      }
      if (mode === display.FoldDisplayMode.FOLD_DISPLAY_MODE_SUB) {
        return 3;
      }
      if (mode === display.FoldDisplayMode.FOLD_DISPLAY_MODE_COORDINATION) {
        return 4;
      }
      return 0;
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 取折叠显示模式失败 code=${e.code} msg=${e.message}`);
      return 0;
    }
  }

  // ---------------------------------------------------------------- 事件

  private attachListeners(): void {
    if (this.listening) {
      return;
    }
    this.listening = true;
    this.lastDensity = this.currentDensity();

    this.foldStatusListener = (status: display.FoldStatus) => {
      this.emitPosture();
    };
    try {
      display.on('foldStatusChange', this.foldStatusListener);
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 监听折叠状态失败 code=${e.code} msg=${e.message}`);
    }

    this.displayModeListener = (mode: display.FoldDisplayMode) => {
      this.emitPosture();
    };
    try {
      display.on('foldDisplayModeChange', this.displayModeListener);
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 监听折叠显示模式失败 code=${e.code} msg=${e.message}`);
    }

    this.displayChangeListener = (displayId: number) => {
      this.emitDensityIfChanged();
    };
    try {
      display.on('change', this.displayChangeListener);
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 监听显示变化失败 code=${e.code} msg=${e.message}`);
    }

    this.ensureWindow();
  }

  private detachListeners(): void {
    if (!this.listening) {
      return;
    }
    this.listening = false;
    if (this.sizeTimer >= 0) {
      clearTimeout(this.sizeTimer);
      this.sizeTimer = -1;
    }
    if (this.foldStatusListener !== null) {
      try {
        display.off('foldStatusChange', this.foldStatusListener);
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 注销折叠状态监听失败 code=${e.code} msg=${e.message}`);
      }
      this.foldStatusListener = null;
    }
    if (this.displayModeListener !== null) {
      try {
        display.off('foldDisplayModeChange', this.displayModeListener);
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 注销折叠显示模式监听失败 code=${e.code} msg=${e.message}`);
      }
      this.displayModeListener = null;
    }
    if (this.displayChangeListener !== null) {
      try {
        display.off('change', this.displayChangeListener);
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 注销显示变化监听失败 code=${e.code} msg=${e.message}`);
      }
      this.displayChangeListener = null;
    }
    this.detachWindowListener();
  }

  private ensureWindow(): void {
    if (this.mainWindow !== null) {
      this.registerWindowListener();
      return;
    }
    const context: common.UIAbilityContext | null = this.abilityContext;
    if (context === null) {
      return;
    }
    window.getLastWindow(context)
      .then((win: window.Window) => {
        this.mainWindow = win;
        this.registerWindowListener();
      })
      .catch((error: BusinessError) => {
        console.warn(`${TAG}: 取窗口失败 code=${error.code} msg=${error.message}`);
      });
  }

  private registerWindowListener(): void {
    if (this.sink === null || this.windowListener !== null || this.mainWindow === null) {
      return;
    }
    this.windowListener = (size: window.Size) => {
      this.scheduleBreakpoint();
    };
    try {
      this.mainWindow.on('windowSizeChange', this.windowListener);
    } catch (error) {
      const e = error as BusinessError;
      console.warn(`${TAG}: 监听窗口尺寸失败 code=${e.code} msg=${e.message}`);
      this.windowListener = null;
    }
  }

  private detachWindowListener(): void {
    const win: window.Window | null = this.mainWindow;
    const listener: ((size: window.Size) => void) | null = this.windowListener;
    if (win !== null && listener !== null) {
      try {
        win.off('windowSizeChange', listener);
      } catch (error) {
        const e = error as BusinessError;
        console.warn(`${TAG}: 注销窗口尺寸监听失败 code=${e.code} msg=${e.message}`);
      }
    }
    this.windowListener = null;
  }

  private scheduleBreakpoint(): void {
    if (this.sizeTimer >= 0) {
      clearTimeout(this.sizeTimer);
    }
    this.sizeTimer = setTimeout(() => {
      this.sizeTimer = -1;
      this.emitBreakpoint();
    }, SIZE_DEBOUNCE_MS);
  }

  private emitBreakpoint(): void {
    const sink: EventSink | null = this.sink;
    if (sink === null) {
      return;
    }
    const payload: Map<string, ESObject> = this.breakpointPayload();
    payload.set('event', 'windowBreakpoint');
    sink.success(payload);
  }

  private emitPosture(): void {
    const sink: EventSink | null = this.sink;
    if (sink === null) {
      return;
    }
    const payload: Map<string, ESObject> = this.posturePayload();
    payload.set('event', 'posture');
    sink.success(payload);
  }

  private emitDensityIfChanged(): void {
    const sink: EventSink | null = this.sink;
    if (sink === null) {
      return;
    }
    const density: number = this.currentDensity();
    if (density === this.lastDensity) {
      return;
    }
    this.lastDensity = density;
    const payload: Map<string, ESObject> = new Map<string, ESObject>();
    payload.set('event', 'density');
    payload.set('devicePixelRatio', density);
    sink.success(payload);
  }
}
