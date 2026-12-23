#!/bin/sh
#==========================================================================
# ddns-check.sh -- DDNS / 上网 健康检查(由 crond 每分钟执行一次)
#
# 为什么用 cron 而不是常驻循环:
#   旧版本是个 while+sleep 的死循环, 一旦 BusyBox 的 sleep 因系统时间跳变
#   卡死(实测卡了 12 小时), 整个检测就永久停摆, 而锁还被它占着。
#   cron 每次独立启动、跑完就退出: 单次失败/卡死不影响下一次, 天然自愈。
#
# 检测逻辑(每轮):
#   1) 配置自愈: ddns_enable_x / 域名 / 服务商 被清空 -> 恢复
#   2) IP 核对(每分钟, 但只在需要时才查外网):
#        本地解析域名  vs  nvram 的 WAN IP
#        不一致 -> 用外部服务确认真实出口 IP -> 清缓存 -> 强制重新上报 -> 复查
#   3) 上网检查(每 5 分钟一次):
#        DNS + HTTP 都通才算正常; 连续 3 次不通 -> 判定 PPPoE 假死 -> 重拨
#   4) 每次运行都刷新网页状态文件, 保证页面里的"采集时间"永远是最新的
#==========================================================================

export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

CONF=/jffs/configs/ddns-bootrepair.conf
[ -f "$CONF" ] && . "$CONF"

[ -z "$WANT_SERVER" ] && WANT_SERVER=`nvram get ddns_server_x`
[ -z "$WANT_SERVER" ] && WANT_SERVER="WWW.ASUS.COM"
[ -z "$WANT_HOST" ] && WANT_HOST=`nvram get ddns_hostname_x`
[ -z "$WANT_HOST" ] && WANT_HOST=`nvram get ddns_hostname`
[ -z "$WANT_USER" ] && WANT_USER=`nvram get ddns_username_x`
[ -z "$WANT_USER" ] && WANT_USER=`echo "$WANT_HOST" | cut -d. -f1`
IPCHECK=${IPCHECK:-1}
REDIAL=${REDIAL:-0}
REDIAL_COOLDOWN=${REDIAL_COOLDOWN:-600}
NETCHECK_EVERY=${NETCHECK_EVERY:-5}     # 上网检查间隔(分钟), 其余分钟只做本地快检
# 页面上的「巡检间隔(秒)」优先决定上网检查频率(60~3600 秒)
if [ -n "$POLL" ] && [ "$POLL" -ge 60 ] 2>/dev/null; then
	NETCHECK_EVERY=$((POLL / 60))
	[ "$NETCHECK_EVERY" -lt 1 ] && NETCHECK_EVERY=1
fi
NET_FAIL_MAX=${NET_FAIL_MAX:-3}
IPFAIL_MAX=${IPFAIL_MAX:-2}

LOG=/jffs/ddns-bootrepair.log
STATE=/tmp/ddns-check
LOGMAX=2000

mkdir -p "$STATE"

logmsg() {
	echo "$(date '+%F %T') [check] $*" >> "$LOG"
	logger -t ddns-check "$*" 2>/dev/null
}

# ---- 日志裁剪, 防止无限增长 ----
if [ "$(wc -l < "$LOG" 2>/dev/null || echo 0)" -gt "$LOGMAX" ]; then
	tail -n 800 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
fi

# ---- 防并发: 同一时刻只允许一个 check 在跑 ----
#   锁目录里放 pid; 若 pid 已不存在(上次异常退出), 说明是残留锁, 直接接管。
#   不用 find -mmin, 这台 BusyBox 的 find 不支持它。
LOCK=/tmp/ddns-check.lock
LOCK_STALE_MAX=${LOCK_STALE_MAX:-600}
lock_take() {
	echo $$ > "$LOCK/pid"
	date +%s > "$LOCK/stamp"
}
if mkdir "$LOCK" 2>/dev/null; then
	lock_take
else
	oldpid=`cat "$LOCK/pid" 2>/dev/null`
	lstart=`cat "$LOCK/stamp" 2>/dev/null`
	case "$lstart" in ''|*[!0-9]*) lstart=0;; esac
	nowlock=`date +%s`
	if [ -n "$oldpid" ] && [ -d "/proc/$oldpid" ]; then
		# 僵尸锁兜底: 单轮最长约 160 秒(重拨等待 120s + IP 复核 40s)。
		# 超过 LOCK_STALE_MAX(默认 600s) 仍无进展, 说明持有者的 sleep
		# 被固件时间跳变挂死了(见 HANDOVER §5.1) —— 它会一直占着锁,
		# 后续每分钟的 cron 全部跳过, 检测就永久停摆了, 而且锁不会自己消失。
		if [ "$lstart" -gt 0 ] && [ $((nowlock - lstart)) -le "$LOCK_STALE_MAX" ]; then
			exit 0        # 另一个 check 正在跑, 本轮跳过
		fi
		logmsg "检测: 锁持有者 pid $oldpid 超过 ${LOCK_STALE_MAX} 秒无进展, 判定挂死 -> 强制接管"
		kill -9 "$oldpid" 2>/dev/null
		rm -rf "$LOCK"
		mkdir "$LOCK" 2>/dev/null || exit 0
		lock_take
	else
		logmsg "检测: 清理残留锁(pid ${oldpid:-空} 已不存在)"
		rm -rf "$LOCK"
		mkdir "$LOCK" 2>/dev/null || exit 0
		lock_take
	fi
