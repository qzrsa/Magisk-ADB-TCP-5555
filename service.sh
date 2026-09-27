#!/system/bin/sh
#
# adb_tcp5555 / service.sh
#
# 兜底复检。主力是 system.prop —— 它在 post-fs-data 阶段就被 resetprop 注入，
# 时机早于 adbd 首次启动，所以正常开机时 adbd 天生就是 TCP 5555 模式。
# 本脚本只做一件事：开机完成后查一次端口，只有异常时才介入，避免无谓地重启 adbd。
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

main() {
    log "===== service.sh 启动 ====="

    i=0
    while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do
        sleep 1
        i=$((i + 1))
    done
    sleep 5

    log "prop: service.adb.tcp.port=$(getprop service.adb.tcp.port) ro.adb.secure=$(getprop ro.adb.secure) usb.config=$(getprop persist.sys.usb.config)"

    is_listening
    st=$?

    if [ $st -eq 0 ]; then
        log "OK: tcp:$PORT 已监听（adbd 首次启动即为 TCP 模式，本次未重启 adbd）"
        return 0
    fi

    if [ $st -eq 2 ]; then
        log "SKIP: 设备缺 netstat/ss，无法判定，不做补救"
        return 0
    fi

    log "WARN: $PORT 未监听，执行补救"
    resetprop -n service.adb.tcp.port $PORT 2>/dev/null || setprop service.adb.tcp.port $PORT
    sleep 3
    setprop ctl.restart adbd 2>/dev/null || { stop adbd 2>/dev/null; sleep 1; start adbd 2>/dev/null; }
    sleep 5
    is_listening
    log "补救后 listening=$? （0 为成功）"
}

main "$@"
