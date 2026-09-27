#!/system/bin/sh
#
# adb_tcp5555 / uninstall.sh
# 把 adbd 还原为纯 USB 模式。
#
# 注意：ro.adb.secure / ro.secure 是只读属性，运行时改不回 ROM 原值，
#       需要重启一次由 ROM 重新填充默认值。
#

MODDIR=${0%/*}

setprop service.adb.tcp.port ""
setprop ctl.restart adbd 2>/dev/null || {
    stop adbd 2>/dev/null
    sleep 1
    start adbd 2>/dev/null
}

rm -f "$MODDIR/adb_tcp.log" 2>/dev/null

echo "adb_tcp5555 已移除：adbd 已回 USB 模式"
echo "ro.adb.secure 将在下次重启后恢复 ROM 默认值"
