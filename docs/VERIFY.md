# Dockit 0.12 验证说明

## 0.12 增量检查

- `swift test -j 4` 覆盖 118 项，包括工程文件和行号范围、短期轨迹过期、本机学习与选择、Decisions 脱敏和拒答、Qoder 额度、Codex 窗口选择、同名群与主进程内存。
- `python3 Checks/context.py` 在 Chromium 和 Playwright WebKit 中用模拟桥接数据检查 72 点卡片、余量条上下各 9 点留白、16 个任务、工程返回、指针下按钮失效、直接打开会话与未知读数。
- `python3 Checks/attention.py` 区分无任务和忙碌两种宽度。默认尺寸下，Codex 只有额度时宽 90 点，任务入口出现后宽 202 点。仅更新优先级时，原入口保持在同一位置。
- 安装包 `--verify-layout` 在真实 WKWebView 中检查图标内没有水面、余量条尺寸及按行返回按钮。不会触发账户授权或打开真实工程。IDEA 实机焦点、真实账户和阿里钉控件结构要在用户设备上核对。

## 0.11 基线记录

本轮使用 Linux、Swift 6.1.2、Chromium、Playwright WebKit 26.5 和 GitHub Actions 托管的 Mac。下列测试相互独立。

| 检查 | 结果与限制 |
| --- | --- |
| `swift test -j 4` | Linux 上 109 项通过，含自动发现与手选的授权边界、候选排序、模型返回的紧急度和打扰时机、过期请求、静默约束、项目、许可及自选卡片 |
| macOS CI | [Intel Mac 上的原生检查](https://github.com/Geeprox/Dockit/actions/runs/52060762853) 覆盖三种读数同时出现、同高与无详情层。最终预览包以[标记构建](https://github.com/Geeprox/Dockit/actions/workflows/macos.yml)为准 |
| `python3 Checks/native_bridge.py` | 隔离目录中的 DockitTabs 通过模拟 Chrome 消息、连接隔离、标题变更、一次性切换和回执检查 |
| `node Checks/chrome.mjs` | 模拟 Chrome 标签、授权和窗口事件，运行真实扩展后台与已编译的本机桥。覆盖同名标签、排除站点、撤权、切换失败和候选数上限 |
| `python3 Checks/popup.py` | 用模拟扩展接口打开实际弹窗，在 Chromium / WebKit 中检查首次拒绝、再授权、站点排除和关闭 |
| `python3 Checks/attention.py` | 来源授权、输入与暂停、专注、自动排序、时机降级和四种工作状态 |
| `python3 Checks/signals.py` | 三类计数、确认和失效回执、误点保护、按住 Option 原位切换、接电恢复、窄屏和无二级浮层 |
| `python3 Checks/browser.py` | 源码网页通过接手、暂缓、唤回、返回、热度、天气、表盘、桌面和模拟原生消息检查。模拟 23 个入口在 1200 至 2560 点宽的显示区域间切换，检查主入口、溢出列表与卡片高度 |
| `python3 Checks/workbench.py` | 九张卡片与八种视口、应用匹配与独立授权、项目简称与各自编辑器、文件操作、历史筛选、回程签时钟、失效和重连 |
| `python3 Checks/daily.py` | 四款开发应用组合、折叠工具、撤销、速记来源与回执、粘贴容量、首行空行、选区与滚动位置、系统授权状态、目录 ID、Chrome 标题筛选与重连、Codex 双窗口与原位留签。4 种窗口宽度下共 36 次按下与抬起之间的目标变更 |
| `python3 Checks/targets.py` | 先把指针放在实际坐标，插入不同的应用、采样或回执后再按下或抬起。检查误点、焦点、拖动中退出、旧请求和失败重试 |
| 独立 HTML | Chromium 在回环地址、WebKit 通过 `file://` 直接读取导出文件，分别运行同组检查。无脚本错误、控制台错误或意外网络请求。此项不覆盖 macOS 双击文件的系统行为 |
| 视觉与动作 | 见[视觉验收](../design-qa.md)。常规动效截图与减少动态效果下的操作测试分别检查 |

测试使用模拟数据，没有调用收费 API。托管 Mac 的启动测试不涵盖用户的真实账户、IDE、浏览器、辅助功能权限和多桌面配置。

## 复现

安装 Swift、Node.js 20 或更高版本、Python 3、Playwright 及 Chromium 后在仓库根目录运行。使用系统 Chromium 时应能在命令行找到 `chromium`。也可运行 `python3 -m playwright install chromium` 安装 Playwright 的浏览器。

```sh
swift test -j 4
swift build --product DockitTabs
python3 Checks/native_bridge.py
node Checks/chrome.mjs
python3 Checks/popup.py
python3 Checks/attention.py
python3 Checks/signals.py
python3 Checks/browser.py
python3 Checks/workbench.py
python3 Checks/targets.py
python3 Checks/daily.py
```

独立文件可以放进单独的临时目录，避免意外提供其他文件。启动下面的服务器后，在另一终端分别给上面五个浏览器测试（从 `attention.py` 到 `daily.py`）追加参数 `http://127.0.0.1:8774/`，结束后在服务器终端按 Control-C。

```sh
preview="$(mktemp -d)"
python3 script/export_local.py "$preview/index.html"
python3 -m http.server 8774 --bind 127.0.0.1 --directory "$preview"
```

使用 WebKit 直接检查下载后可打开的单文件。以下命令不启动本地服务器。

```sh
python3 -m playwright install webkit
preview="$(mktemp -d)"
python3 script/export_local.py "$preview/index.html"
url="$(python3 -c 'from pathlib import Path; import sys; print(Path(sys.argv[1]).resolve().as_uri())' "$preview/index.html")"
for test in attention daily workbench targets browser; do
  DOCKIT_BROWSER=webkit python3 "Checks/$test.py" "$url" || exit 1
done
```

## 检查已经发布的 DMG

在 GitHub Actions 中选择「Dockit macOS → Run workflow」。可选 Apple Silicon 上的 `macos-15` 或 `macos-26`。只需构建和运行代码时保留标签与摘要为空。另测公开下载的版本时，一起填写 `release_tag` 和从发布记录核对过的 `dmg_sha256`。示例如下。

```sh
gh workflow run macos.yml --ref main -f mac=macos-26 \
  -f release_tag=v0.11.0-preview.3 \
  -f dmg_sha256="${DMG_SHA256:?请先核对并设置发布包的 SHA-256}"
```

检查会先比对公开文件的 SHA-256，验证磁盘映像，再只读挂载，复制到临时应用目录并卸载映像。随后核对标识、版本、签名和三个可执行文件的架构，再用 `--verify-layout` 实际启动。此流程不会发布版本。它不覆盖从浏览器下载所附加的隔离属性、Gatekeeper 首次打开提示和个人账户的权限交互。

## Mac 实机清单

1. 在测试账户里记录当前「桌面与程序坞」配置。先保留系统 Dock，运行 `./script/build_and_run.sh --verify`。核对默认不改壁纸，不显示网页样例，菜单栏可打开设置，透明区域能操作底下的应用。
2. 依次检查 1×、2×、缩放显示与两台显示器。测试跨空间、全屏视频、唤醒和显示器断开。当前实现选用系统屏幕列表的第一块屏幕。切换桌面只发送相邻方向。关闭辅助功能权限、禁用相关快捷键和抵达边界时都不应显示假成功。
3. 安装随包插件，在 IDEA 中尝试构建、取消和失败。再单独给有测试数据的应用写入 [idea.json](../Examples/idea.json)，变化至 100 后移除。试错误文件名、过期事件、应用退出。核对真实图标、菜单和焦点是否保持。
4. 连接测试 Codex 客户端。核对使用窗口、周上限、未知态和过期态。禁用后确认读取停止。触发连续三次单核 CPU ≥ 90% 或归并内存 ≥ 4 GiB 的采样，检查曲线出现、恢复、Option 对比和单击启动。
5. 使用专门的 Chrome 测试页。在手选模式只关注一个同名标签，再开启自动发现，核对已有、新开、排除站点、无痕和内部页。测试改标题、移动到另一窗口、撤销授权和重启扩展。在「智能接手」单独关闭 Chrome 来源，核对请求体不含浏览器标题。
6. 在同意 API 计费后再用专用密钥手动分析合成数据。核对拒答、超时、请求期间切换应用、短时间连续事件、清除密钥与重启。查看 API 耗时，另计从事件发生到接手位可点的时长。
7. 最后测试可选的「替换系统程序坞」。先确认能用菜单栏退出。比较勾选前、取消后、正常退出后、异常退出后和重新启动后的设置。若原设置未恢复，先停止测试。

### 自选卡片场景

全新安装时核对推荐组合中不出现速记、提醒事项和 Warp。手动添加后再升级，核对原布局保留。

- **备忘录**　分别拖一条网页链接和一段选中的报错到卡面和已展开的编辑框。用中文输入法，选中文字后粘贴超长内容并取消分享。确认旧稿完整、剪贴板不被主动改写。检查系统分享缺失时的复制并打开入口。带着草稿从菜单栏退出并选择「回到速记」，核对光标、选区和滚动位置。清空后再从菜单栏退出应直接关闭。
- **提醒事项**　测试拒绝、重新授权、外部勾选、断开、跨天、唤醒和撤销权限。今天全天与明天零点的提醒同时到期时，先显示今天。检查标题只在展开时显示。
- **Warp**　把大小调到 118%，拖一个名称含有空格和加号的文件夹。在新标签中手动核对当前目录。固定另一个目录，验证临时拖入和从暂存夹打开均不会覆盖固定项。

- **应用搭配**　在卡片库点「匹配本机应用」。查看是否只显示能核实的来源，与系统程序坞及正在运行的应用比对。分别检查无推荐、未授权、手动选择其他应用、会话内学习、退出再启动、用户已固定组合等状态。
- **同名目标**　添加两个同名本机仓库，分别给出简称，指定不同的编辑器。选择第二个项目，为第一个留签。核对每次实际打开的目录和编辑器。移走原目录并用同名目录替代，确认旧签失效或被拒绝。
- **中断再返回**　保留一个已授权标签，再接手新的另一项任务。检查自动留位不会覆盖已有目标。清空后重测，回到原应用。重复一次失败切换，确认未误清提醒。手动改走其他窗口时，记录实际落点。
- **最近会话**　把两条同名会话放入本机索引，再试结束、归档、断开、切换账户。最近会话与运行任务的数量应独立。关闭名称后确认旧搜索框和原签中的名称不再显示。
- **文件交接**　用一次性测试文件从访达拖入、拖出。中途替换、移动、撤销权限，核对失败处理。原文件应保留。测试系统剪贴板和不同应用的接收行为。
- **许可提示**　在测试项目中手动合并指定来源的 hooks。依次触发同一轮重复、用户已处理、点击忽略、开始新一轮、迟到的结束事件、超时和停用。检查辅助程序不会替用户作答。

## 恢复系统 Dock

替换前可用以下只读命令记录原值。键不存在时保留该事实，避免把自定义默认值误认为系统初始值。

```sh
defaults read com.apple.dock autohide
defaults read com.apple.dock autohide-delay
```

优先取消「替换系统程序坞」或从菜单退出 Dockit。异常退出后独立进程每两秒检查一次所有者。若仍未恢复，重新启动 Dockit 让它检查备份。在系统设置中检查「自动隐藏和显示程序坞」。如果需要手动核对，备份存放在 `app.dockit.dock` 的 `nativeDock.saved` 中。只恢复原有的两项，避免清空整个 `com.apple.dock` 偏好域。
