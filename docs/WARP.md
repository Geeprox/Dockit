# 从访达直达 Warp

这是可选扩展。打开「卡片库 → 更多工具」，点加号加入当前模式。项目和暂存夹里额外的终端按钮只在当前模式启用 Warp 卡片后显示。

把一个本机文件夹从访达拖到 Warp 卡片上，Dockit 会请求 Warp 在这个目录新建标签页。也可以在项目卡片里打开仓库根目录，或在暂存夹里打开文件的上级目录。这些操作都只使用一次，不会改动固定位置。

要反复进入同一目录，请在 Warp 卡片上用系统选择器固定一个文件夹。此后可用访达打开，或在 Warp 中新建标签页、窗口。取消选择会保留原位置。取消固定只删除 Dockit 的记录，文件夹里的内容不受影响。

## 路径与隐私

- 固定位置的路径、目录标识和随机 ID 保存在 Dockit 的本机偏好设置中。页面只收到文件夹短名称、随机 ID、可用状态和 Warp 安装状态。页面不能通过提交任意路径打开目录。
- Dockit 不查看访达当前选中的项目、窗口标题、终端历史或剪贴板。该功能不向模型发送信息。只有请求打开时，目标应用才会收到完整目录路径。
- 支持可访问的本机普通目录。网络卷、常见云盘目录、应用包、符号链接和带换行的路径会被拒绝。每次打开会核对设备、文件编号和创建时间。如果移动、替换了文件夹或重新挂载后标识发生变化，请重新选择。
- 只在主动选择目录时请求系统选择器的键盘焦点。打开前如果收到取消操作，或者检查结束时前台应用已改变，Dockit 会放弃本次请求。检查耗时达到四秒的请求不会再打开应用。

## 支持范围

Dockit 使用 [Warp 公开的目录链接](https://docs.warp.dev/terminal/more-features/uri-scheme/) `warp://action/new_tab` 和 `warp://action/new_window`，只有一个经过百分号编码的 `path` 参数。Dockit 不传入命令、脚本或启动配置，也不控制已有标签页。Warp 和用户的 shell 仍会按照各自的设置初始化会话。系统接受打开请求后，Dockit 无法核实终端最终所在的目录。

发送路径前，Dockit 通过 [Security.framework](https://developer.apple.com/documentation/security/secstaticcodecheckvalidity(_:_:_:)) 核对 Warp 可执行文件的签名、[稳定版应用标识](https://docs.warp.dev/terminal/settings/file-locations/) `dev.warp.Warp-Stable` 和[开发团队标识](https://github.com/Installomator/Installomator/blob/main/fragments/labels/warp.sh) `2BBY89MBSN`。这项检查不扫描全部应用资源。Dockit 通过 [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/open(_:withapplicationat:configuration:completionhandler:)) 指定该应用或系统访达。若只安装了预览版、找不到稳定版、签名校验失败或应用未声明支持 Warp 链接，仍可用访达打开固定目录。

## 在 Mac 上验收

1. 在本地创建一个名为 `项目 A+B & #1` 的空文件夹。固定后依次用访达、Warp 标签页和新窗口打开，检查三处的目录名。
2. 拖入另一个文件夹。确认新标签页使用该目录，原固定位置保留。拖入普通文件时应拒绝打开。
3. 将固定的文件夹改名，再在原地新建同名文件夹。旧入口应提示重新选择。重新固定后再次打开应成功。
4. 取消固定并重启 Dockit。确认旧入口没有恢复，两个文件夹都仍在原处。
