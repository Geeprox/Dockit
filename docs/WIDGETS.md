# Widget 文件协议 v1

把 UTF-8 JSON 原子写入 `~/Library/Application Support/Dockit/Widgets/<id>.json`。Mac 版每 4 秒扫描一次，删除文件即可卸载。名称和详情以纯文本渲染，组件正文不会交给模型。新组件会出现在「小组件与应用」里。

| 字段 | 定义 |
| --- | --- |
| id | 与文件名主干一致。1 至 32 位小写英文字母、数字或连字符 |
| name | 组件短名，1 至 24 字 |
| value | 主读数，最多 36 字。建议限制在 10 字以内 |
| progress | 0 至 100 整数。圆环必填，默认进度条可选 |
| presentation | 可选，`bar` 进度条、`ring` 圆环、`trend` 趋势线、`overlay` 图标蒙层。省略取 `bar`，未提供进度就仅显示文字 |
| tone | 可选，`mint`、`ice`、`amber` 或 `iris`。默认 `iris` |
| samples | 趋势线必填，2 到 40 个 0 至 100 的整数。由旧到新排列，提前归一化。纵轴固定为 0 到 100 |
| detail | 可选，最多 350 字，点击后显示 |
| bundleID | 可选，配合 overlay、signal 或 notificationTitle 提供。必须与本机正在运行的目标应用匹配 |
| signal | 可选，只接受 needsInput、failed、completed 三种状态 |
| deadlineUnix | 可选，2020 至 2100 年范围内的 UTC Unix 整数秒，须与有效的 signal 或 notificationTitle 一起使用。只用于本地提醒 |
| notificationTitle | 可选，1 到 100 个字符的通知标题。须另行授权才会发送 |

## 截止时间

插件有明确时限时，在同一个 JSON 对象附上 `deadlineUnix`，单位为秒。不能用毫秒、以字符串写入或根据自然语言猜测。结束事件时一同移除此字段。它不进入 Decisions 请求，也不会把静默项升级为紧急项。收到新的分类后，时限更新视作一次新请求，以免应用旧的暂缓时间。

对已获得完整判断、需要人工处理且未静默的事件，进入截止前 15 分钟会提到「现在」。专注时缩短到最后两分钟。

当已分类为「现在」时，快捷操作优先采用至少比截止时间早两分钟的专注结束时刻，其次考虑截止前两分钟。若该时刻超过 15 分钟，仍提供五分钟延后。余量不足 15 秒时隐藏暂缓。这是本地的短确认策略，不能保证任务能及时完成。应用休眠时不会唤醒 Mac，唤醒后检查到期项。普通标签只提供标题，不携带此字段。

## 选择展示方式

[构建进度条](../Examples/build.json)、[渲染圆环](../Examples/render.json)和[带宽趋势](../Examples/traffic.json)可以独立使用。字段超出范围、样本数组无效或配色不在列表时，文件会被跳过。插件更新读数时只刷新自身。改变名称、组件类型、移除或新装插件时重新计算布局。

## 将进度叠在应用图标上

[IDEA 示例](../Examples/idea.json) 使用 `presentation = overlay`，需要 `bundleID` 和 0 到 100 的整数 `progress`。匹配到正在运行、当前布局可见的应用时，在原图标下沿画进度条，100 时撤下。应用关闭或对应文件移除也会撤下。不会为蒙层增加独立卡片，同一个应用建议只保留一个提供者。

```sh
widgets="$HOME/Library/Application Support/Dockit/Widgets"
mkdir -p "$widgets"
cp Examples/idea.json "$widgets/idea.tmp"
mv "$widgets/idea.tmp" "$widgets/idea.json"
```

示例是固定 63% 的测试数据。真实构建需要由 IDE 插件或构建脚本在阶段变化时重写文件。请核对安装版本的标识，如 Community 版可使用 `com.jetbrains.intellij.ce`。只有明确知道总工作量时才传百分比。

## 让插件报告接手信号

例如构建工具失败后可以写入以下内容。完成接手后，提供者应删除 signal 与 bundleID 或移除文件。

```json
{"id":"build","name":"编译","value":"测试失败","bundleID":"com.apple.dt.Xcode","signal":"failed"}
```

在 OpenAI 智能设置中主动启用插件状态后，下一次分析会把信号附到已运行应用的类别，如 app.failed。不会发送组件名称、读数和详情。模型只可建议回到该应用。只使用信任的本机提供者，同用户进程可以写入该目录。

[示例通知](../Examples/launch.json) 只演示插件主动传入标题。未启用通知标题的情况下，只有明确授权的状态及应用名能进入判断。移除状态、通知和 bundleID 即可结束事件。若两个开关同时打开，同一插件的标题和状态会合并为一个候选。应用不会抓取系统通知中心，单击通知仅激活对应应用。

参考 [build.json](../Examples/build.json) 和 [实时磁盘组件](../Examples/disk.sh)。每文件上限 16 KiB，只看文件名排序的前 16 个 JSON，跳过符号链接和校验失败的内容。建议先写同目录临时文件，再重命名。提供者由用户自行运行、管理凭证和刷新。不要把密钥写入文件。

若需要完全自定义的布局和动画，可在 Web/js/state.js 中注册内置渲染器，在 Web/js/panels.js 中加详情，并重新构建。当前外置插件只能提供数据，不能注入 HTML、网络地址、脚本或模型工具。
