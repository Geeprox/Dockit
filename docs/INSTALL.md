# Dockit 0.8 试用指南

## 安装

1. 适用于 macOS 14 及以上的 Apple Silicon 或 Intel Mac。从 Geeprox/Dockit 的 GitHub Releases 下载 Dockit-0.8.0-universal.dmg。打开磁盘映像，将 Dockit 拖入「应用程序」，推出磁盘映像。
2. 从「应用程序」启动。预览版使用临时签名，未使用 Developer ID 签名或经 Apple 公证。如果 macOS 拦截，请先核对下载来源及 SHA256SUMS，再到「系统设置 → 隐私与安全性」，仅对 Dockit 选择「仍要打开」。受管理的 Mac 可能禁止此操作。
3. 菜单栏出现波纹图标。点开「应用连接」即可分别设置下列项目。四项都无需 OpenAI API 密钥。默认保留系统程序坞，使用现有壁纸，组件显示在主屏底部。

## Codex

点「Codex → 读取本机状态」。使用已登录的 Codex 桌面客户端或本机 CLI，读取当前额度窗口和周窗口。水位和百分比表示当前窗口剩余额度。波形旁是可确认的运行数，金色铃铛表示有待处理请求。悬停看详情。点铃铛回到来源，点数字看额度或待处理列表。右键可随时选择「额度和任务」。

- 查询使用本机 codex app-server 的 account/rateLimits/read。若不可用，尝试最近三分钟内的本地额度事件。没有可用读数时显示短横线。额度取决于当前登录方式和套餐。
- 只在启用后查看 ~/.codex/sessions。检查今天和昨天、近十分钟活跃的最多 16 份记录，每份取末尾 1 MiB。使用结构化任务事件和未回复的 request_user_input、request_permissions 调用。缺失起点、后台长任务、远程任务及部分客户端的权限提示可能无法识别。运行数是本机观测值。不会将会话内容交给分析模型。
- 回到 Codex 应用后，请在原会话确认。仅使用 CLI 时请回原终端。

## Chrome

1. 选择「Chrome → 配置本机连接并显示文件夹」。Dockit 写入当前用户的 Native Messaging 主机配置，访达会选中 Chrome 文件夹。
2. 在 Google Chrome 打开 chrome://extensions，打开「开发者模式」，点击「加载已解压的扩展程序」。选择刚才的文件夹。也可在选择窗口按 ⇧⌘G，输入 ~/Library/Application Support/Dockit/Chrome。
3. 在要关注的普通网页上点一次 Dockit 扩展图标。✓ 表示已选择，再点取消。只读取获准标签的标题和活动状态，跳过无痕标签。Chrome 图标上的数字可打开列表，选择标题即可切回。当前建议只在一个 Chrome 个人资料中加载扩展。
4. 跨站导航、关闭标签、重启浏览器后可能需要重新选择。若出现 ! 或移动过应用，请重新配置并在扩展页点重新加载。连接中断后旧快照约 12 秒失效。

## IntelliJ IDEA

1. 适用于 IDEA 2024.3 或更高版本。选择「IntelliJ IDEA → 在访达中显示插件 ZIP」。
2. 在 IDEA 的 Settings → Plugins → 齿轮菜单 → Install Plugin from Disk 选择 Dockit-IntelliJ.zip，按提示重启 IDE。
3. 用 Build → Build Project 触发构建。下沿活动条表示构建正在执行，完成后显示结果。失败时可从提醒返回 IDE。只接收 IntelliJ ProjectTaskListener 的构建事件，外部终端直接运行的 Gradle 或 Maven 命令可能不会出现。插件不提供精确百分比，不写入项目名、路径或构建输出。

## 切换相邻桌面

在 Mission Control 中创建至少两个桌面。确认「系统设置 → 键盘 → 键盘快捷键 → 调度中心」里的向左和向右移动空间使用 Control + ← 和 Control + →。从「应用连接 → 切换桌面」为 Dockit 打开辅助功能权限。升级预览版后，可能需要在辅助功能列表中重新添加。

停在时钟旁的分隔线上滚动，或单击打开滚轮，按方向键切换。也可以用菜单栏的「切换桌面」。Dockit 等待系统通知确认，不推测桌面编号。到达边界或快捷键被改动时可能提示未检测到切换。

## 权限与退出

自动分析默认关闭。「OpenAI 智能」里的 API 密钥保存在系统钥匙串。开启分析后，已授权的标签标题、活动状态、前台应用名、模式与本地时间会发送给 OpenAI，并产生 API 费用。第三方小组件事件和标题各有独立授权。天气在选择城市或点刷新后使用 Open-Meteo。

只想试用时请保留系统 Dock。手动勾选「替换系统程序坞」后会暂时修改自动隐藏和延迟，重启系统 Dock。取消勾选或正常退出会尝试恢复。恢复说明见仓库 docs/VERIFY.md。

卸载时先取消替换、移除已保存的密钥，再退出 Dockit。在 Chrome 和 IDEA 中移除两个扩展，撤销辅助功能权限，移走应用。可按需清理 ~/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.dockit.bridge.json 及 ~/Library/Application Support/Dockit。后者可能含有你自建的 Widgets，请先备份。
