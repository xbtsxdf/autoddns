#!/bin/sh
#==========================================================================
# autoddns_config.sh -- 保存配置, 并按"开机自启动"开关启停 cron 定时检查
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

ENABLE=`dbus get autoddns_enable 2>/dev/null`
HOST=`dbus get autoddns_hostname 2>/dev/null`
POLL=`dbus get autoddns_poll 2>/dev/null`
IPCHK=`dbus get autoddns_ipcheck 2>/dev/null`
RDL=`dbus get autoddns_redial 2>/dev/null`

[ -z "$ENABLE" ] && ENABLE=1
[ -z "$HOST" ] && HOST=`nvram get ddns_hostname_x`
[ -z "$POLL" ] && POLL=180
[ -z "$IPCHK" ] && IPCHK=1
[ -z "$RDL" ] && RDL=0

case "$POLL" in ''|*[!0-9]*) POLL=180;; esac
[ "$POLL" -lt 60 ] && POLL=60
[ "$POLL" -gt 3600 ] && POLL=3600
[ "$ENABLE" != "1" ] && ENABLE=0
[ "$IPCHK" != "1" ] && IPCHK=0
[ "$RDL" != "1" ] && RDL=0

dbus set autoddns_enable="$ENABLE"
dbus set autoddns_ipcheck="$IPCHK"
dbus set autoddns_redial="$RDL"
dbus set autoddns_config="${ENABLE}|${HOST}|${POLL}|${IPCHK}|${RDL}"

SRV=`nvram get ddns_server_x`
[ -z "$SRV" ] && SRV="WWW.ASUS.COM"
USR=`nvram get ddns_username_x`
[ -z "$USR" ] && USR=`echo "$HOST" | cut -d. -f1`
mkdir -p /jffs/configs
cat > /jffs/configs/ddns-bootrepair.conf <<EOF
WANT_SERVER=${SRV}
WANT_HOST=${HOST}
WANT_USER=${USR}
POLL=${POLL}
IPCHECK=${IPCHK}
REDIAL=${RDL}
EOF

echo "配置已保存: 自启动=${ENABLE} 域名=${HOST} 上网检查间隔=${POLL}秒 IP核对=${IPCHK} 自动重拨=${RDL}"

# ---------- 管理 cron 定时任务 ----------
# 旧的常驻守护进程一律停掉(它曾因 sleep 卡死导致检测停摆)
killall ddns-bootrepair.sh 2>/dev/null
for p in $(pidof ddns-bootrepair.sh); do kill -9 $p 2>/dev/null; done
rm -rf /var/lock/ddns-bootrepair.lock /tmp/ddns-check.lock

# 先把可能存在的旧条目删掉(忽略错误)
cru d autoddns_check 2>/dev/null
cru d ddns_check 2>/dev/null

if [ "$ENABLE" = "1" ] && [ -x /jffs/scripts/ddns-check.sh ]; then
	# 每分钟执行一次(上网检查的间隔由脚本内部按 POLL 控制)
	cru a autoddns_check "*/1 * * * * /jffs/scripts/ddns-check.sh cron"
	echo "定时检查已启用: 每分钟执行一次 (进程 $(pidof crond | wc -w) 个 crond)"
	# 立刻跑一次, 不用等下一分钟
	/jffs/scripts/ddns-check.sh config-change >/dev/null 2>&1 &
else
	echo "定时检查已停用: 重启后也不会自动运行"
fi

# 刷新网页读的配置
[ -x /koolshare/scripts/autoddns_cfgload.sh ] && /koolshare/scripts/autoddns_cfgload.sh
[ -x /koolshare/scripts/autoddns_status.sh ] && /koolshare/scripts/autoddns_status.sh
exit 0
