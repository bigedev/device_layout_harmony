# device_layout_harmony_example

`device_layout_harmony` 的最小示例：一个页面读取注入的快照，把鸿蒙侧的事实——通道状态、
折叠状态、显示模式、断点原值、姿态、保留区——和解析出的标准并排打出来。

没有插件的平台（桌面、Web、安卓、iOS）通道报 `unavailable`，原生字段全部退回降级值。

完整示例（宽度样本列表、1 / 2 / 3 栏、派生平台、状态保持）在 `device_layout/example`，
它以路径依赖引入本包。

## 运行

片段不带平台工程，先补一个再跑：

```bash
flutter create --platforms=macos .   # 通道不可用，看到的是降级值
flutter create --platforms=ohos .    # 之后 flutter build hap --debug
```
