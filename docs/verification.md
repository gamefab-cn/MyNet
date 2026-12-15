# M0 验证记录

日期：2026-12-15

环境：

- Windows 11 24H2
- Flutter 3.50.3 / Dart 3.14.3
- sing-box 1.14.9 windows-amd64
- Wintun 0.14.1

## 自动测试

```powershell
cd packages\mynet_core
dart analyze
dart test
```

结果：`No issues found!`，35 个测试全部通过。

覆盖内容：

- 分享链接解析：VLESS（含 Reality）、VMess、Shadowsocks、Trojan、Hysteria2、TUIC
- Base64 订阅解析与逐行容错
- 不支持协议（SSR、Hysteria v1）的跳过与报告
- 配置编译与 `ConfigGuard` 白名单校验
- 生成配置逐个执行真实 `sing-box check`（六种协议 × 系统代理/TUN、规则/全局/直连）
- 明文 JSON 仓库读写、损坏文件备份恢复与隔离
- 系统代理原值保存、恢复与异常退出校正
- 订阅更新时的稳定 ID 与用户元数据保留
- 日志脱敏

```powershell
flutter analyze
flutter test
```

结果：`No issues found!`，默认测试通过。

## 端到端验证

本机启动了一个本地 Shadowsocks 测试服务（127.0.0.1:18388）与本地 HTTP 目标（127.0.0.1:18080）。

### 系统代理

命令：`$env:MYNET_E2E='1'; flutter test test\controller_e2e_test.dart`

结果：通过。

- AppController 编译配置并通过 CoreManager 启动真实 sing-box
- 系统代理设置为 `127.0.0.1:18081`
- curl 经混合代理访问本地目标，返回 `mynet-local-e2e-ok`
- 断开后系统代理恢复为测试前状态（ProxyEnable=0，保留原有 ProxyServer 字符串）

### TUN

命令：`$env:MYNET_E2E_TUN='1'; flutter test test\tun_e2e_test.dart`

结果：通过（约 11 秒）。

- AppController 选择 TUN 模式并启动 `mynet-helper.exe`
- 助手校验配置后启动 sing-box TUN
- 心跳保持连接，`curl https://example.com` 返回 200
- 断开后 `Get-NetAdapter` 中不再存在 MyNet 网卡，`mynet-helper.exe` 进程消失
- 系统代理未残留

### 单实例

发布版连续启动两次：

- 第一个进程保持运行
- 第二个进程立即退出，退出码 0
- 系统中同时只有一个 `mynet.exe`

## 说明

- 本环境的桌面截图工具对最小的 Flutter 探针页面也只返回纯白图像，因此界面视觉验证改用
  Flutter widget test 的完整布局检查与交互驱动；真实窗口可正常创建并由测试验证。
- 初始方案中的命名管道尚未实现，当前助手使用回环 HTTP + 随机令牌 + 状态文件。
- 当前默认 DNS 为仅 IPv4 的远程 DoH 经代理访问，TUN 下应用 DNS 由 TUN 劫持；未实现 fake-ip。
