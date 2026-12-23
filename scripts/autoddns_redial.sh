#!/bin/sh
#==========================================================================
# autoddns_redial.sh -- 网页"重新拨号"按钮调用
#
# 用途: 当"路由器自己拿到的 WAN IP 是旧的"导致 DDNS 对不上时,
#       重新拨号拿新 IP, 并用新 IP 重新注册 DDNS。
#       (这种情况光重新注册 DDNS 是治不好的, 必须换 IP)
#
# 注意: 会导致断网十几秒
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

# 域名解析(只取答案段的纯 IPv4)
# 不能简单取第一行 Address: 那会把 DNS 服务器地址(223.5.5.5 public1.alidns.com)
# 当成解析结果, 于是重拨明明成功了也会被判成"仍不一致"。
dnsip() {
	[ -z "$HOST" ] && return 1
	nslookup "$HOST" 223.5.5.5 2>/dev/null \
		| awk '/^Name:/{f=1} f' \
		| sed -n 's/^Address [0-9]*: //p' \
		| awk '{print $1}' \
		| grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' \
		| head -n 1
}

HOST=`nvram get ddns_hostname_x`
OLD=`nvram get wan0_ipaddr`
OLDEXT=`curl -s --connect-timeout 4 --max-time 8 "http://members.3322.org/dyndns/getip" 2>/dev/null | tr -d ' \r\n'`

echo "重拨前:"
echo "  nvram WAN IP = ${OLD:-空}"
echo "  实际出口 IP  = ${OLDEXT:-取不到}"
echo "  域名当前解析 = $(dnsip)"
echo
echo "开始重新拨号..."

service restart_wan >/dev/null 2>&1

i=0
NEW=""
while [ $i -lt 30 ]; do
	sleep 5
	i=$((i + 1))
	[ "$(nvram get wan0_state_t)" = "2" ] || continue
	NEW=`nvram get wan0_ipaddr`
	if [ -n "$NEW" ] && [ "$NEW" != "$OLD" ] && [ "$NEW" != "0.0.0.0" ]; then
		break
	fi
done

if [ -z "$NEW" ] || [ "$NEW" = "$OLD" ]; then
	echo "重拨后 WAN IP 没变(还是 ${OLD:-空}) —— 运营商可能分配了同一个地址"
else
	echo "重拨成功: WAN IP [$OLD] -> [$NEW]"
fi

# 等固件把新的 IP 上报给 DDNS
sleep 20
# 重拨后 WAN IP 已变, 但 ddns_ipaddr 仍是旧值; 清掉缓存确保固件一定会真正上报
nvram unset ddns_ipaddr 2>/dev/null
nvram unset ddns_updated 2>/dev/null
nvram set ddns_return_code=""
nvram commit
rm -f /tmp/ddns.cache 2>/dev/null
rm -rf /var/cache/inadyn/* 2>/dev/null
service restart_ddns >/dev/null 2>&1
sleep 20

NOW=`dnsip`
CUR=`nvram get wan0_ipaddr`
echo
echo "重拨后:"
echo "  WAN IP       = $CUR"
echo "  域名解析     = ${NOW:-解析不到}"

if [ "$NOW" = "$CUR" ]; then
	echo "结果: 已一致, DDNS 恢复正常"
	logger -t ddns-bootrepair "[manual] 重新拨号成功: $OLD -> $CUR, 域名已同步" 2>/dev/null
	exit 0
else
	echo "结果: 仍不一致 —— 可能需要再等 1~2 分钟让华硕服务器生效"
	logger -t ddns-bootrepair "[manual] 重新拨号后仍不一致: WAN=$CUR 解析=$NOW" 2>/dev/null
	exit 1
fi
