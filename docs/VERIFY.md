# Dockit 0.8 验证说明

## 已执行

本轮使用 Linux、Swift 6.1.2、Chromium 和 GitHub Actions 托管的 Mac。下列测试相互独立。

| 检查 | 结果与限制 |
| --- | --- |
| `swift test -j 4` | 22 个测试通过。包括用量窗口、进程归并、插件校验、请求字段、影响分、静默约束、拒答与调用间隔 |
| macOS CI | Swift 编译、双架构合并、临时签名检查、DMG 校验及启动工具栏测量。详见 [Actions 日志](https://github.com/Geeprox/Dockit/actions/workflows/macos.yml) |
| `python3 Checks/native_bridge.py` | 隔离目录中的 DockitTabs 通过模拟 Chrome 消息、连接隔离、标题变更、一次性切换和回执检查 |
| `python3 Checks/browser.py` | 源码网页通过接手、暂缓、唤回、返回、热度、天气、表盘、桌面和模拟原生消息检查 |
| 独立 HTML | 在仅绑定回环地址的 HTTP 服务器上重跑同组检查。页面无脚本错误、控制台错误或意外网络请求。此项不覆盖 macOS 双击文件的系统行为 |
| 视觉与动作 | 见[视觉验收](../design-qa.md)。常规动效截图与减少动态效果下的操作测试分别检查 |

测试使用模拟数据，没有调用收费 API。托管 Mac 的启动测试不涵盖用户的真实账户、IDE、浏览器、辅助功能权限和多桌面配置。

## 复现

安装 Swift、Python 3、Playwright 及 Chromium 后在仓库根目录运行。使用系统 Chromium 时应能在命令行找到 `chromium`。也可运行 `python3 -m playwright install chromium` 安装 Playwright 的浏览器。

```sh
swift test -j 4
swift build --product DockitTabs
python3 Checks/native_bridge.py
python3 Checks/browser.py
```

独立文件可以放进单独的临时目录，避免意外提供其他文件。启动下面的服务器后，在另一终端运行 `python3 Checks/browser.py http://127.0.0.1:8774/`，结束后在服务器终端按 Control-C。

```sh
preview="$(mktemp -d)"
python3 script/export_local.py "$preview/index.html"
python3 -m http.server 8774 --bind 127.0.0.1 --directory "$preview"
```

## Mac 实机清单

1. 在测试账户里记录当前「桌面与程序坞」配置。先保留系统 Dock，运行 `./script/build_and_run.sh --verify`。核对默认不改壁纸，不显示网页样例，菜单栏可打开设置，透明区域能操作底下的应用。
2. 依次检查 1×、2×、缩放显示与两台显示器。测试跨空间、全屏视频、唤醒和显示器断开。当前实现选用系统屏幕列表的第一块屏幕。切换桌面只发送相邻方向。关闭辅助功能权限、禁用相关快捷键和抵达边界时都不应显示假成功。
3. 安装随包插件，在 IDEA 中尝试构建、取消和失败。再单独给有测试数据的应用写入 [idea.json](../Examples/idea.json)，变化至 100 后移除。试错误文件名、过期事件、应用退出。核对真实图标、菜单和焦点是否保持。
4. 连接测试 Codex 客户端。核对使用窗口、周上限、未知态和过期态。禁用后确认读取停止。触发连续三次单核 CPU ≥ 90% 或归并内存 ≥ 4 GiB 的采样，检查曲线出现、恢复、Option 对比和单击启动。
5. 使用专门的 Chrome 测试页。指定两个同名标签，只授权其中一个。测试改标题、移动到另一窗口、取消授权和重启扩展。关闭插件状态和通知标题，确认模型请求体没有相应字段。
6. 在同意 API 计费后再用专用密钥手动分析合成数据。核对拒答、超时、请求期间切换应用、短时间连续事件、清除密钥与重启。查看 API 耗时，另计从事件发生到接手位可点的时长。
7. 最后测试可选的「替换系统程序坞」。先确认能用菜单栏退出。比较勾选前、取消后、正常退出后、异常退出后和重新启动后的设置。若原设置未恢复，先停止测试。

## 恢复系统 Dock

替换前可用以下只读命令记录原值。键不存在时保留该事实，避免把自定义默认值误认为系统初始值。

```sh
defaults read com.apple.dock autohide
defaults read com.apple.dock autohide-delay
```

优先取消「替换系统程序坞」或从菜单退出 Dockit。异常退出后独立进程每两秒检查一次所有者。若仍未恢复，重新启动 Dockit 让它检查备份。在系统设置中检查「自动隐藏和显示程序坞」。如果需要手动核对，备份存放在 `app.dockit.dock` 的 `nativeDock.saved` 中。只恢复原有的两项，避免清空整个 `com.apple.dock` 偏好域。
