#!/bin/sh
#==========================================================================
# autoddns_verify.sh -- 网页"立即核对 IP"按钮调用
#
# 做的事: 把域名当前解析出来的 IP 与真实公网 IP 对比,
#         不一致就立刻让固件重新注册一次(不用再重启路由器/重新拨号)
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

HOST=`nvram get ddns_hostname_x`
[ -z "$HOST" ] && HOST=`dbus get autoddns_hostname 2>/dev/null`

WAN=`nvram get wan0_ipaddr`
[ -z "$WAN" ] && WAN=`nvram get ddns_ipaddr`
REAL=`curl -s --connect-timeout 4 --max-time 8 "http://members.3322.org/dyndns/getip" 2>/dev/null | tr -d ' \r\n'`
case "$REAL" in
	[0-9]*.[0-9]*.[0-9]*.[0-9]*) ;;
	*) REAL="" ;;
esac
[ -n "$REAL" ] && WAN="$REAL"

dnsip() {
	# 只取答案段(Name: 之后) + 纯 IPv4, 否则会把 DNS 服务器地址当成解析结果
	nslookup "$HOST" 223.5.5.5 2>/dev/null \
		| awk '/^Name:/{f=1} f' \
		| sed -n 's/^Address [0-9]*: //p' \
		| awk '{print $1}' \
		| grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' \
		| head -n 1
}

DNS=`dnsip`
echo "域名        : $HOST"
echo "域名解析    : ${DNS:-解析不到}"
echo "真实公网 IP : ${WAN:-取不到}"
echo

if [ -z "$WAN" ] || [ -z "$DNS" ]; then
	echo "结果: 信息不全, 无法判定"
	exit 0
fi

if [ "$DNS" = "$WAN" ]; then
	echo "结果: 一致, 无需处理"
	exit 0
fi

echo "结果: 不一致, 正在触发重新注册..."

# 关键: 固件用 ddns_ipaddr 做"IP 有没有变"的比对, 不清掉它就会打印
#   "IP address, server and hostname have not changed since the last update."
# 然后跳过上报, 导致域名永远停在旧 IP。
nvram unset ddns_ipaddr 2>/dev/null
nvram unset ddns_updated 2>/dev/null
nvram set ddns_return_code=""
nvram set ddns_enable_x=1
nvram commit
rm -f /tmp/ddns.cache 2>/dev/null
rm -rf /var/cache/inadyn/* 2>/dev/null
service restart_ddns >/dev/null 2>&1

i=0
while [ $i -lt 8 ]; do
	sleep 15
	NOW=`dnsip`
	echo "  第 $((i + 1)) 次复查: ${NOW:-解析不到}"
	[ "$NOW" = "$WAN" ] && { echo "结果: 已修正成功, 域名现在指向 $WAN"; logger -t ddns-bootrepair "[manual] IP核对: 手动触发修正成功 -> $WAN" 2>/dev/null; exit 0; }
	i=$((i + 1))
done

rm -f /tmp/ddns.cache 2>/dev/null
service restart_ddns >/dev/null 2>&1
echo "结果: 仍未生效, 已清缓存并再试一次; 若持续不一致请检查华硕 DDNS 服务端状态"
logger -t ddns-bootrepair "[manual] IP核对: 手动触发未生效 (解析=$DNS 期望=$WAN)" 2>/dev/null
exit 1
