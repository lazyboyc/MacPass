# KeePass 自动输入兼容性

按 [KeePass Auto-Type](https://keepass.info/help/base/autotype.html) 及其链接的
[Placeholders](https://keepass.info/help/base/placeholders.html) 实现。自动输入编辑器提供分组的可点击占位符表，可将占位符或参数示例插入光标位置；选中文本时替换选区。自定义字段名区分大小写，标准占位符和按键名不区分大小写。

编辑窗口为 760 × 640，序列编辑框和占位符表均可滚动。占位符表紧凑分为默认字段、自定义字段、组合基础键、特殊键、其它占位符和插件占位符；自定义字段取自当前条目的字段名，不显示字段值。点击“设置自动输入序列”（或 Command-Return）保存到当前条目或所选窗口关联，取消时保留原序列。

搜索框按占位符名称、功能说明和分类实时过滤，忽略大小写，空格分隔的多个关键词需同时匹配。清空搜索即可恢复完整列表；搜索不会修改正在编辑的序列。右键单击占位符可直接查看功能说明、参数提示及 macOS 兼容性差异，悬停时也会显示相同说明。搜索和查看说明不会展开字段值、生成密码、消耗 OTP 或执行命令。

占位符右键菜单仅包含功能说明、“复制”和“插入”，不追加系统“服务”菜单。“复制”将占位符原文写入剪贴板；“插入”将原文插入序列编辑框的光标位置，或替换选区，两者均不会展开占位符。

## 全局自动输入搜索小窗

当目标窗口没有匹配的条目时，全局热键会显示手动搜索小窗。在“设置 → 通用 → 自动输入搜索小窗：可搜索字段”中，可分别勾选标题、用户名、网址、标签、备注、分组名称、自定义字段和密码。默认仅启用标题、用户名、网址、标签，保持原有行为。更改立即保存，已打开的小窗也会刷新搜索结果。

勾选的字段以“或”关系匹配，忽略大小写和变音符号，搜索首尾空白会被忽略。分组名称指条目所在的直接父分组；自定义字段搜索字段名及原始值，包括受保护值，不展开占位符或生成 OTP。密码和自定义字段搜索默认关闭，开启后敏感内容可能通过匹配结果被推断，但不会作为搜索结果明文显示。全部取消勾选时，非空查询不会匹配条目；清空查询仍列出所有符合自动输入条件的条目。

这些设置独立于“集成”里的窗口匹配选项及主窗口的数据库搜索，不改变自动输入候选资格、序列或键盘操作。

## 字段及变量

| 类别 | 支持的语法 |
| --- | --- |
| 条目字段 | `{TITLE}`、`{USERNAME}`、`{PASSWORD}`、`{URL}`、`{NOTES}`、`{S:Name}`、`{UUID}`、`{REF:…}` |
| URL 组成部分 | `{URL:RMVSCM}`、`{URL:SCM}`、`{URL:HOST}`、`{URL:PORT}`、`{URL:PATH}`、`{URL:QUERY}`、`{URL:USERINFO}`、`{URL:USERNAME}`、`{URL:PASSWORD}` |
| URL 基础值 | `{BASE}` 和同样的 `{BASE:…}` 组成部分；自动输入以条目的 URL 为基础值 |
| 分组 | `{GROUP}`、`{GROUP_PATH}`、`{GROUP_NOTES}`、`{GROUP_SEL}`、`{GROUP_SEL_PATH}`、`{GROUP_SEL_NOTES}` |
| 数据库文件 | `{DB_PATH}`、`{DB_DIR}`、`{DB_NAME}`、`{DB_BASENAME}`、`{DB_EXT}`；`DB_NAME` 是带扩展名的文件名 |
| 系统环境 | `{APPDIR}`、`{ENV_DIRSEP}`、`{ENV_PROGRAMFILES_X86}`、`%VARIABLE%`；环境变量取自 MacPass 进程 |
| 浏览器 | `{EDGE}`、`{FIREFOX}`、`{GOOGLECHROME}`、`{INTERNETEXPLORER}`、`{OPERA}`、`{SAFARI}`；解析已安装的 macOS 应用可执行文件路径，未安装则为空 |
| 日期时间 | `{DT_SIMPLE}`、`{DT_YEAR}`、`{DT_MONTH}`、`{DT_DAY}`、`{DT_HOUR}`、`{DT_MINUTE}`、`{DT_SECOND}`，以及对应的 `{DT_UTC_…}` |
| OTP 及选择 | `{HMACOTP}`、`{TIMEOTP}`、`{TOTP}`、`{PICKFIELD}`、`{PICKCHARS}`、`{PICKCHARS:Field:Options}` |
| 剪贴板 | `{CLIPBOARD}`、`{CLIPBOARD-SET:/Text/}`，也接受 `{CLIPBOARD-SET:Text}` |
| 文本处理 | `{C:Comment}`、`{T-CONV:/Text/Type/}`、`{T-REPLACE-RX:/Text/Search/Replace/}` |
| 新密码 | `{NEWPASSWORD}`、`{NEWPASSWORD:/Profile/}`、`{NEWPASSWORD:/~/}`，以及 `#` 模式配置 |
| 外部命令 | `{CMD:!CommandLine!M=C,O=1,W=1!}`；参数可使用不出现在内容中的其他分隔符 |

日期值在一次展开中使用同一个时间点，使用公历；`DT_SIMPLE` 是年月日时分秒连续排列的 14 位数字。URL 查询字符串包含开头的 `?`。

`T-CONV` 支持 `Upper/U`、`Lower/L`、`Base64`、`Hex`、`Uri`、`Uri-Dec`、`Raw`。
转换和正则替换参数可嵌套其他占位符。正则使用 macOS 的 ICU 引擎，支持 `$1` 等捕获组替换，但不保证兼容所有 .NET 特有正则语法。

`NEWPASSWORD` 在一次自动输入中只生成一次，并保留原密码供 `{PASSWORD}` 使用；生成时保存条目历史并更新条目密码。普通配置名按 KeePass 的“未知配置使用默认配置”规则回退到 MacPass 的默认生成设置，因为 MacPass 没有 KeePass 命名生成器配置库。`~` 根据原密码推导字符类别和长度；`#` 支持 KeePass 模式字符、反斜线转义、`{n}` 重复、自定义字符集及 `R=1` 打乱。例如：

```text
{PASSWORD}{TAB}{NEWPASSWORD:/#/uldA{17}/R=1/}{TAB}{NEWPASSWORD}{ENTER}
```

`HMACOTP` 只在实际引用时递增计数器，同一次展开的重复引用使用同一个值。预览隐藏密码和受保护字段，不生成密码、不消耗 OTP、不执行命令、不写剪贴板。

## 按键及动作

支持官方列出的导航键、编辑键、功能键和数字小键盘，包括 `INSERT/INS`、`APPS`、`BREAK`、`NUMLOCK`、`PRTSC`、`SCROLLLOCK`、`ADD`、`SUBTRACT`、`MULTIPLY`、`DIVIDE`、`NUMPAD0`–`NUMPAD9`。保留现有的 `F1`–`F19` 支持。

支持 KeePass 2.x 字符转义 `{+}`、`{%}`、`{^}`、`{~}`、`{(}`、`{)}`、`{[}`、`{]}`、`{{}`、`{}}`，以及已有的 KeePass 1.x 命名转义和新增的 `{AT}`。采用 KeePass 2.x 的普通 `@` 字符语义；不将裸 `@` 解释为 KeePass 1.x 的 Windows 修饰键。

| 动作 | 行为 |
| --- | --- |
| `+`、`^`、`%` | Shift、Control、Option 修饰下一个按键；保留“以 Command 替代 Control”的设置 |
| `{TAB 5}`、`{a 5}` | 重复按键；单项最多 10000 次 |
| `{DELAY X}` | 等待 X 毫秒；沿用单项最多 60 秒的限制 |
| `{DELAY=X}` | 设置后续键间延迟，`{DELAY=0}` 可清除 |
| `{CLEARFIELD}` | 清空当前单行输入框 |
| `{VKEY X}`、`{VKEY X F}` | 将 Windows 虚拟键码转换为 macOS 键码，支持 `E/N` 和 `D/U` 标志；未知键码或互斥标志中止序列 |
| `{APPACTIVATE WindowTitle}` | 通过辅助功能 API 激活标题匹配的窗口，并将后续输入目标切换到该应用；失败时中止输入 |
| `{BEEP X Y}` | 生成频率为 X Hz、持续 Y 毫秒的声音；频率范围 37–32767 Hz，最长 60 秒 |

字段展开产生的 `{TAB}`、`+` 等内容按文本输入。只有显式 `T-CONV:…/Raw/` 会把展开内容重新解释为自动输入语法。虚拟键保持状态会在结束或因失焦中止时释放。

## macOS 差异

- Windows 键对应 Command，右 Windows 键对应右 Command。Insert 对应 Help，Num Lock 对应 Clear，Print Screen、Scroll Lock、Break 分别对应 Apple PC 键盘的 F13、F14、F15 键位；这些键不实现 Windows 的截图、滚动锁定等系统行为。
- `VKEY` 的 `E/N` 主要用于区分主 Enter 和小键盘 Enter；macOS 不使用 Windows 的扩展扫描码标志。支持常用字符、编辑、导航、功能、修饰和小键盘键码，不承诺映射 Windows 的全部 OEM 或硬件专属键码。
- `CMD` 的命令行使用 macOS `/bin/sh`。`M=C` 可捕获标准输出，`M=S` 可运行命令或使用 `/usr/bin/open` 打开文档和应用；`W=0` 不等待，`O=0` 忽略输出。`WS=H` 对打开文档/应用使用后台隐藏选项；其余窗口样式由目标应用决定。`V=Open/Print` 可用于文档，Windows 的 `RunAs` 等动词不受支持。
- `{PASSWORD_ENC}` 依赖 Windows DPAPI，macOS 无法生成可互操作的结果。使用它会在执行前显示错误并中止序列。
- 未安装的 Windows 专属浏览器返回空字符串；`ENV_PROGRAMFILES_X86` 沿用本项目映射到用户应用目录的行为。

窗口激活和键盘事件需要 macOS 辅助功能权限。自动化测试覆盖解析、展开和命令对象；实际窗口切换、键盘投递与声音播放需要在目标应用中验证。

## 验证

在“设置 → 通用”开启“关闭窗口时保留数据库，并驻留菜单栏”（默认关闭），点击数据库窗口的 × 或按 Command-W 将仅隐藏窗口，不关闭数据库，也不主动锁定。数据库未锁定时，全局热键仍可搜索和自动输入；已锁定时仍需先解锁。睡眠、空闲等自动锁定设置继续生效。

菜单栏钥匙图标提供显示窗口、打开数据库、锁定所有数据库、关闭所有数据库、设置和退出。点击 Dock 图标也可恢复保留的数据库窗口；关闭该选项时，会恢复被它隐藏的窗口。隐藏不会替代保存，未保存的更改仍然保留；菜单栏“关闭所有数据库”和“退出”沿用系统的保存确认流程。此选项不隐藏 Dock 图标，也不改变其他设置窗口的关闭行为。

```sh
./tools/macpass test -parallel-testing-enabled NO \
  -only-testing:MacPassTests/MPTestAutotype \
  -only-testing:MacPassTests/MPTestAutotypeDelay/testLocalDelayCommands \
  -only-testing:MacPassTests/MPTestAutotypeDelay/testGlobalDelayCommands \
  -only-testing:MacPassTests/MPTestPickcharsParser
```

旧的 `testDelayExecution` 使用恰好等于等待时间的超时阈值，可能因调度开销而失败，未纳入上述语法回归命令。
