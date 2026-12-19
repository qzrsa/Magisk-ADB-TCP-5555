#!/system/bin/sh
#
# adb_tcp5555 / customize.sh
# 安装阶段提示。ui_print 由 Magisk 管理器提供。
#

ui_print " "
ui_print "*******************************"
ui_print "  ADB TCP 5555 开机自启  v2.1.0"
ui_print "*******************************"
ui_print "  - system.prop 注入，adbd 首次"
ui_print "    启动即为 TCP 模式，零重启"
ui_print "  - service.adb.root=0：adbd 开机"
ui_print "    直接降权，不触发 SELinux 崩溃"
ui_print "  - 免 RSA 授权（ro.adb.secure=0）"
ui_print "    !! 局域网内任何机器可直连 shell"
ui_print "  - 请【重启手机】生效"
ui_print "  - 连接：adb connect <手机IP>:5555"
ui_print "  - 只想保留 5555 不要免授权？"
ui_print "    删掉 system.prop 里 ro.secure=0"
ui_print "    和 ro.adb.secure=0 两行"
ui_print " "
