# Magisk-ADB-TCP-5555

Magisk 模块：**开机自动让 `adbd` 监听 5555 端口**，免去每次重连都要插线跑一遍 `adb tcpip 5555`。

**[下载最新版](https://github.com/qzrsa/Magisk-ADB-TCP-5555/releases/latest)** · 当前版本 **v2.1.0**

![release](https://img.shields.io/github/v/release/qzrsa/Magisk-ADB-TCP-5555?label=release)
![license](https://img.shields.io/github/license/qzrsa/Magisk-ADB-TCP-5555)
![platform](https://img.shields.io/badge/Magisk%20%7C%20KernelSU%20%7C%20APatch-supported-00AF9C)

| | |
|---|---|
| 适用 | Magisk 20.4+ / KernelSU / APatch |
| 实现 | 纯 `system.prop` 属性注入，adbd 首次启动即为 TCP 模式，**全程零重启**（`service.adb.root=0` 避免首启崩溃） |
| 传输 | **明文 TCP**，无加密、默认免认证 |
| 副作用 | 无。USB 调试连接不受影响（不会因重启 adbd 而断开） |

> ⚠️ 本模块是**内网工具**，默认关闭 adb 认证。需要放到公网时请改用安全向版本
> [**Magisk-ADB-TLS**](https://github.com/qzrsa/Magisk-ADB-TLS)（TLS + 配对证书，端口仍是 5555）。

---

## 特性

- **零重启**：不需要 `stop adbd` / `ctl.restart adbd`，开机后 adbd 天生就是 TCP 模式
- **首启不崩**（v2.1.0）：`service.adb.root=0` 让 adbd 直接降权为 shell 运行，不会去碰 `u:r:su:s0`，避开三星原厂 SELinux 的 `setcon` 拒绝导致的 `adbd` 开机 SIGABRT
- **无权限依赖**：开机主链路不依赖 init 服务控制接口，不依赖任何 SELinux 放行规则
- **免 RSA 授权**（默认开，可删两行关闭）：任何电脑 `adb connect` 后无需在手机上点"允许调试"
- **兜底复检**（v2.1.0 起为多轮）：开机完成后在约 +5 / +20 / +45 / +75 / +105 秒各复核一次端口，全部异常才介入（最多补救两次）；正常路径不打扰，日志仍只有三行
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

### v2.1.0：为什么必须加 `service.adb.root=0`

旧版（v2.0.0，含社区原版 `adbd_tcpip_unsec`）只写了 `ro.secure=0`，在这台三星 OneUI 14 上**每次开机第一个 `adbd` 都会崩一次**：

```
F/adbd: main.cpp:166] Could not set SELinux context
F/libc: Fatal signal 6 (SIGABRT) ... pid: 2069, name: adbd
avc: denied { setcurrent } for comm="adbd" scontext=u:r:adbd:s0 ... permissive=0
```

原因在 adbd 的降权判定（AOSP `daemon/main.cpp`）：

```
drop = ro_secure;                               // ro.secure=0 → drop=false
if (ro_debuggable && service.adb.root == "1") drop = false;
if (service.adb.root == "0")                 drop = true;   // adb unroot 显式降权
```

开机瞬间 `service.adb.root` 为空，adbd 以为要保留 root，于是 `selinux_android_setcon("u:r:su:s0")`；三星原厂策略不允许 `adbd` 域 `setcurrent` 到 `su`，adbd 直接 abort（死前会顺手把 `service.adb.root` 写成 `0`，所以第二个 `adbd` 才能降权活下来）。这等于每次开机都在赌「init 会不会把崩溃的 adbd 再拉起来」。

v2.1.0 在 `system.prop` 里显式写 `service.adb.root=0`：adbd 首次启动即走 `drop=true` 分支，不 `setcon`、不崩溃、不产生 tombstone。

### 另一个坑：并非所有 ROM 都有 `service.adb.tcp.port` 触发器

上面的 `on property:service.adb.tcp.port=* → restart adbd` 是 AOSP 通用 `init.rc` 的内容。**这台三星 SCG23（OneUI 14）ROM 里没有**（`init.rc` / `init.usb.rc` / `init.qcom.usb.rc` 全盘 grep 无命中，只有 `plat_property_contexts` 里有属性名）。也就是说：

- adbd 只有在**启动那一刻**读到 `service.adb.tcp.port=5555` 才会开 TCP；之后补写属性不会把 adbd 拉回来；
- 开机过程中三星 `UsbDeviceManager` 还会在 `boot_completed` 时重配 USB（`setUsbConfig(none)` → `setUsbConfig(sec_charging,adb)`），adbd 被 stop/start 一次；
- 所以 `service.sh` 的兜底复检必须**多轮**（WiFi 往往开机 20 秒后才拿到 IP，单次 +5 秒的检查太早），异常时自动补救。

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

本模块的属性组合参考了社区模块 `adbd_tcpip_unsec`，v2.0.0 与其 `system.prop` 语义逐行一致，v2.1.0 额外补了 `service.adb.root=0`（原版无此行，同样会在三星原厂 SELinux 上首启崩溃）；差异还在工程化外围（多轮兜底复检 / 日志 / 操作按钮 / 卸载清理）。

v2.1.0 在同一台 SCG23 上重启复核（2026-12-19）：

```
ro.boottime.adbd = 9973977287        # 开机 9.97 秒 adbd 首次启动，一次成功
logcat: I/adbd: adbd listening on tcp:5555
        I/adbd: adbd started          # 无 "Could not set SELinux context"、无 SIGABRT
/data/tombstones/                     # 无新增 adbd 崩溃记录
adbd 进程 Uid = 2000 (shell)           # service.adb.root=0 生效，未再走 root/setcon
adb_tcp.log:
  17:52:13 ===== service.sh 启动 =====
  17:52:24 prop: service.adb.tcp.port=5555 service.adb.root=0 ro.adb.secure=0 usb.config=adb adbd=[5347]
  17:54:09 OK: tcp:5555 已监听（adbd 首次启动即为 TCP 模式，本次未重启 adbd）
```

---

## 安装

1. 从 [Releases](https://github.com/qzrsa/Magisk-ADB-TCP-5555/releases/latest) 下载 `adb_tcp5555-v2.1.0.zip`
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
2026-09-27 10:12:20 prop: service.adb.tcp.port=5555 service.adb.root=0 ro.adb.secure=0 usb.config=adb adbd=[2377]
2026-09-27 10:13:08 OK: tcp:5555 已监听（adbd 首次启动即为 TCP 模式，本次未重启 adbd）
```

正常开机只有这三行（`service.sh` 会在约 +5 / +20 / +45 / +75 / +105 秒各静默复核一次，都正常才在最后一轮写下 `OK` 并退出）。出现以下日志说明出过异常：

- `INFO: 复核 tcp:5555 未监听 ...`：某一轮没查到端口，继续观察；
- `OK: ...（复核期间曾异常，最终已恢复，本次未重启 adbd）`：中途异常、最后自愈；
- `WARN: 5555 未监听，执行补救（第 N 次）`：多轮都没起来，脚本自动重启 adbd（最多两次）—— 说明 `system.prop` 没生效，进入下文[排错](#排错)。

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
| `ro.secure=0` | 放开 adbd 权限判定（对 adbd 而言单独这一行已不改变运行身份，是否保 root 由 `service.adb.root` 说了算；其它组件可能参考它） | 可删 |
| `ro.adb.secure=0` | **免 RSA 授权**：任何电脑连接都无需在手机上确认 | 见风险 |
| `service.adb.root=0` | **v2.1.0 新增，防首启崩溃**：显式告诉 adbd「开机直接降权为 shell」，不去 `setcon` 到 `u:r:su:s0`，避开三星 SELinux 拒绝导致的 SIGABRT | **不可删** |
| `service.adb.tcp.port=5555` | **核心**。决定 adbd 监听 TCP 5555 | **不可删** |

> `system.prop` 内刻意**不写 `#` 注释行**，避免任何解析歧义；裁剪时整行删除即可。
>
> 注意表格按「重要性」排序，**`service.adb.tcp.port=5555` 在文件里是最后一行**（`service.adb.root=0` 是倒数第二行）。不要用"删掉最后两行"这类说法 —— 那样会连核心行一起删掉，模块会完全失效。

### 只想保留 5555、不要免授权？

删掉 **`ro.secure=0`** 和 **`ro.adb.secure=0`** 这两行（用下面的命令定位，别按行号硬记），5555 照常工作，但连接时手机需确认一次 RSA 指纹：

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
service.adb.root     = 0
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

### 重启后要等 20 多秒才能连上（以为"5555 没生效"）

很常见，而且和模块无关：adbd 在开机约 10 秒就已在 `[::]:5555` 监听，但**手机 WiFi 通常要开机 20~25 秒后才关联并拿到 IP**。在此之前从电脑 `adb connect` 必然是超时/拒绝，看起来就像端口没开。判断方法：等手机 WiFi 图标出现后再连；或手机上 `su -c 'netstat -ltn | grep 5555'` 看端口其实早就在听。另外如果走 Tailscale / EasyTier / 其它 mesh 地址（`100.64.0.0/10` 等），隧道建立比 WiFi 更晚，要再等几秒。

### 开机后 `adbd` 崩溃、留下 tombstone（v2.0.0 及更早版本 / `adbd_tcpip_unsec`）

日志里能看到 `main.cpp:166] Could not set SELinux context` + `avc: denied { setcurrent } ... comm="adbd"`，`/data/tombstones/` 里多一个 `adbd --root_seclabel=u:r:su:s0` 的崩溃记录。这是 `ro.secure=0` 且 `service.adb.root` 为空时 adbd 想 `setcon` 到 `u:r:su:s0` 被三星 SELinux 拒绝所致，靠 init 0.5 秒后自动重启第二个 adbd 才恢复。**v2.1.0 起已通过 `service.adb.root=0` 消除**，升级后开机不应再出现。

### 是否被别的模块挡了 5555（`adb_tls5555` 等）

若同时启用过 `adb_tls5555`（或其它做端口守卫的模块），它可能用 iptables 只放行私网来源、DROP 其它来源（如 mesh 的 `100.64.0.0/10`），或把某个外部端口 NAT 转发到 TLS 端口，表现是"本机 `netstat` 看 5555 在听、但从某台电脑就是连不上"。排查：

```sh
su -c 'iptables -S | grep 5555; iptables -t nat -S | grep 5555'
```

有规则就说明是防火墙/转发所为，与本模块无关。**不要同时启用两个 ADB 端口模块**；`adb_tls5555` 停用后若想重新启用，记得删掉它的 `disable` 与 `.failcount`（否则 `service.sh` 一看 failcount≥1 会立刻自我禁用）。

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
| Android 版本 | 实测 Android 14（三星 OneUI 14）；更早/更晚版本取决于 ROM 是否保留 `service.adb.tcp.port` 属性触发器（三星 OneUI 14 实测**没有**，所以完全依赖 adbd 启动时属性已就位 + `service.sh` 多轮复核） |
| 传输安全 | **明文**，不加密。抓包可见全部流量 |
| 认证 | 默认无（`ro.adb.secure=0`） |
| 监听地址 | `[::]:5555`，即对设备所有网卡开放，包括 IPv6 |
| 属性覆盖 | 少数 ROM 会在 `post-fs-data` 之后回写 USB 相关属性，此时 `service.sh` 的多轮复核会在 +5~+105 秒发现并补救（最多两次重启 adbd） |

---

## 构建

```console
$ python tools/build.py           # 产物输出到仓库上一级目录
$ python tools/build.py --out dist
```

脚本会：统一换行符为 LF 并剥掉 BOM → 把模块必需文件平铺打进 zip 根目录 → 给 `.sh` 显式写入 `0755` 权限 → 校验 CRC、根目录结构和权限位。

产物名取自 `module.prop` 的 `id` 与 `version`，当前为 `adb_tcp5555-v2.1.0.zip`。

两个容易致命的细节，脚本已代为处理：

- **CRLF 换行**会让 Android 的 `sh` 报 `#!/system/bin/sh^M: not found`，整个模块静默失效
- **zip 内出现包裹目录**（`foo/module.prop`）会让管理器认不出模块

仓库根还有 `.gitattributes` 强制 `eol=lf`，防止在 Windows 上 clone 后换行符被改写。

---

## License

[MIT](LICENSE)
