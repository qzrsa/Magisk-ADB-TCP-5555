#!/system/bin/sh
#
# adb_tcp5555 / action.sh
# 模块卡片「操作」按钮：立即把 system.prop 重新注入一遍并重启 adbd，无需重启手机。
#

MODDIR=${0%/*}
PORT=5555

if [ -f "$MODDIR/system.prop" ]; then
    while IFS= read -r line; do
        case "$line" in
            ''|\#*) continue ;;
            *=*)
                k=${line%%=*}
                v=${line#*=}
                resetprop "$k" "$v" 2>/dev/null || setprop "$k" "$v" 2>/dev/null
                ;;
        esac
    done < "$MODDIR/system.prop"
else
    resetprop -n service.adb.tcp.port $PORT 2>/dev/null || setprop service.adb.tcp.port $PORT
fi

setprop ctl.restart adbd 2>/dev/null || {
    stop adbd 2>/dev/null
    sleep 1
    start adbd 2>/dev/null
}

sleep 2

echo "--- adb_tcp5555 ---"
echo "service.adb.tcp.port = $(getprop service.adb.tcp.port)"
echo "service.adb.root     = $(getprop service.adb.root)"
echo "ro.adb.secure        = $(getprop ro.adb.secure)"
echo "persist.sys.usb.config = $(getprop persist.sys.usb.config)"
if command -v netstat >/dev/null 2>&1; then
    echo "--- listening ---"
    netstat -ltn 2>/dev/null | grep "[:.]$PORT " || echo "($PORT 未监听)"
fi
