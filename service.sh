#!/system/bin/sh
#
# adb_tcp5555 / service.sh  v2.1.0
#
# 兜底复检。主力是 system.prop —— 它在 post-fs-data 阶段就被 resetprop 注入，
# 时机早于 adbd 首次启动，所以正常开机时 adbd 天生就是 TCP 5555 模式。
# 本脚本只做一件事：开机完成后【多轮】复核端口，只有异常时才介入，避免无谓地重启 adbd。
#
# 为什么要多轮复核：开机完成后系统还要折腾一阵子 —— 三星的 USB 栈会在
# boot_completed 时重配一次 USB（adbd 被 stop/start 一次），WiFi 往往要到
# 开机 20 秒后才拿到 IP。只查一次（原来 +5 秒那次）太早，容易漏判；
# 而且这台 ROM 没有 `on property:service.adb.tcp.port=*` 触发器，端口丢了
# 不会自己回来，只能靠这里补。
#

MODDIR=${0%/*}
LOG="$MODDIR/adb_tcp.log"
PORT=5555

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

# 0=已监听  1=未监听  2=无法检测
is_listening() {
    if command -v netstat >/dev/null 2>&1; then
        netstat -ltn 2>/dev/null | grep -q "[:.]$PORT "
        return $?
    fi
    if command -v ss >/dev/null 2>&1; then
        ss -ltn 2>/dev/null | grep -q "[:.]$PORT "
        return $?
    fi
    return 2
}

# 补救：保证属性在，然后重启 adbd。返回 0 表示重启后端口已监听。
repair() {
    resetprop -n service.adb.tcp.port $PORT 2>/dev/null || setprop service.adb.tcp.port $PORT
    sleep 2
    setprop ctl.restart adbd 2>/dev/null || { stop adbd 2>/dev/null; sleep 1; start adbd 2>/dev/null; }
    sleep 5
    is_listening
}

main() {
    log "===== service.sh 启动 ====="

    i=0
    while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do
        sleep 1
        i=$((i + 1))
    done

    log "prop: service.adb.tcp.port=$(getprop service.adb.tcp.port) service.adb.root=$(getprop service.adb.root) ro.adb.secure=$(getprop ro.adb.secure) usb.config=$(getprop persist.sys.usb.config) adbd=[$(pidof adbd)]"

    # 开机完成后多轮复核：累计约 5 / 20 / 45 / 75 / 105 秒各查一次。
    # 正常路径保持安静（只有三行日志），异常才记 INFO。
    bad=0
    for d in 5 15 25 30 30; do
        sleep $d
        is_listening
        st=$?
        if [ $st -eq 2 ]; then
            log "SKIP: 设备缺 netstat/ss，无法判定，不做补救"
            return 0
        fi
        if [ $st -ne 0 ]; then
            bad=$((bad + 1))
            log "INFO: 复核 tcp:$PORT 未监听（累计等待 ${d}s 轮）adbd=[$(pidof adbd)]"
        fi
    done

    is_listening
    if [ $? -eq 0 ]; then
        if [ $bad -eq 0 ]; then
            log "OK: tcp:$PORT 已监听（adbd 首次启动即为 TCP 模式，本次未重启 adbd）"
        else
            log "OK: tcp:$PORT 已监听（复核期间曾异常，最终已恢复，本次未重启 adbd）"
        fi
        return 0
    fi

    # 多轮都没起来 -> 补救，最多两次
    n=1
    while [ $n -le 2 ]; do
        log "WARN: $PORT 未监听，执行补救（第 $n 次）adbd=[$(pidof adbd)] tcp.port=$(getprop service.adb.tcp.port)"
        if repair; then
            log "补救后 listening=0 （已监听）adbd=[$(pidof adbd)]"
            return 0
        fi
        log "WARN: 第 $n 次补救后仍未监听 adbd=[$(pidof adbd)] tcp.port=$(getprop service.adb.tcp.port)"
        n=$((n + 1))
    done
    log "FAIL: $PORT 仍未监听，放弃自动补救（可在 Magisk 模块卡片点「操作」重试）"
}

main "$@"
