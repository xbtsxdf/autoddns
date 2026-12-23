#!/bin/sh
#==========================================================================
# autoddns_cfgload.sh -- 生成网页读取配置用的 js 文件
# (本固件不解析 <% dbus_get_def() %> 标签, 改用这个方式)
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

CFG=`dbus get autoddns_config 2>/dev/null`
[ -z "$CFG" ] && CFG="1|`nvram get ddns_hostname_x`|180|1"

AUTO=`dbus get autoddns_enable 2>/dev/null`
[ -z "$AUTO" ] && AUTO=`dbus get autoddns_auto_repair 2>/dev/null`
[ -z "$AUTO" ] && AUTO=`echo "$CFG" | cut -d'|' -f1`
HOST=`echo "$CFG" | cut -d'|' -f2`
POLL=`echo "$CFG" | cut -d'|' -f3`
IPC=`dbus get autoddns_ipcheck 2>/dev/null`
[ -z "$IPC" ] && IPC=`echo "$CFG" | cut -d'|' -f4`
[ -z "$IPC" ] && IPC=1
RDL=`dbus get autoddns_redial 2>/dev/null`
[ -z "$RDL" ] && RDL=`echo "$CFG" | cut -d'|' -f5`
[ -z "$RDL" ] && RDL=0

[ -z "$AUTO" ] && AUTO=1
[ -z "$HOST" ] && HOST=`nvram get ddns_hostname_x`
[ -z "$HOST" ] && HOST=`nvram get ddns_hostname_x`
[ -z "$POLL" ] && POLL=180
[ "$IPC" != "1" ] && IPC=0
[ "$RDL" != "1" ] && RDL=0

mkdir -p /jffs/.koolshare/res
cat > /jffs/.koolshare/res/autoddns_cfg.js <<EOF
autoddns_cfg = {
"auto":"$AUTO",
"host":"$HOST",
"poll":"$POLL",
"ipcheck":"$IPC",
"redial":"$RDL",
"server":"`nvram get ddns_server_x`",
"nvram_host":"`nvram get ddns_hostname_x`",
"nvram_enable":"`nvram get ddns_enable_x`",
"server_cfg":"1.0.0"
};
EOF
exit 0
