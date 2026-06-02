# QCode Scanning Gun App

中文版。英文版请看 [README.md](README.md)。

这是一个使用 Flutter 编写的局域网条码扫描 / 接收应用。

应用包含两个角色：

- `scanner`：Android 扫码模式。使用摄像头识别一维码或二维码，并把识别结果通过局域网发送出去。
- `receiver`：Linux / Windows 桌面接收模式。通过 HTTP 接收扫描结果，复制到剪贴板，并尽量粘贴到当前聚焦窗口。

## 功能

- 通过 UDP 在同一子网内发现设备。
- 通过 HTTP 传输扫码结果。
- 扫码端会自动选择可用接收端。
- Android 上保留一个大号手动发送按钮，类似拍照键。
- 桌面端接收后先复制到剪贴板，再尝试执行系统粘贴快捷键。

## 当前端口

- 发现端口：UDP `44555`
- 接收 HTTP 端口：TCP `47222`

如果 `47222` 被占用，接收端会自动切换到临时端口，并广播真实端口。

## 运行环境

- 使用 FVM 管理 Flutter SDK。
- Android 设备和桌面接收端必须在同一局域网内。
- Android 需要摄像头权限。
- Linux 需要能正常显示 Flutter 窗口的桌面会话。

## 运行

建议所有 Flutter 命令都通过 FVM 执行：

```bash
fvm flutter pub get
fvm flutter run -d linux
fvm flutter run -d <android-device-id>
```

查看已连接设备：

```bash
fvm flutter devices
```

## 使用步骤

1. 在 Linux 或 Windows 上启动桌面端。
2. 保持桌面端处于 `receiver` 模式。
3. 在 Android 上启动扫码端。
4. 等待发现接收端。
5. 把摄像头对准条码或二维码。
6. 点击大号发送按钮，把识别结果发出去。

## 常见问题

- 如果 Android 找不到接收端，先确认两台设备在同一个局域网内，并且桌面端仍在运行。
- 如果发送成功但桌面没有粘贴结果，检查当前焦点窗口是否可接受粘贴。
- 如果切换 Flutter 版本后 Android 构建失败，清理生成产物，并用对应的 FVM SDK 重新构建。
- 如果 Linux / Windows 布局有变化，确认 `android/`、`linux/`、`windows/` 下的 runner 文件仍然和当前 Flutter 工具链匹配。

## 实现说明

- Linux 接收端启动时不会阻塞 UI，会先绑定真实端口，再对外广播。
- 发现报文里会带上接收端主机和真实绑定端口。
- Android 会申请 Wi-Fi multicast lock，避免局域网发现包被系统丢掉。
- 扫码端的手动发送按钮放在摄像头预览下方，避免遮挡取景画面。
