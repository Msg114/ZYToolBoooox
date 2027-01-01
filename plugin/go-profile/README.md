# 个人信息插件（Go 版）

从旧版 EVC 插件 `plugin/profile` 迁移，包 ID 保持 `com.zhongyu.toolbox.profile`。

- 页面：`profile`（个人信息）
- 入口：`Homepage:UserCard`（`replacesNative: true`）
- 读取/保存/上传头像：`ctx.Profile().Get()` / `Update(...)` / `UploadAvatar()`
- 支持 `windows-amd64` 与 Android `arm64-v8a`

打包：`.\tool\build_go_plugin.ps1 -Dir plugin\go-profile`