fi
trap 'rm -rf "$LOCK"' EXIT INT TERM HUP

hostname_x() {
	h=`nvram get ddns_hostname_x`
	[ -z "$h" ] && h=`nvram get ddns_hostname`
	echo "$h"
}

pub_ip() {
	ip=`nvram get wan0_ipaddr`
	[ -z "$ip" ] && ip=`nvram get wan0_realip_ip`
	echo "$ip"
}

# 域名解析(只取答案段的纯 IPv4, 避免把 DNS 服务器地址误当结果)
dns_ip() {
	h=`hostname_x`
	[ -z "$h" ] && return 1
	nslookup "$h" 223.5.5.5 2>/dev/null \
		| awk '/^Name:/{f=1} f' \
		| sed -n 's/^Address [0-9]*: //p' \
		| awk '{print $1}' \
		| grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' \
		| head -n 1
}

# 真实出口 IP(外部服务, 失败换下一个)
ext_ip() {
	for u in "http://ip.3322.net" "http://members.3322.org/dyndns/getip" "http://ifconfig.me/ip"; do
		ip=`curl -s --connect-timeout 4 --max-time 8 "$u" 2>/dev/null | tr -d ' \r\n'`
		case "$ip" in
			[0-9]*.[0-9]*.[0-9]*.[0-9]*) echo "$ip"; return 0;;
		esac
	done
	return 1
}

# 上网是否可用
net_ok() {
	nslookup www.baidu.com 223.5.5.5 >/dev/null 2>&1 || return 1
	r=`curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 --max-time 10 http://www.baidu.com 2>/dev/null`
	case "$r" in
		200|204|301|302) return 0;;
	esac
	return 1
}

# 配置被清空/关闭 -> 恢复
want_ok() {
	[ "$(nvram get ddns_enable_x)" = "1" ] || return 1
	[ -n "$(nvram get ddns_server_x)" ] || return 1
	[ -n "$(nvram get ddns_hostname_x)" ] || return 1
	return 0
}

repair_config() {
	if [ -z "$WANT_HOST" ]; then
		[ -f "$STATE/nohost.warn" ] || { logmsg "配置异常但未设置恢复用域名(WANT_HOST 为空), 请在插件页面填写 DDNS 域名"; : > "$STATE/nohost.warn"; }
		return 1
	fi
	rm -f "$STATE/nohost.warn" 2>/dev/null
	logmsg "配置异常: 正在恢复 (enable=[$(nvram get ddns_enable_x)] server=[$(nvram get ddns_server_x)] host=[$(nvram get ddns_hostname_x)])"
	[ -z "$(nvram get ddns_server_x)" ]   && nvram set ddns_server_x=$WANT_SERVER
	[ -z "$(nvram get ddns_hostname_x)" ] && nvram set ddns_hostname_x=$WANT_HOST
	[ -z "$(nvram get ddns_username_x)" ] && nvram set ddns_username_x=$WANT_USER
	nvram set ddns_enable_x=1
	nvram set ddns_return_code=""
	nvram commit
	force_reregister
}

