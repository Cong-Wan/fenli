# fenli iOS 签名到期处理流程

版本 1.0 · 真机签名续期与安装流程

## 适用场景

iPhone 上 fenli app 无法启动，提示签名过期、未受信任开发者，或 devicectl 启动报
`invalid code signature ... profile has not been explicitly trusted by the user`。

触发词：用户说"签名到期了"即按本文档执行。

## 关键参数

| 项 | 值 |
| --- | --- |
| 项目路径 | 项目根目录 |
| Xcode 工程 | fenli.xcodeproj |
| Scheme | fenli |
| Team ID | Xcode 工程的 `DEVELOPMENT_TEAM` |
| 签名证书 | 开发团队对应的 Apple Development 证书 |
| Bundle ID | com.wilbur.fenli |
| 目标设备 | `xcrun devicectl list devices` 中在线且已配对的 iPhone |
| 账号类型 | 免费 Apple ID 个人团队 |
| Profile 有效期 | 7 天（TimeToLive = 7） |

账号为免费个人团队，profile 每 7 天过期，到期后 app 打不开属预期现象，重新签名安装即可恢复，无需修改代码。

## 处理步骤

### 1. 重新构建并签名

必须带 `-allowProvisioningUpdates`，否则因 bundle ID 变更或 profile 缺失导致构建失败。

在项目根目录执行，先确认目标 iPhone 在线且已配对。将实际 UDID 填入 `deviceUdid`，后续命令在同一个终端运行。

```bash
xcrun devicectl list devices
deviceUdid='<目标 iPhone 的实际 UDID>'
xcodebuild -project fenli.xcodeproj -scheme fenli -sdk iphoneos \
  -destination "id=$deviceUdid" \
  -configuration Debug \
  -derivedDataPath build/deviceInstall \
  -allowProvisioningUpdates build
```

构建产物路径：`build/deviceInstall/Build/Products/Debug-iphoneos/fenli.app`

### 2. 安装到设备

```bash
xcrun devicectl device install app \
  --device "$deviceUdid" \
  build/deviceInstall/Build/Products/Debug-iphoneos/fenli.app
```

### 3. 手机端信任开发者（首次或证书变更后必需）

免费个人团队签名安装后，iOS 要求手动信任一次开发者证书，否则启动被拒绝。

操作路径（iPhone 上）：

1. 设置
2. 通用
3. VPN与设备管理
4. 开发者 App 分组下找到本次签名所用的 Apple Development 开发者账号
5. 点进去，点信任，弹窗确认

信任选项仅在 app 被尝试打开后出现。若设置中无该条目，先在桌面点一次 app 图标触发弹窗，弹窗上的"设置"按钮可直接跳转。

### 4. 启动验证

```bash
xcrun devicectl device process launch \
  --device "$deviceUdid" com.wilbur.fenli
```

启动成功即完成。仍报信任错误则回到第 3 步确认已完成信任操作。

## 故障对照

| 报错 | 原因 | 处理 |
| --- | --- | --- |
| No profiles for 'com.wilbur.fenli' were found | 缺少 `-allowProvisioningUpdates` 或 bundle ID 变更 | 加参数重新构建 |
| errSecInternalComponent（CodeSign 失败） | 钥匙串状态异常 | 重跑构建，必要时重启 Xcode |
| profile has not been explicitly trusted by the user | 设备未信任开发者证书 | 执行第 3 步手动信任 |
| app 打开提示签名已过期 | 7 天 profile 到期 | 从第 1 步重新执行 |

## 备注

- spctl 对开发签名 app 报 rejected 属正常，不代表签名损坏，以 codesign --verify 与设备实际启动为准。
- 设备 UDID 可能变化，执行前用 `xcrun devicectl list devices` 确认目标设备在线且已配对。