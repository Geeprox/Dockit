# Dockit 0.11 · 视觉与交互检查

![本地网页的示例数据](docs/images/toolbar.jpg)

日常布局采用 72 点内容高度、12 点间隔、12 点内边距和 1 点描边。运行指示点位于下方留白。上图为浏览器 1360 × 850 视口中的底部区域，设备像素比为 2。原生应用沿用用户壁纸与已安装应用的图标，未连接时隐藏示例读数。

| 视图 | 结果 |
| --- | --- |
| 日常布局 | 未缩放的示例为 669 × 98，内容上下距外缘各 13。Chrome 增长时为 805 × 98，同时出现电量为 927 × 98。Codex 208 点，电量 110 点，内存延展 136 点 |
| 卡片库 | 备忘录速记、提醒事项和 Warp 收在「更多工具」，手动添加仍可用。往返、项目、暂存夹、回程签、许可提示和桌面切换宽度分别为 142、144、95、111、83、112。图形与命中区独立。指针移入前后的矩形一致 |
| 等待确认 | 左侧显示水位和剩余百分比。三个状态在固定位置，适合接手时待答数字亮起。点击不弹详情 |
| 悬停和回执 | 对 Chrome、Codex 数字、时钟、天气比较悬停前后的矩形。旧目标失效立即禁用，等指针移开再切换目标。任务完成和暂缓只改变内部亮度或透明度 |
| 其他布局 | 通过原生消息模拟四种工作模式、连续底座和独立分组。比较实际内容和父按钮的可见高度，避免容器对齐但内部卡片偏矮 |
| 编辑与更新 | 在按下至松开之间替换目录、重连或更改标签、撤销提醒权限。用 4 种视口进行 36 次交错输入，过期目标均未误触，原目标有效时仍能操作 |
| 小视口 | 320 至 1920 的 9 种宽度检查内容高度及边界。窄屏网页可换行，Mac 主屏底座使用单行并提供更多应用入口 |

![网页演示中的卡片库](docs/images/card-library.jpg)

![滚轮切换](docs/images/spaces.png)

用 `python3 Checks/signals.py`、`python3 Checks/attention.py`、`python3 Checks/daily.py`、`python3 Checks/browser.py`、`python3 Checks/workbench.py` 和 `python3 Checks/targets.py` 复现。下图来自独立网页，展示模拟读数。真实 Mac 上的玻璃由 AppKit 合成。

## 同一情境的视觉取舍

早期稿里，写实警灯、三个彩色符号、三个数字和三段文字同时竞争注意力。悬停还会再出现解读层。

![初稿，模拟 Chrome 内存增长](docs/images/status-study.jpg)

最后一稿把警灯并入曲线终点，工作状态保持固定槽位，颜色指向当前值得处理的动作。下图另外加入低续航，以检查最拥挤的组合。两个稿子使用相同的内存样本，初稿用 GiB，新稿与活动监视器常见读法一致，换算为十进制 GB。

![内存、Codex 和续航同时出现](docs/images/signals.jpg)

1. 看 Chrome，能不能在一次扫视中区分最近增加量和当前总量？鼠标停在 Dock 内按住 Option 交叉核对，只有数字和单位改变。
2. 看 Codex，连续切换三次状态，瞄准区应留在原位。在按下和松开之间替换会话，不能打开后一条。
3. 看电池，同样的 18% 从阅读切换为持续编译，检查从无卡片到出现、告急、接电、退出四个阶段。关闭动态效果再做一次，所有信息都应可读。

## 哪些规则有官方依据

| 资料 | 对 Dockit 的影响 |
| --- | --- |
| [Apple 材质](https://developer.apple.com/design/human-interface-guidelines/materials) 与 [NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview) | 单个外框承担材质。内容保持可读的底色。系统玻璃生效时撤掉 WebKit 的第二层背景和模糊 |
| [macOS 设计](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) 与 [Tahoe 的真实界面](https://www.apple.com/newsroom/2025/06/macos-tahoe-26-makes-the-mac-more-capable-productive-and-intelligent-than-ever/) | 保持图标的应用身份与鼠标的落点，修饰键提供就地检查 |
| [实时活动](https://developer.apple.com/design/human-interface-guidelines/live-activities) 与 [小组件](https://developer.apple.com/design/human-interface-guidelines/widgets) | 借鉴小尺寸下的信息取舍。重要状态无需展开，任务文字和网页标题不用常驻桌面 |
| [动效](https://developer.apple.com/design/human-interface-guidelines/motion) 与 [辅助功能](https://developer.apple.com/design/human-interface-guidelines/accessibility) | 告警由实际趋势与数字表达，出现时短暂引导视线。支持减少动态效果，颜色之外保留文字与形状 |

72 点卡高、12 点留白、出现门槛和时间曲线属于本项目选择。Apple 没有为第三方替代 Dock 规定这些数值。包内使用 AppKit 与 WebKit，未引入第三方运行时或加载外部脚本。

## 开源审查资料

- [Impeccable](https://github.com/pbakaus/impeccable/blob/main/.agents/skills/impeccable/reference/critique.md) 用来审视视觉顺序和真实操作。试过符号内嵌计数、纯数字加局部高亮、点色和无文字四种表现。选用数字与短标，只有待答需要动作色。
- [HIGAgentSkills](https://github.com/justinwetch/HIGAgentSkills) 用来定位动效、材质与可访问性议题，结论逐项核对 Apple 原文。
- [SwiftUI Agent Skill](https://github.com/AvdLee/SwiftUI-Agent-Skill/blob/main/skills/swiftui-expert-skill/references/liquid-glass.md) 用来审查玻璃范围和系统回退。实际采用 AppKit API。

静态画面无法验证平滑度、VoiceOver 的实际播报顺序和长期误报率。实机仍需测试亮暗背景、多显示器与系统减少透明度。以上可读性结论来自设计审查，尚未进行用户识别率实验。
