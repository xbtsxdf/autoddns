#!/bin/sh
#==========================================================================
# autoddns_repair.sh -- 网页"立即修复一次"按钮调用的脚本
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin
[ -f /jffs/configs/ddns-bootrepair.conf ] && . /jffs/configs/ddns-bootrepair.conf

CFG=`dbus get autoddns_config 2>/dev/null`
HOST=`echo "$CFG" | cut -d'|' -f2`
[ -z "$HOST" ] && HOST=`dbus get autoddns_hostname 2>/dev/null`
[ -z "$HOST" ] && HOST=`nvram get ddns_hostname_x`
[ -z "$HOST" ] && { echo "未设置 DDNS 域名, 请先在插件页面填写"; exit 1; }

echo "开始修复..."
echo "修复前: enable=[$(nvram get ddns_enable_x)] server=[$(nvram get ddns_server_x)] host=[$(nvram get ddns_hostname_x)]"

[ -z "$(nvram get ddns_server_x)" ] && [ -n "$WANT_SERVER" ] && nvram set ddns_server_x=$WANT_SERVER
[ -z "$(nvram get ddns_hostname_x)" ] && nvram set ddns_hostname_x=$HOST
[ -z "$(nvram get ddns_username_x)" ] && nvram set ddns_username_x=`echo "$HOST" | cut -d. -f1`
nvram set ddns_enable_x=1

# 关键: 固件用 ddns_ipaddr / ddns_updated 判断"IP 有没有变", 不清掉就会打印
#   "IP address, server and hostname have not changed since the last update."
# 然后直接跳过上报 -> 按钮点了等于没点。
nvram unset ddns_ipaddr 2>/dev/null
nvram unset ddns_updated 2>/dev/null
nvram set ddns_return_code=""
nvram set ddns_return_code_chk=""
nvram commit
rm -f /tmp/ddns.cache 2>/dev/null
rm -rf /var/cache/inadyn/* 2>/dev/null

service restart_ddns >/dev/null 2>&1
echo "已清缓存并重启 DDNS 服务, 等待注册..."

i=0
while [ $i -lt 12 ]; do
	sleep 5
	i=$((i + 1))
	[ "$(nvram get ddns_return_code_chk)" != "-1" ] && [ -n "$(nvram get ddns_return_code_chk)" ] && break
done

echo "修复后: enable=[$(nvram get ddns_enable_x)] host=[$(nvram get ddns_hostname_x)] updated=[$(nvram get ddns_updated)] rc_chk=[$(nvram get ddns_return_code_chk)]"
echo "完成"

# 刷新网页读取的状态文件
[ -x /koolshare/scripts/autoddns_status.sh ] && /koolshare/scripts/autoddns_status.sh
[ -x /koolshare/scripts/autoddns_cfgload.sh ] && /koolshare/scripts/autoddns_cfgload.sh
exit 0
