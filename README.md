# Magisk-ADB-TCP-5555

Magisk 模块：**开机自动让 `adbd` 监听 5555 端口**，免去每次重连都要插线跑一遍 `adb tcpip 5555`。

**[下载最新版](https://github.com/qzrsa/Magisk-ADB-TCP-5555/releases/latest)** · 当前版本 **v2.0.0**

![release](https://img.shields.io/github/v/release/qzrsa/Magisk-ADB-TCP-5555?label=release)
![license](https://img.shields.io/github/license/qzrsa/Magisk-ADB-TCP-5555)
![platform](https://img.shields.io/badge/Magisk%20%7C%20KernelSU%20%7C%20APatch-supported-00AF9C)

| | |
|---|---|
| 适用 | Magisk 20.4+ / KernelSU / APatch |
| 实现 | 纯 `system.prop` 属性注入，adbd 首次启动即为 TCP 模式，**全程零重启** |
| 传输 | **明文 TCP**，无加密、默认免认证 |
| 副作用 | 无。USB 调试连接不受影响（不会因重启 adbd 而断开） |

> ⚠️ 本模块是**内网工具**，默认关闭 adb 认证。需要放到公网时请改用安全向版本
> [**Magisk-ADB-TLS**](https://github.com/qzrsa/Magisk-ADB-TLS)（TLS + 配对证书，端口仍是 5555）。

---

## 特性

- **零重启**：不需要 `stop adbd` / `ctl.restart adbd`，开机后 adbd 天生就是 TCP 模式
- **无权限依赖**：开机主链路不依赖 init 服务控制接口，不依赖任何 SELinux 放行规则
- **免 RSA 授权**（默认开，可删两行关闭）：任何电脑 `adb connect` 后无需在手机上点"允许调试"
- **兜底复检**：开机后自动查一次端口，仅在异常时才介入（正常情况不打扰）
- **运行日志**：`/data/adb/modules/adb_tcp5555/adb_tcp.log`
- **免重启重应用**：管理器模块卡片的「操作」按钮（需 Magisk 27+）
- **卸载清理**：卸载自动还原为纯 USB 模式

---

## 原理：为什么用 `system.prop` 而不是开机脚本

`service.adb.tcp.port` 是 AOSP `init.rc` 里的一条 property trigger：

```
on property:service.adb.tcp.port=*
    restart adbd
```

所以只要在 **adbd 被 init 第一次拉起之前**把这个属性写进 property area，adbd 一出生就跑在 TCP 模式，根本不需要事后重启它。

`system.prop` 正是干这个的：Magisk 在 **post-fs-data 阶段**用 `resetprop` 逐行注入，此时机早于绝大多数 system service 首次启动。这也是它能够覆盖 `ro.` 只读属性的原因。

对比常见的「写个 `service.sh` 等开机完成再改」的写法：

| 维度 | `service.sh` 方案 | **`system.prop` 方案（本模块）** |
|---|---|---|
| 注入时机 | `late_start` + 等 `sys.boot_completed=1` | post-fs-data，**早于 adbd 首次启动** |
| adbd 重启次数 | ≥ 1（USB 侧必断一次） | **0** |
| 生效延迟 | 开机后 25~40 秒 | 无（开机即 TCP） |
| 权限依赖 | 需 `ctl.restart adbd` 或 `stop/start` 放行 | 无，纯属性写入 |
| 稳定性来源 | 靠重试循环兜 | 属性本身在开机早期就位 |

### 实测实据

在一台 Galaxy Z Fold5（OneUI 14 / Android 14 / Magisk 30.6）上：

```console
$ getprop ro.boottime.adbd
10090146765                    # ns，即开机第 10.09 秒 adbd 首次启动
$ cat /proc/uptime
51634.20                       # 已开机 14.34 小时

$ netstat -ltn | grep 5555
tcp6  0  0  [::]:5555  [::]:*  LISTEN
```

`ro.boottime.adbd` 是**只读**属性且只记录 adbd **首次**启动时间。开机 14 小时后它仍停在 10.09 秒 —— 说明 adbd 在整个开机周期内**一次都没被重启过**，而 5555 端口一直在监听。

本模块的属性组合参考了社区模块 `adbd_tcpip_unsec`，两者 `system.prop` 语义逐行一致；差异只在工程化外围（兜底复检 / 日志 / 操作按钮 / 卸载清理）。

---

## 安装

1. 从 [Releases](https://github.com/qzrsa/Magisk-ADB-TCP-5555/releases/latest) 下载 `adb_tcp5555-v2.0.0.zip`
2. Magisk / KernelSU / APatch 管理器 → 模块 → 从本地安装 → 选择该 zip
3. **重启手机**（`system.prop` 只在 post-fs-data 阶段注入）

> 若你已装有 `adbd_tcpip_unsec` 等同类模块，**请先卸载它**再装本模块，避免功能冗余、排查困难。
>
> 若你已装有本仓库的 TLS 版本 `adb_tls5555`，**两者互斥**：它会在启动时清除 `service.adb.tcp.port`，同时启用只会得到随机结果。

模块未内置 `updateJson` 在线更新源，升级请重新下载 zip 覆盖安装（模块数据与日志会被保留）。

---

## 验证

```console
$ adb connect <手机IP>:5555
connected to <手机IP>:5555

$ adb devices
List of devices attached
<手机IP>:5555   device

$ adb shell "netstat -ltn | grep 5555"
tcp6  0  0  [::]:5555  [::]:*  LISTEN
```

自查日志（`su` 权限）：

```console
$ cat /data/adb/modules/adb_tcp5555/adb_tcp.log
2026-09-27 10:12:03 ===== service.sh 启动 =====
2026-09-27 10:12:25 prop: service.adb.tcp.port=5555 ro.adb.secure=0 usb.config=adb
2026-09-27 10:12:25 OK: tcp:5555 已监听（adbd 首次启动即为 TCP 模式，本次未重启 adbd）
```

正常开机应只有这三行。出现 `WARN: 5555 未监听，执行补救` 说明 `system.prop` 没生效，进入下文[排错](#排错)。

---

## 配置：`system.prop` 逐行说明

Magisk 在 post-fs-data 阶段用 `resetprop` 逐行注入，**可以覆盖 `ro.` 只读属性**。

| 行 | 作用 | 可否删 |
|---|---|---|
| `service.adb.tcp.port=5555` | **核心**。决定 adbd 监听 TCP 5555 | **不可删** |
| `persist.sys.usb.config=adb` | 固定 USB 配置为 adb，防止开机后 USB 模式回落导致 adbd 被停 | 建议保留 |
| `sys.usb.config=adb` | 同上，运行时视图 | 建议保留 |
| `sys.usb.configfs=1` | 走 configfs 方式配置 USB | 建议保留 |
| `persist.sys.usb.ffbm-02.func=adb` | 高通/三星 USB 功能位（FFBM = 工厂引导模式） | 可删 |
| `persist.sys.usb.qmmi.func=adb` | 高通 QMMI 工厂测试 USB 功能位 | 可删 |
| `persist.security.adbinput=1` | 允许 adb 模拟输入。这是 **MIUI / HyperOS** 属性，其它 ROM 不识别（无害） | 可删 |
| `persist.security.adbinstall=1` | 允许 adb 安装应用，同上为 MIUI 属性 | 可删 |
| `persist.security.uks_opened=1` | 来源不明，随参考模块一并带入 | 可删 |
| `ro.secure=0` | 放开 adbd 权限判定，部分 ROM 上 adbd 会以 root 身份运行 | 视需要 |
| `ro.adb.secure=0` | **免 RSA 授权**：任何电脑连接都无需在手机上确认 | 见风险 |

> `system.prop` 内刻意**不写 `#` 注释行**，避免任何解析歧义；裁剪时整行删除即可。
>
> 注意表格按「重要性」排序，**`service.adb.tcp.port=5555` 在文件里是最后一行**。不要用"删掉最后两行"这类说法 —— 那样会连核心行一起删掉，模块会完全失效。

### 只想保留 5555、不要免授权？

删掉 **`ro.secure=0`** 和 **`ro.adb.secure=0`** 这两行（文件里位于倒数第 3、2 行，不在末尾），5555 照常工作，但连接时手机需确认一次 RSA 指纹：

```sh
# 定位这两行的行号后手动删除
grep -n '^ro\.\(adb\.\)\?secure=' system.prop
```

改完重启，或点模块卡片的「操作」按钮立即重注入。

---

## ⚠️ 安全风险（务必读）

`ro.adb.secure=0` 等于**关掉了 adb 的认证模型**。同一局域网内任何一台机器都可以：

```console
$ adb connect <你的手机IP>:5555     # 无需授权，直接拿到 shell
```

配合 `ro.secure=0`，攻击面比默认状态大得多。

- **只在可信局域网使用**（家庭 / 办公内网，如 `192.168.0.0/16`）
- **绝不**把 5555 通过路由器端口映射暴露到公网
- 不需要时删掉 `ro.secure=0` 与 `ro.adb.secure=0` 两行并重启即可恢复
- 需要公网访问时，换用 TLS 版模块 [Magisk-ADB-TLS](https://github.com/qzrsa/Magisk-ADB-TLS)，它无法绕过 adbd 的配对认证

这类模块在社区里通常就叫"不安全的 ADB"，名字本身就是警告。**请自行评估风险后使用。**

---

## 免重启重应用

管理器里点模块卡片的「操作」按钮，会执行 `action.sh`：逐行解析 `system.prop` 并重新注入，然后重启 adbd。

该操作会**短暂断开** adb（USB 与 TCP 两侧），2 秒后自动恢复；输出会直接显示在管理器里，包含属性值与监听状态：

```
--- adb_tcp5555 ---
service.adb.tcp.port = 5555
ro.adb.secure        = 0
persist.sys.usb.config = adb
--- listening ---
tcp6  0  0  [::]:5555  [::]:*  LISTEN
```

「操作」按钮需 Magisk 27+ / KernelSU / APatch 支持；低版本管理器没有该入口，改完属性重启即可。

## 卸载

管理器里卸载即可。`uninstall.sh` 会清掉 `service.adb.tcp.port` 并重启 adbd，还原为纯 USB 模式。

`ro.adb.secure` / `ro.secure` 是只读属性，运行时改不回 ROM 原值，**重启一次**即恢复默认。

---

## 排错

### 重启后 5555 没在监听

按顺序排查：

1. **模块是否启用**：管理器里检查模块没有被置为"停用"（停用后 `system.prop` 不注入）
2. **看日志**：`su -c 'cat /data/adb/modules/adb_tcp5555/adb_tcp.log'`，有无 `WARN: 5555 未监听，执行补救`
3. **看属性**：`getprop service.adb.tcp.port` 应为 `5555`。为空说明注入失败 → 检查是否被同名模块或厂商脚本覆盖
4. **看端口**：`netstat -ltn | grep 5555`；属性为 `5555` 但端口不监听，通常意味着 adbd 本身没在运行（USB 调试被关）或已崩溃退出
5. **同类模块冲突**：`adb_tcpip_unsec`、各类"ADB 增强"模块都会写同一个属性，**只保留一个**

### 能连上但显示 `unauthorized`

`ro.adb.secure=0` 没生效。可能原因：

- `system.prop` 里那两行被删掉了（见[配置](#只想保留-5555不要免授权)）
- 注入时机晚于 adbd 首次启动（例如在 `action.sh` 里才改，而 adbd 已用旧值启动）→ 重新注入并重启 adbd

此时在手机上点"允许调试"即可正常使用，不影响功能。

### `adb connect` 报 `Connection refused`

端口没在监听，或连的不是这台设备。先在手机上确认：

```console
$ netstat -ltn | grep 5555
```

无输出 → 回到上一条。有输出但仍 refused → 检查电脑与手机是否同一网段、路由器是否开启 AP 隔离（客户端隔离）。

### 手机开热点时连不上

热点模式下设备地址通常在 `wlan1`/`swlan0` 网段，与 USB 共享（`rndis0`）不同，`ip addr` 确认实际地址后再连；同时确认 AP 未开启客户端隔离。

### USB 调试被系统关闭

部分 ROM（MIUI / HyperOS / OneUI）会在重启后重置 USB 调试开关，导致 adbd 不启动，TCP 自然也无从监听。本模块通过 `persist.sys.usb.config=adb` 尽量保持，但仍建议确认开发者选项里"USB 调试"处于开启状态。

### `action.sh` 执行后立即断开连接

这是预期行为 —— 脚本会重启 adbd。等 2~3 秒重连即可。

---

## 兼容性与已知限制

| 项 | 说明 |
|---|---|
| Magisk | 20.4+ 可用；「操作」按钮需 27+ |
| KernelSU / APatch | 支持 `system.prop` 与 `action.sh` |
| Android 版本 | 实测 Android 14；更早/更晚版本取决于 ROM 是否保留 `service.adb.tcp.port` 属性触发器 |
| 传输安全 | **明文**，不加密。抓包可见全部流量 |
| 认证 | 默认无（`ro.adb.secure=0`） |
| 监听地址 | `[::]:5555`，即对设备所有网卡开放，包括 IPv6 |
| 属性覆盖 | 少数 ROM 会在 `post-fs-data` 之后回写 USB 相关属性，此时 `service.sh` 的兜底复检会补一次 |

---

## 构建

```console
$ python tools/build.py           # 产物输出到仓库上一级目录
$ python tools/build.py --out dist
```

脚本会：统一换行符为 LF 并剥掉 BOM → 把模块必需文件平铺打进 zip 根目录 → 给 `.sh` 显式写入 `0755` 权限 → 校验 CRC、根目录结构和权限位。

产物名取自 `module.prop` 的 `id` 与 `version`，当前为 `adb_tcp5555-v2.0.0.zip`。

两个容易致命的细节，脚本已代为处理：

- **CRLF 换行**会让 Android 的 `sh` 报 `#!/system/bin/sh^M: not found`，整个模块静默失效
- **zip 内出现包裹目录**（`foo/module.prop`）会让管理器认不出模块

仓库根还有 `.gitattributes` 强制 `eol=lf`，防止在 Windows 上 clone 后换行符被改写。

---

## License

[MIT](LICENSE)
