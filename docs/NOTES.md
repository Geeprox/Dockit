# 备忘录速记

这是可选扩展。打开「卡片库 → 更多工具」，点加号加入当前模式。

点铅笔开始写，也可以插入已授权的 Chrome 标签标题，或拖入选中的文字、HTTP(S) 网页链接。切到其他卡片再回来，会保留首行空行、选区和滚动位置。链接会保留查询参数，请核对是否含有敏感字段。确认内容后，点「交给备忘录」或按 ⌘↵，再到系统弹出的备忘录窗口里确认。支持换行、缩进和表情。长度上限是 4096 个 UTF-16 代码单元，部分表情会占用多个单元。过长的内容会被拒绝，Dockit 不会截断文字。

系统无法提供备忘录分享时，点「复制并打开备忘录」，再到目标笔记按 ⌘V 粘贴。复制成功后才会打开应用。也可以单独点「复制」或右上角的「打开备忘录」箭头。只有主动复制或剪切才会写入剪贴板。打开应用时，Dockit 不会发送任何草稿内容。

## 回执和隐私

- 只有 macOS 返回分享完成回执后，卡片才会清除对应的原稿。等待期间新写的内容应继续保留。分享回执无法证明 iCloud 已经同步。
- 取消、出错或等待两分钟未收到回执时会保留草稿。若结果未知，先检查备忘录，确认没有保存后再重试。有非空草稿时，从菜单栏退出会先询问，默认选择是「回到速记」。退出提示仅依赖一个布尔值，不记录正文。关机、强制退出和异常中止时无法保护草稿。请及时保存重要内容。
- Dockit 使用纯文本调用系统分享服务，不读已有笔记，不轮询剪贴板，不运行脚本，也不需要控制备忘录的自动化权限。备忘录账户和同步设置由 macOS 管理。

## 实现依据

通过 [NSSharingService](https://developer.apple.com/documentation/appkit/nssharingservice) 按服务名查找扩展，调用 `canPerform(withItems:)` 检查纯文本支持，最后由 [NSSharingServiceDelegate](https://developer.apple.com/documentation/appkit/nssharingservicedelegate) 接收结果。Apple 的[公开服务常量](https://developer.apple.com/documentation/appkit/nssharingservice/name)中没有备忘录的专用常量。扩展标识 `com.apple.Notes.SharingExtension` 可在 [ShareKit 配置清单](https://github.com/ProfileManifests/ProfileManifests/blob/master/Manifests/ManifestsApple/com.apple.ShareKitHelper.plist#L153)和 [PopClip 的备忘录扩展](https://github.com/pilotmoon/PopClip-Extensions/blob/master/source/Notes.popclipext/Config.ts#L21)中核对。若标识失效，Dockit 不会按显示名称猜测目标或自动改发其他应用。
