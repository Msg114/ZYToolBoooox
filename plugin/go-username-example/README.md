# 获取用户名示例（Go 版）

从旧版 EVC 插件 `plugin/example` 迁移，包 ID 保持 `com.zhongyu.toolbox.example.username`。

- 页面：`home`
- 入口：`Homepage:Menu`
- 通过 `ctx.HTTP()` 调用宿主代理的 `User/GetInfoAsync`，读取 `result.userName`

打包：`.\tool\build_go_plugin.ps1 -Dir plugin\go-username-example`
