# 中育 ToolDock 插件

当前宿主只支持 **Go 插件**：每个插件是一个独立的 Go 可执行文件，通过 stdio NDJSON
与宿主通信，宿主把节点树物化为 Flutter Widget。

- 运行时与 SDK：[sdk/go/tb](../sdk/go/tb)
- Go 示例：[go-example](go-example)
- 个人信息（Go 版）：[go-profile](go-profile)
- 获取用户名示例（Go 版）：[go-username-example](go-username-example)
- 方案说明：[docs/plugin_go_runtime_plan.md](../docs/plugin_go_runtime_plan.md)

## 打包

```powershell
.\tool\build_go_plugin.ps1 -Dir plugin\go-profile
```

插件包为 `.zytbplugin`（zip），包含：

```
manifest.json
static.json
bin/windows-amd64/plugin.exe
bin/arm64-v8a/plugin
```

- `manifest.json` 由 `plugin.json` 生成，`runtime` 固定为 `go`，`bin` 声明各平台二进制路径；
- `static.json` 由桌面端运行插件 `--declare` 生成（安装时宿主也会重新执行 declare）；
- Android 包必须自带 `static.json`，由 `pluginhost` 解压并执行 `bin/<abi>/plugin`；
- 主页等入口、页面与按钮全部由 Go 代码里的 `registry.Page` / `registry.Action` 声明。

## 个人信息宿主能力

Go SDK 提供 `ctx.Profile()`：

| 方法 | 说明 |
| --- | --- |
| `Get()` | 读取当前账号 zytbapi 个人资料 |
| `Update(map)` | 修改姓、名、头像地址 |
| `UploadAvatar()` | 让宿主选图并上传 OSS，返回头像 URL |

签名、登录 token 和 OSS 上传都在宿主 Dart 侧完成，插件不接触密钥。

## 历史

`plugin/example`、`plugin/profile`、`plugin/js-*`、`plugin/template*` 是旧版 EVC/Node 示例，
仅作迁移参考；当前宿主不再加载这些包。
