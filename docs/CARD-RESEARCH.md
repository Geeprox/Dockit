# 哪些事值得在 Dock 里看一眼

当程序能继续工作时，让结果留在图标里。用户需要决定时，给出能核实的来源和明确的返回动作。下面区分已交付的功能与值得继续试验的落点。

**研究范围**　以 0.8 预览版（`b2d8c64`）为基线，2026-12-26 核对源码、公开文档与开源实现。0.9 的卡片能力见下表。其余内容包括待验证的集成方案。未连接个人账户，未在真实 Mac 上测量成功率或耗电。

**已有能力**　[主程序](../Sources/Dockit/DockitApp.swift)有 15 秒应用级返回和相邻桌面切换。[Chrome](../Extensions/Chrome/worker.js)可聚焦主动授权的标签。[IDEA](../Extensions/IntelliJ/src/app/dockit/idea/BuildListener.java)按进程合并构建。[Codex](../Sources/DockitCore/Signals.swift)可读额度及部分本机任务事件。[最近下载](../Sources/Dockit/Tools.swift)按需列出五个文件，支持在访达中选中。系统监控能指出负载来源，无法据此判断任务卡住。

## 0.10 的取舍

当前开发组合只补齐访达、Chrome、IntelliJ 和 Codex 中缺失的入口。备忘录速记、提醒事项、Warp 移到「卡片库 → 更多工具」。把文件夹交给终端仍可选，只有主动加入 Warp 卡片后才会出现附加按钮。下表与配合方式记录的是 0.9 已实现的能力，保留作为实现和回归测试依据。

