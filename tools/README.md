# MacPass 本地编译与调试

使用 `xcode-select -p` 选中的完整 Xcode。本机已用 Apple Silicon、Xcode 27.2 和 macOS SDK 27.2 验证。也可以通过 `DEVELOPER_DIR` 为单次命令选择另一套 Xcode。

在仓库根目录执行以下命令。首次运行或更新 `Cartfile.resolved` 后，先执行 `prepare`。

```sh
./tools/macpass prepare
./tools/macpass build
./tools/macpass test -parallel-testing-enabled NO
./tools/macpass debug
```

`prepare` 初始化 `DDHotKey`，将 Carthage 0.40.0 解包到 `tools/bin/`，并按 `Cartfile.resolved` 准备依赖。脚本只编译 macOS scheme，将 framework 放到 Xcode 工程使用的 `Carthage/Build/Mac/`。依赖的本地补丁将 TransformerKit 的旧 Darwin 模块导入换成对应的头文件导入。部署目标取工程原设定 10.13 与当前 SDK 支持的最低版本中较高的一个，Xcode 27.2 使用 12.0。

Debug 应用位于 `build/DerivedData/Build/Products/Debug/MacPass.app`，构建和测试日志位于 `build/logs/`。Carthage 还会使用 macOS 的用户缓存目录。Debug 版采用 ad-hoc 签名和单独的 Bundle ID `com.hicknhacksoftware.MacPass.localdebug`，有自己的偏好设置和权限记录。

## 使用自己的开发证书

默认的 ad-hoc 签名没有 Touch ID 密钥存储所需的钥匙串权限。若要使用 Touch ID，在 Xcode 中配置好 Apple Development 证书及其私钥，再创建本机专用的 `tools/LocalSigning.xcconfig`：

```xcconfig
CODE_SIGN_IDENTITY = Apple Development
CODE_SIGN_STYLE = Automatic
CODE_SIGN_ENTITLEMENTS = $(SRCROOT)/MacPass/MacPass.entitlements
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

将 `YOUR_TEAM_ID` 替换为证书所属的团队标识，然后运行 `./tools/macpass build`。该文件已加入 Git 忽略规则，不提交个人团队配置；`LocalDebug.xcconfig` 会在文件存在时自动加载它。需要更新描述文件时，可运行 `./tools/macpass build -allowProvisioningUpdates`，由 Xcode 使用已配置的开发者账户管理签名。

开发签名版仍使用相同的 Debug Bundle ID。选择“持久保存密钥”，使用主密码（及所需密钥文件）成功解锁一次后，下次打开该数据库时，会在窗口显示并获得焦点后优先提示 Touch ID；未保存密钥或已禁用 Touch ID 时直接输入数据库密码。Touch ID 失败、不可用或取消后会回到数据库密码输入，不会自动反复弹出验证，仍可点击指纹按钮手动重试。已保存的密钥无法解锁数据库（例如主密码已更改）时，也会回到密码输入。自动锁定、手动锁定或后台文件刷新不会立即触发自动 Touch ID，避免刚锁定就提示解锁；之后可点击指纹按钮或再次按全局自动输入热键发起验证。

更换签名后，系统可能要求重新授予钥匙串、辅助功能或屏幕录制访问权限。仅验证签名通过或模拟测试通过不能确认实际指纹解锁成功，仍需在本机完成一次保存、关闭和重新打开密码库的验证。

## 调试全局自动键入

自动输入变量、按键、命令及 macOS 差异详见 [KeePass 自动输入兼容性](AUTOTYPE.md)。

运行 `./tools/macpass debug` 进入 LLDB 后，可以给快捷键回调和匹配逻辑设置断点。

```text
breakpoint set --name '-[MPAutotypeDaemon _didPressHotKey]'
breakpoint set --name '-[MPAutotypeDaemon _autotypeContextForDocuments:withEnvironment:]'
run
```

在 Debug 版的「设置 → 集成」开启全局自动键入，并按「自动键入诊断」检查辅助功能和屏幕录制权限。如果正式版同时运行，给 Debug 版设置另一组全局快捷键以避免冲突。

## 当前测试结果

整套 XCTest 可运行。当前分支共运行 26 个测试，21 个通过，5 个测试用例共报告 7 处失败。失败涉及旧版 `.kdb` 测试传入了字符串而调用接口要求 `KPKCompositeKey`、搜索测试中的 `XCTFail` 占位、自动键入延迟测试超时，以及插件版本比较。可在 `build/logs/test.log` 查看详情，也可通过以下命令单独执行已通过的自动键入测试。

```sh
./tools/macpass test -only-testing:MacPassTests/MPTestAutotype
```
