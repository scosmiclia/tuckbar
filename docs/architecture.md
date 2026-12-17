# 架构与边界

## 当前实现

一个 HTML 文件包含语义化控件、样式、合成数据和交互逻辑。直接在浏览器中打开。没有打包、服务端或远程资源。只有在第二个原型出现真实重复时才考虑共享代码。

| 数据 | 唯一来源 | 写入边界 |
| --- | --- | --- |
| 分组与组内顺序 | 已校验的本地布局，首次使用默认样例 | 拖放或键盘移动完成后保存。取消不写入，存储不可用时提示仅本次有效 |
| 运行项与当前焦点 | 本页中的模拟会话 | 启动、切换和关闭更新同一份列表。刷新后重置会话 |
| 菜单与浮层 | 当前展开的入口 | 同时只开一个，关闭时恢复焦点 |
| 状态摘要 | 从会话和布局直接计算 | 不单独保存计数 |

样式选择只存于当前页面。打开对比页时记录当前组合和明暗外观，试用时应用选择，取消时恢复。可选的本机图标脚本只给同一份 HTML 填入图标和显示名称，沿用原有应用 ID、排序与交互逻辑。浏览器不扫描本机应用。

一次交互只更新一次事实来源，界面据此刷新。布局加载失败时使用示例并解释原因。不要把浏览器状态当成真实系统配置。

## 原生阶段的约束

仅在开始原生实现时引入 SwiftUI 和 AppKit。一个进程即可。系统报告应用生命周期，启动器只保存用户的分组偏好。系统未确认启动时不显示成功。视图不轮询进程、不读取其他应用的内部数据库。

优先使用公开接口。保留系统菜单、控制中心与隐私指示器。可选能力在使用时请求最小权限，拒绝后提供清晰的降级路径。若将来提供自动隐藏系统 Dock 的功能，先记录旧值，显式启用，支持撤回，避免覆盖用户后续修改。

## 参考与取舍

- [Stats](https://github.com/exelban/stats) 说明了不同采集模块的能耗差异。先按需读取，面板关闭即停止无用采集。当前无需监控框架。
- [AeroSpace](https://github.com/nikitabobko/AeroSpace) 自行实现虚拟工作区。启动器只负责切换应用，暂不接管窗口和 Spaces。
- [Omarchy](https://github.com/omacom/omarchy) 提供一致的主题和键盘入口。沿用统一的视觉变量和快捷操作，保留指针操作和系统快捷键。

这些项目仅作设计参考。引入外部代码、图标或字体前单独核查来源和许可。

## 控制面板的视觉参考

对比页用示例数据重新绘制了十种面板，交互只覆盖 Tuckbar 的试用场景。项目名称用于注明设计参考，不代表已集成其代码或系统接口。

- 布局与分组参考 [Thaw](https://github.com/thaw-app/Thaw)、[Frost](https://github.com/frostbar/frost)、[Dimble](https://github.com/fif7y/dimble) 和 [Cabinet](https://github.com/Q1ngSong/Cabinet)。
- 顶栏和浮层参考 [StableBar](https://github.com/Seb-GRAF/StableBar)、[YBar](https://github.com/NineFiveB/YBar) 和 [DynamicBar](https://github.com/KAG1O/DynamicBar)。
- 紧凑入口与列表参考 [CapyBar](https://github.com/stepn1k/CapyBar)、[Pelmet](https://github.com/ismatBabirli/pelmet) 和 [BarClearer](https://github.com/Longwind1984/BarClearer)。其中 BarClearer 根据宣传图和功能说明推演。