[Chrome 的可选权限](https://developer.chrome.com/docs/extensions/reference/api/permissions)用于自动获得普通网页标题与活动状态。[标签接口](https://developer.chrome.com/docs/extensions/reference/api/tabs)可以回到具体标签。应用侧重新核实连接与文档。具体排序、时机、传输范围见[判断规则](DECISIONS.md)。

## 0.9 预览已实现的范围

| 用户动作 | 证据和可返回的目标 | 不能保证的部分 |
| --- | --- | --- |
| 按当前安装情况配 Dock | 访达、Chrome、IntelliJ、Codex、备忘录、提醒事项、Warp 可一起加入当前模式，再撤销 | 安装或运行只表明可用，不能得出使用频次 |
| 在另一个应用前临时记一笔 | [NSSharingService](NOTES.md) 分享手写内容、拖入文字或网址、主动插入的标签名 | 分享服务可能不可用，需在系统界面确认。没有后台扫描笔记 |
| 查看下一项到期时间 | [EventKit](REMINDERS.md) 授权后，过滤未完成且有日期的提醒。系统时区、变化通知和唤醒触发更新 | 需完全访问，程序只读。只能打开提醒事项应用，不能保证定位单条 |
| 在当前目录开终端 | [Warp URI](WARP.md) 接收手动选中的文件夹、拖入目录、仓库根或暂存文件父目录 | 没有终端任务状态，不承诺命令执行或特定窗口 |
| 选两款本机应用 | [应用目录](../Sources/Dockit/LocalTools.swift)查已注册标识、运行和固定项。可另从访达选应用。[本机统计](../Sources/DockitCore/AppPairs.swift)须主动开启 | 安装不证明使用频率，前台切换也不证明任务完成 |
| 查完资料回项目 | [本机 Git](../Sources/DockitCore/RepositoryStatus.swift)检查目录与改动，[项目面板](../Sources/Dockit/RepositoryMonitor.swift)只交给允许的编辑器或访达 | 没有原文件、行号和光标位置。IDEA 失败也只打开应用 |
| 找回中断点 | 回程签可记应用进程、已授权的 Chrome 标签、项目或者[最近的 Codex 会话](../Sources/DockitCore/RecentThreads.swift) | 应用层回执不能证明目标内容已经显示。普通应用签只找原进程 |
| 收拢几份文件 | [暂存夹](../Sources/Dockit/FileShelf.swift)保留显式选择的普通文件，操作前复核 | 原文件移动后需要重选。不会自行发送给任何联系人 |
| 收到许可提示 | Qoder 和 Claude Code 手动安装 hooks，点灯后返回所选宿主应用 | 只说明曾发出提示，不承诺仍在等待 |
| 前往相邻桌面 | 两个固定按键或分隔线滚轮，等待系统变化事件 | 不提供绝对桌面编号或跨屏精确定位 |

## 这几张卡片如何配合

- **Chrome → 备忘录**　标签标题足以标记主题。需要真正链接时，用户直接拖进速记。始终在分享之前展示全文。浏览器扩展无需扩大权限。
- **访达 → Warp → IntelliJ IDEA**　拖目录只用一次。固定目录提供长期入口。查看项目时允许用终端或 IDE 打开同一个已核验的目录，Git 读数失效时仍可打开。
- **Codex → 另一件事 → Codex**　先给会话留签，避免多个任务共用目录时只能回到项目。提醒期限由本机时钟计算，标题留在面板里。
- **退出条件**　试用时比较重复找目录次数、回错会话次数和主动检查次数。没有独立入口要求时，不新增常驻卡片。

## 后续候选与验证顺序

| 顺序 | 可以少做的一次检查 | 常态读数示例 | 点击后的落点 |
| --- | --- | --- | --- |
| 1 | 在两个同名仓库间找回刚才的编辑位置 | `↩ 支付` | 已校验的编辑器和文件，或原标签 |
| 2 | 反复切进几个助手看谁在等许可 | `许可 1` | 查看来源，再回会话或宿主应用 |
| 3 | 守着终端等测试，失败后再翻日志 | `失败 2` | 首个失败任务、诊断行或 CI 作业 |
| 4 | 开会前翻日历找入口 | `5 分` | 本次日程确认过的会议链接 |
| 5 | 反复刷新 PR、消息或交付目录 | `审阅 1` 或 `新文件` | 请求原文或访达选中文件 |

卡片统一高 72 pt，内留白 12 pt。保留原图标，悬停不放大。只在有明确信号时用一处浅琥珀色，完整名称、原因、更新时间留给点开后的详情。常态只放一个读数，点图标仍打开应用。成功、当前已在看的目标、纯未读数保持安静。用户指针停在操作区域时冻结排序。

## 多仓往返与排障

- **先记目标。** 让用户给工作目录取短别名。由 IDE 扩展保存工作区、窗口和文件位置，Dockit 只持有临时标识。按需读 [Git 工作树](https://git-scm.com/docs/git-worktree)和 [status 的 porcelain v2](https://git-scm.com/docs/git-status)，区分同仓不同目录。领先或落后只相对于本地已知的上游，不后台 fetch。
- **再核验。** [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/didactivateapplicationnotification)能报告前台应用，[空间变化通知](https://developer.apple.com/documentation/appkit/nsworkspace/activespacedidchangenotification)没有桌面编号。[辅助功能授权](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions)后可枚举[窗口](https://developer.apple.com/documentation/applicationservices/kaxwindowsattribute)并[请求置前](https://developer.apple.com/documentation/applicationservices/kaxraiseaction)，仍须复核焦点。窗口重建、标题冲突或撤权时撤下精确跳转，另给“打开应用”。
- **浏览器。** [activeTab](https://developer.chrome.com/docs/extensions/develop/concepts/activeTab)同源导航可能保留权限，跨源或关页会失效。现有扩展按事件及约 2.4 秒复核已选标签。选择[标签](https://developer.chrome.com/docs/extensions/reference/api/tabs#method-update)和聚焦[窗口](https://developer.chrome.com/docs/extensions/reference/api/windows#method-update)是两步。应再读活动标签确认。标题相同也不能证明网页仍是原工单。
- **IDE。** [VS Code 扩展](https://code.visualstudio.com/api/references/vscode-api)可监听任务进程结束、诊断变化与已启用 Shell Integration 的终端。用 `showTextDocument` 定位已核验文件，外部 [vscode://file](https://code.visualstudio.com/docs/configure/command-line) 能请求打开文件行列，不能保证是原窗口。IDEA 需把现有批次拆到项目，另接 [ExecutionListener](https://plugins.jetbrains.com/docs/intellij/execution.html)，有文件行号再用 [OpenFileDescriptor](https://github.com/JetBrains/intellij-community/blob/master/platform/analysis-api/src/com/intellij/openapi/fileEditor/OpenFileDescriptor.java)。不要把整个工作区的旧诊断算进本轮失败。
- **终端。** 先让用户选出希望跟踪的长任务，由启动脚本报告原退出码，分开取消与失败。[zsh](https://zsh.sourceforge.io/Doc/Release/Functions.html) 的 `preexec` / `precmd` 只标记命令与提示符边界，后台作业另需结束事件。开启并授权 [iTerm2 Python API](https://iterm2.com/documentation-preferences-general.html) 后可用[会话 ID](https://iterm2.com/python-api/app.html)查找并[选中原分屏](https://iterm2.com/python-api/session.html)。会话已关就撤下入口，绝不重放命令。

## 助手发出提示之后

| 来源 | 最小可用证据 | 跳转与撤销边界 |
| --- | --- | --- |
| [Qoder IDE / JetBrains 插件](https://docs.qoder.com/extensions/hooks) | 用户选装命令 Hook，`Notification` 仅匹配 `permission_prompt`。可按 `session_id` 和可选的 `request_set_id` 区分 | [聊天链接](https://docs.qoder.com/user-guide/deeplink)会新建对话。设置和 CLI 共用，先确认宿主，不能一律唤起 IDE |
| [Claude Code](https://code.claude.com/docs/en/hooks#notification) | 同一提示类型。终端通常等待约 6 秒无输入才发，敲键会延后。`idle_prompt` 只是空闲 | 只在能定位终端时回分屏。中断、API 失败与回复结束分开处理，按版本验证 `Interrupt`、`StopFailure` |
| [Codex](https://developers.openai.com/codex/hooks/) | `PermissionRequest` 发生在询问前。自有 [App Server 客户端](https://developers.openai.com/codex/app-server/)可配对审批请求与 `serverRequest/resolved` | 已核验的本地线程可试[官方链接](https://developers.openai.com/codex/app/commands/#deep-links) `codex://threads/<thread-id>`。不假设可旁听其他客户端 |
| [Cursor](https://cursor.com/docs/hooks) | 按目标版本验证 `stop` 的 completed、aborted、error | [预填提示链接](https://cursor.com/docs/integrations/deeplinks)不保证恢复旧会话。结束只更新读数，无法据此判断等待审批 |

### 本轮实现的被动许可提示

**读数怎么理解。** Qoder 和 Claude 的通知样例没有可配对的审批完成 ID。`许可 1` 代表一个会话发过提示，可能已经处理。按来源和会话去重，能识别轮次时区分新一轮。忽略后同一提示不再弹出。`UserPromptSubmit` 用于收起上一轮，`Stop` 表示回复结束，`SessionEnd` 清理该会话。工具完成、空闲或子代理结束都不触发提醒。返回目标由用户选定，只能保证发出激活应用的请求。

**接入和撤销。** 在卡片里分别启用来源，手动把复制的 `hooks` 合并进项目的 `.qoder/settings.local.json` 或 `.claude/settings.local.json`，保留原有条目。前者需重启 IDE，后者用 `/hooks` 检查。默认不注册依赖特定版本的中断事件。停用会删除该来源的状态文件，保留助手配置引用的命令，后续调用静默退出。可手动移除对应的 DockitHook 条目。

**保留什么。** [处理器](../Sources/DockitHook/main.swift)可能通过标准输入收到提示正文。它不记录原文，不返回审批决定。[本机状态](../Sources/DockitCore/AgentEvents.swift)仅保留每个来源的随机盐、会话和可选轮次的加盐摘要、接收时间与忽略标记。每来源最多 16 条，超过 128 KiB 的输入跳过。记录 10 分钟失效，下次刷新或收到有效事件时清理。Dockit 退出后，已安装和启用的 Hook 仍可写入短期记录。

**验证证据。** [独立测试](../Tests/DockitCoreTests/AgentEventsTests.swift)覆盖并发、撤销、旧轮迟到、过期与文件异常。Linux 的临时目录测试已执行两份导出命令，14 个并发提示全部收到，空闲和超限输入不生成提示。仍需在相应 Mac 客户端验证发送时机与返回目标。交互参考 [CCNotify](https://github.com/dazuiba/CCNotify) 和 [Vibe Notch](https://github.com/farouqaldori/vibe-notch)。现有 [Widget v1](WIDGETS.md) 不允许插件指定任意跳转或脚本。

## 哪些协作信号值得接入

**先接自己在等的提交。** 仅跟踪用户选中的仓库、提交与新一次运行。合并重复失败，重跑替换旧结果。取消、跳过、已修复不提醒。无服务端时，先做手动刷新，等待期间才低频查询，按[响应头](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api)退避。令牌保留在本机钥匙串。

- **GitHub**　只读 Actions 权限可查[工作流](https://docs.github.com/en/rest/actions/workflow-runs)及[作业](https://docs.github.com/en/rest/actions/workflow-jobs)，按 `head_sha`、运行 ID 与 `run_attempt` 核验，打开失败作业的 `html_url`。用只读 Pull requests 权限复核[请求审阅人](https://docs.github.com/en/rest/pulls/review-requests)，团队请求单独收起。
- **GitLab**　用项目范围的 [read_api](https://docs.gitlab.com/security/tokens/access_token_scopes/) 查[流水线](https://docs.gitlab.com/api/pipelines/)和[作业](https://docs.gitlab.com/api/jobs/)，打开 `web_url`。按 [reviewer_id](https://docs.gitlab.com/api/merge_requests/) 筛选只能确认指派。要显示“待我处理”应再核对本人授权的[待办](https://docs.gitlab.com/api/todos/)，避免把已审项目重新顶上来。
- **Slack**　经工作区授权，[Socket Mode](https://docs.slack.dev/apis/events-api/using-socket-mode/) 需保持连接、确认事件并去重。只关注选定会话中明确提及本人 ID 的消息，按会话类型申请相应[历史权限](https://docs.slack.dev/reference/events/message.channels/)。[app_mention](https://docs.slack.dev/reference/events/app_mention/) 是提及机器人。[消息原链](https://docs.slack.dev/reference/methods/chat.getPermalink/)用频道和时间戳按需取。
- **钉钉、微信**　[钉钉 Stream SDK](https://github.com/open-dingtalk/dingtalk-stream-sdk-python) 可凭应用身份收机器人事件。[微信开源 SDK](https://github.com/Wechat-Group/WxJava) 区分公众号、企业微信等场景。本次未核实个人客户端有通用未读和原消息定位接口。只保留打开应用或用户主动固定的入口。

**系统角标不能替代授权。** [通知中心](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/getdeliverednotifications(completionhandler:)) 只返回本应用已投递且仍在中心的通知。[Dock 图块](https://developer.apple.com/documentation/appkit/nsapplication/docktile)属于本应用。AltTab [读取系统 Dock](https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/switcher/state/Applications.swift) 时采用[自行定义的 AXStatusLabel](https://github.com/lwouis/alt-tab-macos/blob/88e404ca37221a95e5f673a865eed5a96dd0df40/src/macos/api-wrappers/ApplicationServices.HIServices.framework.swift)。即使能读到字符串，也缺少消息身份、时限和已读语义，不用来触发接手。

## 会议、资料与交付

| 情境 | 授权与更新成本 | 有把握的操作 |
| --- | --- | --- |
| 下一场会、限时待办 | [EventKit](https://developer.apple.com/documentation/eventkit/accessing-the-event-store) 读取日历、提醒事项要分别申请完全访问。只筛选选定日历和清单，收到[变更通知](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/ekeventstorechanged)后重查短时间窗 | 排除取消、已拒、全天与无时分的待办。倒计时本地更新。[日程 URL](https://developer.apple.com/documentation/eventkit/ekcalendaritem/url) 可为空或与会议无关，仅对核验过的 HTTPS 入会地址展示“加入”。其余显示详情 |
| 项目笔记 | 优先固定用户选定的链接，零轮询。Apple 备忘录可试[按笔记 ID 显示](https://github.com/raycast/extensions/blob/main/extensions/apple-notes/src/api/applescript.ts)，需单独[自动化授权](https://support.apple.com/guide/mac-help/allow-apps-to-automate-and-control-other-apps-mchl108e1718/mac) | 笔记锁定或已删就停止。Notion 需要更新标记时才向获准[页面](https://developers.notion.com/reference/retrieve-a-page)请求读取权限，比较 [last_edited_time](https://developers.notion.com/reference/page)。[Webhook](https://developers.notion.com/reference/webhooks) 要求公网 HTTPS，首版按需刷新 |
| 收到文件、转交 NAS | 对用户选定目录按[文件权限](https://support.apple.com/guide/mac-help/control-access-to-files-and-folders-on-mac-mchld5a35146/mac)读取。[FSEvents](https://developer.apple.com/documentation/coreservices/file_system_events) 只触发复查。[Chrome 下载](https://developer.chrome.com/docs/extensions/reference/api/downloads)需新增 downloads 权限才可监听 complete | 文件出现不等于传完。点击前重查并在[访达选中](https://developer.apple.com/documentation/appkit/nsworkspace/activatefileviewerselecting(_:))，不自动打开。[挂载事件](https://developer.apple.com/documentation/appkit/nsworkspace/didmountnotification)只说明卷已挂载。按需核验[指定网络目录](https://developer.apple.com/documentation/bundleresources/information-property-list/nsnetworkvolumesusagedescription)，超时显示未知 |
| 音乐控制 | 原生 macOS 不在 [SystemMusicPlayer](https://developer.apple.com/documentation/musickit/systemmusicplayer) 支持平台内。需验证 Music 的[脚本字典](https://support.apple.com/guide/script-editor/view-an-apps-scripting-dictionary-scpedt1126/mac)与自动化授权 | 最多做用户主动点击的[播放或暂停](https://github.com/raycast/extensions/blob/main/extensions/music/src/toggle-play-pause.tsx)。不常驻轮询，不占接手位 |

## 正式发布前的实机验证目标

1. **先测误开。** 在两台不同架构的 Mac 上交叉测试同名仓库、相同标题标签、跨屏、休眠和撤权。累计 100 次已知目标往返，逐次比对目标标识与实际焦点。单记精确命中、降级和误开，打开应用不能算命中。任何误开或自动批准均阻止正式发布。
2. **再测误提醒。** 用合成事件回放快速批准、并行工具、旧轮迟到、取消、断连、CI 重跑、会议信息更新和下载中断。记录应撤未撤、重复提示、漏掉的限时事项与提示延迟。核对磁盘记录不含正文或令牌。
3. **最后测净收益。** 同一人用系统 Dock 与候选版各做一组相同任务，交换顺序。比较每次接手前主动检查次数、正确落点耗时中位数和每小时误打断。用 Instruments 比较空闲唤醒、CPU 和网络请求。只有检查次数下降、误开为零且关键漏报没有增加，才考虑默认启用。
