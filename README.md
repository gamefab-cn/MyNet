# 云梭 (MyNet)
<img width="1080" height="2340" alt="image" src="https://github.com/user-attachments/assets/2d0359c8-6b9b-470f-953a-23137ecf395e" />

<img width="1184" height="741" alt="image" src="https://github.com/user-attachments/assets/122e1457-24a4-4f91-9592-b5c405b5de09" />

轻量级代理客户端（当前版本 `v0.2.1`），界面使用 Flutter Desktop，主代理核心为 `sing-box`，配置全部以明文 JSON 便携保存。

## 范围与技术栈

| 项目 | 决定 |
| --- | --- |
| 平台 | 仅支持 Windows 10/11 / Android |
| 界面 | Flutter Desktop（Dart 3.14+，Skia 渲染） |
| 主核心 | sing-box `1.14.9` + Wintun `0.14.1` |
| 辅助核心 | mihomo `1.19.35`（按需作为本地 SOCKS5 上游承载 SSR / Hysteria v1） |
| 代理模式 | 系统代理（WinINet）与 TUN（UAC 按需提权） |
| 订阅格式 | 分享链接、Base64 编码订阅、Clash/Mihomo YAML（`proxies`） |
| 存储 | 完全明文的便携配置（`userdata/*.json`），不使用数据库和系统加密存储 |

支持节点协议：
- **原生 sing-box**：VLESS（含 Reality）、VMess、Shadowsocks、Trojan、Hysteria2、TUIC
- **经 mihomo 上游串联**：ShadowsocksR（SSR）、Hysteria v1

## 当前实现状态

已实现：

- 明文 JSON 配置仓库，带原子写入、`.bak` 备份、损坏文件隔离与自动恢复
- 分享链接、Base64 订阅与 Clash YAML 解析，逐行容错，跳过项生成报告
- 订阅下载、定时自动更新、节点稳定 ID 合并（保留收藏/启停状态）
- sing-box 与 mihomo 双核配置编译：系统代理或 TUN、规则/全局/直连模式、远程 DoH + TUN 下 `fake-ip` DNS、本地 `rule-set`（`.srs` / `.json`）
- 节点延迟测试：当前活动节点复用 Clash API；批量测速将原生 sing-box 节点合并到单个临时实例并发测试（失败时自动回退单节点探测）
- 核心进程管理与 Clash API 健康探测；启动前执行 `sing-box check` / `mihomo -t`
- 系统代理设置，保存用户原值，正常退出或异常重启后自动恢复
- TUN 提权助手：按需 UAC 启动、退后不保留常驻服务、心跳看门狗
- Kill Switch：TUN 核心异常退出或心跳超时时，由提权助手备份并启用 Windows 防火墙，添加全出站阻断规则 `MyNetKillSwitch`，解除或重连时恢复原状态
- 提权侧配置白名单二次校验（`ConfigGuard`），限制顶层字段、回环监听、本地规则集路径
- 新配置启动失败时自动回退到上一份可用配置（`runtime/last-good.*`）
- 应用更新检查与安装：强制 `https://` 清单与安装包 URL、SHA-256 校验、Inno Setup 静默安装
- Flutter 界面：主页、节点、订阅、路由（含规则集管理）、设置（含日志查看）
- 系统托盘图标与菜单（显示窗口、连接/断开、路由模式、退出）
- 单实例保护（数据目录排他文件锁）、登录后自动启动、日志脱敏

尚未实现或后续计划：

- 将 TUN 助手 IPC 从回环 HTTP + 状态文件迁移为带当前用户 ACL 的 Windows 命名管道
- 实时流量速率与活跃连接监控视图
- 界面内节点字段级编辑表单（当前支持导入/选择/删除/收藏，完整字段可直接编辑 `userdata/profiles.json`）
- Clash `proxy-providers` 远程展开
- 二进制与安装包代码签名
- 系统服务版 TUN 助手（当前按需 UAC，不常驻）

## 架构

```text
Flutter UI（普通用户权限）
  ├─ userdata/*.json             明文配置与本地 rule-sets/
  ├─ 分享链接 / Base64 / Clash YAML 解析
  ├─ 配置编译 → sing-box JSON（SSR/Hysteria1 额外编译 mihomo JSON）
  ├─ 普通模式：启动 sing-box（普通进程）+ 可选 mihomo 上游
  ├─ 系统代理：写入当前用户 WinINet 设置并保存原值
  └─ TUN 模式：UAC 启动 mynet-helper.exe
                     │
                     ▼
             mynet-helper.exe（管理员）
               ├─ 回环 HTTP + 随机 Bearer 令牌
               ├─ ConfigGuard 白名单校验（含本地 rule-set 路径校验）
               ├─ 启动/停止 sing-box TUN
               └─ 心跳超时或核心崩溃 → 停止核心 / 触发 Windows 防火墙 Kill Switch
```

