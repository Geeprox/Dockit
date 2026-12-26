# Dockit

**让正在运行的工作留在图标里，让等你决定的事浮到手边。**

Dockit 是一个 macOS 程序坞替代品的开发预览。打开 Codex 看进度、找出占用 CPU 的应用、回到等你审核的标签页，都可以从同一排熟悉的图标开始。

![Dockit 中的 Codex 余量、接手提醒、时钟与天气](docs/images/dockit.png)

## 先体验 0.7

浏览器原型使用示例数据，无需安装依赖或输入密钥。下载源代码后直接打开 [Web/index.html](Web/index.html)。也可以在仓库根目录生成一个独立网页。

```sh
python3 script/export_local.py
open Dockit-local.html
```

| 想试的操作 | 从哪里开始 |
| --- | --- |
| 看任务 | 悬停在 Codex 上看剩余额度、重置时间和运行进度。点「测试等你确认」查看原因或暂缓，蓝色箭头直接回到来源 |
| 比较两条请求 | 点「演示 → 同时有审核即将到期」。Chrome 审核先出现，处理后 Codex 会接上。移开指针让 Dock 安全换位 |
| 指认高负载 | 在「演示」中触发 Chrome 持续高负载。图标下沿出现采样曲线。按住 Option 或 Alt 比较各应用单核 CPU 百分比 |
| 换桌面 | 点时钟左边的分隔线，按 ↑ ↓ 或滚动。三个演示桌面分别使用日常、开发、设计布局。按 Esc 收起 |
| 试表盘和天气 | 点时钟换材质，秒针会继续走。悬停天气横向滑动预览未来几小时。键盘聚焦天气后按 ↑ 开始、← → 浏览 |
| 精简布局 | 右键单个组件折叠、隐藏或改用圆盘，拖动同组图标排序。每种工作模式分别保存 |

也可在预览地址后加 `#quiet`、`#test`、`#rush`、`#focus` 或 `#spaces` 进入指定场景。天气可按需向 Open-Meteo 请求更新。网页只模拟应用和桌面切换。

![滚轮切到开发桌面](docs/images/spaces.png)

## 在 Mac 构建

需要 macOS 14 或更新版本和 Swift 5.10 以上的 Xcode Command Line Tools。

```sh
git clone https://github.com/Geeprox/Dockit.git
cd Dockit
swift test
./script/build_and_run.sh --verify
```

只构建请用 `./script/build_and_run.sh --build`。输出为本地临时签名的 `dist/Dockit.app`，尚未公证。桌面原生部分使用 AppKit、NSPanel、NSVisualEffectView 与 WKWebView。它从本机读取已安装应用的图标，保持用户壁纸。预览图中的山与湖只用于网页。

- **先并排试用。** 默认保留系统 Dock。若旧的程序坞工具正在隐藏系统 Dock，请先在原工具恢复它。新版本的偏好、插件目录和钥匙串使用独立标识，不自动迁移旧配置。
- **手动替换。** 从菜单栏的波浪图标选择「替换系统程序坞」并确认。Dockit 备份自动隐藏及延迟设置，临时修改这两项并重启系统 Dock。取消勾选或正常退出会尝试恢复。另有独立恢复进程和下次启动检查。请先阅读[验证和恢复说明](docs/VERIFY.md)。
- **切换桌面。** Mac 端的滚轮只请求向左或向右切换相邻空间。依赖辅助功能权限和系统默认 Control + ← / → 快捷键，等待系统通知确认。公开通知不提供准确编号，界面不会猜测。主屏以外的行为仍待实测。
- **按需连接。** 可选连接本机 Codex CLI 查询用量。开启后还会读取最近会话文件末尾的任务事件。仅凭这些事件无法确认完整任务列表或精确进度。IntelliJ 进度需要构建工具写入[插件数据](docs/WIDGETS.md)。网页里的测试确认是演示事件。

### 让 Chrome 参与接手

1. 在 `chrome://extensions` 打开开发者模式，选择「加载已解压的扩展程序」，选中 `Extensions/Chrome`。
2. 复制扩展 ID，运行 `./script/install_chrome.sh YOUR_EXTENSION_ID`，然后重新加载扩展。脚本仅为当前用户注册通信程序。
3. 在要关注的标签点扩展图标，出现 ✓ 表示已选择。再点一次取消。扩展使用 `activeTab`，跳过无痕窗口。断开后快照会过期。

### 智能判断与隐私

Mac 菜单栏选择「OpenAI 智能」，在原生窗口中设置个人 API 密钥，密钥由系统钥匙串保管。可先手动「分析一次」。自动分析、自动切换模式、插件状态及插件通知标题各有独立开关，默认关闭。

分析会发送本地时间、当前模式、前台应用名和已允许的标签标题与活动状态。按设置可附加插件事件。标题本身可能包含敏感信息。不会主动采集网页正文、浏览历史、屏幕图像或系统通知中心。API 用量由密钥所属账户承担。模型无法批准任务、打开任意网址或执行插件脚本。

[判断与排序规则](docs/DECISIONS.md) · [插件协议](docs/WIDGETS.md) · [验证步骤](docs/VERIFY.md)

## 项目进度

0.7 是开发预览。核心 Swift 测试、模拟 Chrome 通信和浏览器交互已验证。仍需在真实 Mac 编译并验证系统 Dock 恢复、跨空间切换、钥匙串、真实账号与模型延迟。暂不建议作为唯一的生产环境启动器。

[产品取舍与迭代路线](docs/DESIGN.md) · [参考片逐段研究](docs/REFERENCES.md) · [帧差与动作分析](docs/MOTION-STUDY.md) · [视觉验收](design-qa.md) · [第三方声明](THIRD_PARTY_NOTICES.md)