# 强制重新上报(关键: 必须先清掉固件"记住的上次IP", 否则它会跳过上报)
force_reregister() {
	nvram unset ddns_ipaddr 2>/dev/null
	nvram unset ddns_updated 2>/dev/null
	nvram set ddns_return_code=""
	nvram set ddns_enable_x=1
	nvram commit
	rm -f /tmp/ddns.cache 2>/dev/null
	rm -rf /var/cache/inadyn/* 2>/dev/null
	service restart_ddns >/dev/null 2>&1
}

# 重新拨号(带冷却)
redial() {
	now=`date +%s`
	last=`cat "$STATE/redial.last" 2>/dev/null || echo 0`
	if [ "$last" -gt 0 ] && [ $((now - last)) -lt "$REDIAL_COOLDOWN" ]; then
		logmsg "重拨冷却中($((now - last))秒 < ${REDIAL_COOLDOWN}秒), 本轮跳过"
		return 1
	fi
	echo "$now" > "$STATE/redial.last"
	logmsg "开始重新拨号: $1"
	service restart_wan >/dev/null 2>&1
	# 最多等 120 秒, 期间确认能上网
	i=0
	while [ $i -lt 24 ]; do
		sleep 5
		i=$((i + 1))
		[ "$(nvram get wan0_state_t)" = "2" ] || continue
		if net_ok; then
			logmsg "重拨成功, 上网已恢复 (WAN IP=$(pub_ip)), 立即强制上报 DDNS"
			# 不等下一轮 IP 核对才发现域名还是旧 IP(实测曾空窗 9 分钟)
			force_reregister
			return 0
		fi
	done
	logmsg "重拨后仍未恢复上网"
	return 1
}

#==================================================================
# 主流程
#==================================================================
MINUTE=`date +%M`
# 每分钟的"第几分钟"用来错开上网检查(避免每分钟都发请求)
NOWSEC=`date +%s`
LASTNET=`cat "$STATE/net.last" 2>/dev/null || echo 0`
DO_NET=0
[ $((NOWSEC - LASTNET)) -ge $((NETCHECK_EVERY * 60)) ] && DO_NET=1

#--- 1. 配置自愈 ---
want_ok || repair_config

#--- 心跳: 每 10 分钟留一条, 证明检测在跑(否则正常时日志一片空白, 看不出死活) ---
HB=`cat "$STATE/heartbeat" 2>/dev/null || echo 0`
if [ $((NOWSEC - HB)) -ge 600 ]; then
	echo "$NOWSEC" > "$STATE/heartbeat"
	logmsg "心跳: 检测正常 (WAN=$(pub_ip) 域名解析=$(dns_ip) cron已生效)"
fi

#--- 2. 上网检查(按间隔) ---
if [ "$DO_NET" = "1" ]; then
	echo "$NOWSEC" > "$STATE/net.last"
	if net_ok; then
		logmsg "上网检查: 正常"
		echo 0 > "$STATE/net.fail"
	else
		nf=`cat "$STATE/net.fail" 2>/dev/null || echo 0`
		nf=$((nf + 1))
		echo "$nf" > "$STATE/net.fail"
		logmsg "上网检查: 第 $nf 次不通 (wan0_state_t=$(nvram get wan0_state_t) IP=$(pub_ip))"
		if [ "$nf" -ge "$NET_FAIL_MAX" ]; then
			echo 0 > "$STATE/net.fail"
			if [ "$REDIAL" = "1" ]; then
				redial "连续 $nf 次无法上网, 判定 WAN 假死"
			else
				logmsg "已判定 WAN 假死, 但自动重拨未开启(请手动点「重新拨号」)"
			fi
		fi
	fi
fi

#--- 3. IP 核对(每分钟都做, 但只用本地数据, 便宜) ---
if [ "$IPCHECK" = "1" ]; then
	WAN=`pub_ip`
	DNS=`dns_ip`

	if [ -z "$DNS" ]; then
		# 解析不到: 可能是 DDNS 记录坏了, 也可能是断网
		if net_ok; then
			logmsg "IP核对: 域名 [$(hostname_x)] 解析不到(但能上网) -> 强制重新上报"
			force_reregister
		fi
	elif [ "$DNS" = "$WAN" ]; then
		# 一致: 清掉失败计数, 什么都不用做(这是绝大多数情况, 零网络开销)
		echo 0 > "$STATE/ip.fail" 2>/dev/null
	else
		# 不一致: 这时候才去查外部服务确认
		REAL=`ext_ip`
		if [ -n "$REAL" ] && [ "$REAL" != "$WAN" ]; then
			logmsg "IP核对: nvram WAN=[$WAN] 但实际出口=[$REAL], 以实际为准"
			WAN="$REAL"
		fi
		if [ "$DNS" = "$WAN" ]; then
			echo 0 > "$STATE/ip.fail" 2>/dev/null
		else
			ipf=`cat "$STATE/ip.fail" 2>/dev/null || echo 0`
			ipf=$((ipf + 1))
			echo "$ipf" > "$STATE/ip.fail"
			logmsg "IP核对: 不一致(解析=$DNS 应为=$WAN) 第 $ipf 次 -> 清缓存重新上报"
			force_reregister
			# 等上报生效后再复查一次
			i=0
			FIXED=0
			while [ $i -lt 4 ]; do
				sleep 10
				[ "`dns_ip`" = "$WAN" ] && { FIXED=1; break; }
				i=$((i + 1))
			done
			if [ "$FIXED" = "1" ]; then
				logmsg "IP核对: 已修正, 域名现在指向 [$WAN]"
				echo 0 > "$STATE/ip.fail"
			else
				logmsg "IP核对: 上报后仍未生效(解析=`dns_ip`)"
				if [ "$ipf" -ge "$IPFAIL_MAX" ]; then
					echo 0 > "$STATE/ip.fail"
					if [ "$REDIAL" = "1" ]; then
						redial "IP核对连续 $ipf 次修不好"
					else
						logmsg "IP核对: 连续 $ipf 次失败, 但自动重拨未开启"
					fi
				fi
			fi
		fi
	fi
fi

#--- 4. 刷新网页状态(每次运行都刷, 保证页面时间戳是新的) ---
# 先记下"本轮真正跑完的时刻", 供页面显示「最近一次检查」。
# 不能再用"日志最后一行"当检查时间: 正常时日志只有上网检查(每 POLL 秒)
# 和心跳(每 10 分钟)才产生, 该字段会凭空滞后 2~3 分钟, 看着像停摆。
date '+%F %T' > "$STATE/lastrun.txt" 2>/dev/null
[ -x /koolshare/scripts/autoddns_status.sh ] && /koolshare/scripts/autoddns_status.sh
[ -x /koolshare/scripts/autoddns_cfgload.sh ] && /koolshare/scripts/autoddns_cfgload.sh

exit 0
