# 提醒事项

首次使用时，点「连接提醒事项」才会请求系统授权。macOS 14 及更新版本的 [EventKit 要求完全访问提醒事项](https://developer.apple.com/documentation/eventkit/ekeventstore/requestfullaccesstoreminders(completion:))，权限包括读写。EventKit 返回未完成的提醒，Dockit 只检查完成状态和截止日期，并读取入选条目的标题。勾选、编辑和删除都要在系统「提醒事项」内操作。

## 如何看卡片

- 「已逾期」包含所有已过截止时间的未完成项。「今天待办」只计今天尚未逾期的项目。未设日期的提醒不计入。
- 具体时刻按本机时区显示。未指定时区的时刻随本机时区变化。[全天提醒](https://developer.apple.com/documentation/eventkit/ekreminder/duedatecomponents)按本地日期计算，到次日零点才算逾期。
- 列表最多展示 8 条，分为「接下来」和「最近逾期」。即使积压很多，也会给接下来的提醒预留最多 5 个位置。计数涵盖所有符合条件的条目。
- 「打开提醒事项」打开系统应用，不会跳到某一条提醒，也不会打开提醒中附带的链接。

Dockit 会在收到[数据变化通知](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/ekeventstorechanged)、唤醒、切换时区、跨天或到期时重新查询。连接正常时另有约 5 分钟一次的检查。读取失败时清空卡片内容，已连接时约 1 分钟后重试。也可以手动刷新。

## 断开与撤销

点「断开连接」会停止查询、清空卡片并取消下次启动时的自动连接。系统授权会保留。如需撤销，请前往「系统设置 → 隐私与安全性 → 提醒事项」，关闭 Dockit。恢复系统授权后，请回到卡片重新连接。

本机只保存是否已连接。卡片所需的标题和时间留在内存中。Dockit 不读取备注、链接、附件或清单名称，也不将提醒内容写入日志或发送给模型。

## 复核方法

- 用 `swift test --filter UpcomingRemindersTests` 核对日期筛选、全天和指定时刻、跨时区、夏令时、过期排序与标题读取范围。测试使用合成数据。
- 在单独的 macOS 测试账户中，确认首次打开卡片不会弹出授权请求。依次验证拒绝、授权和撤销，撤销后应清空标题，刷新时不再弹窗。
- 在系统应用中使用临时测试条目，分别设为昨天、今天全天、几分钟后、无日期和已完成。核对计数、跨过截止时刻、系统应用中完成条目、睡眠唤醒与断开后重启。