- UI 永远以普通用户权限运行。
- TUN 助手仅在需要时通过 UAC 启动，退出时结束进程，不安装服务。
- 一次只运行一个活动节点和一个代理模式。切换到 TUN 会先清理系统代理；切回系统代理会先停止助手。

## 数据目录

默认数据目录是程序旁边的 `userdata/`；开发时可用环境变量 `MYNET_DATA_DIR` 覆盖。
（Flutter Windows 产物自身已经使用 `data/` 存放引擎资源，因此 MyNet 的便携目录命名为 `userdata/`。）

```text
userdata/
  settings.json          常规设置、代理模式、路由模式、端口、TUN、Kill Switch、更新设置
  profiles.json          节点（密码、UUID 等均为明文）
  subscriptions.json     订阅地址、User-Agent、更新间隔、最近错误
  routing.json           自定义路由规则的有序列表
  dns.json               远程 DoH、直连 DNS 与 fake-ip 设置
  rule-sets.json         本地规则集元数据
  rule-sets/             已下载的 .srs / .json 规则集文件
  updates/               已下载并校验的更新安装包
  runtime/               程序生成：sing-box.json、mihomo.json、last-good.*、helper.json、killswitch_state.json
  logs/                  core.log、mihomo.log、mynet.log
  backups/               预留
```

**安全提示：** 数据目录包含明文凭据。不要把它放进版本库、共享盘或公开备份。

## 构建与运行

前置条件：

- Flutter 3.50+（Dart 3.14+）
- Visual Studio 2022 Build Tools，含“使用 C++ 的桌面开发”工作负载和 Windows SDK

步骤：

```powershell
# 1. 准备 sing-box、Wintun，并编译 TUN 助手
powershell -ExecutionPolicy Bypass -File scripts\prepare_runtime.ps1

# 2. 获取依赖并构建
flutter pub get
flutter build windows --release

# 3. 把 core（sing-box、mihomo、wintun）和 mynet-helper.exe 放到可执行文件旁边
powershell -ExecutionPolicy Bypass -File scripts\stage_runtime.ps1 -Configuration Release

# 4. 启动
build\windows\x64\runner\Release\mynet.exe
```

开发调试时把 `Release` 换成 `Debug`。`flutter run -d windows` 也可以使用，但需要先把运行时文件放入对应的构建输出目录。
为了兼容远程桌面/虚拟化环境，Windows runner 显式禁用了 Impeller，使用 Skia 渲染器。

当前本地校验的运行时二进制：

- sing-box `1.14.9` windows-amd64，压缩包 SHA-256 `51fe912f6b357aca1863a747e9e521603c922fdc1557eecbef5f1271186c76f1`
- Wintun `0.14.1`，压缩包 SHA-256 `07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51`
- mihomo `1.19.35` windows-amd64-compatible（位于 `tooling/mihomo-1.19.35/`）

## 测试

```powershell
# 核心包：解析、双核编译、批量测速探针、sing-box check、ConfigGuard、规则集、更新服务、系统代理恢复、脱敏
cd packages\mynet_core
dart analyze
dart test

# Flutter 界面与流程测试（默认跳过需要本机服务或提权的端到端用例）
cd ..\..
flutter analyze
flutter test

# 端到端系统代理测试（需要本地 Shadowsocks 服务端和 HTTP 目标）
$env:MYNET_E2E='1'; flutter test test\controller_e2e_test.dart

# 端到端延迟测试（需要本地 Shadowsocks 服务端）
$env:MYNET_E2E_LATENCY='1'; flutter test test\latency_e2e_test.dart

# 端到端 TUN 测试（会短暂修改系统路由并弹出 UAC，除非已提权）
$env:MYNET_E2E_TUN='1'; flutter test test\tun_e2e_test.dart

# 端到端 Kill Switch 测试（会临时修改 Windows 防火墙并弹出 UAC，除非已提权）
$env:MYNET_E2E_KILLSWITCH='1'; flutter test test\killswitch_e2e_test.dart
```

早期 M0 验证记录见 [docs/verification.md](docs/verification.md)。

## 提权与安全边界

- 提权助手只接受 `127.0.0.1` 上的请求，并要求每次启动时随机生成的 Bearer 令牌。
- 助手在启动 sing-box 前通过 `ConfigGuard` 重新校验配置：只允许 `tun/mixed` 入站、受支持协议与回环 `socks` 出站、本机回环监听、数据目录内的本地 `rule_set`，不允许 `services`、`external_ui`、`log.output` 等。
- 助手有心跳超时：UI 消失后会自动停止核心并退出（启用 Kill Switch 时则阻断外网直至用户恢复）。
- 自动更新默认强制要求 `https://` 清单与安装包 URL，并在安装前强制校验 SHA-256。
