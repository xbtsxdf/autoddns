#!/bin/sh
#==========================================================================
# autoddns_status.sh -- 输出插件状态(JSON), 供网页 Status 页面调用
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

CFG=`dbus get autoddns_config 2>/dev/null`
[ -z "$CFG" ] && CFG="1|`nvram get ddns_hostname_x`|180"

AUTO=`dbus get autoddns_enable 2>/dev/null`
[ -z "$AUTO" ] && AUTO=`dbus get autoddns_auto_repair 2>/dev/null`
[ -z "$AUTO" ] && AUTO=`echo "$CFG" | cut -d'|' -f1`
HOST=`echo "$CFG" | cut -d'|' -f2`
POLL=`echo "$CFG" | cut -d'|' -f3`
[ -z "$AUTO" ] && AUTO=1
[ -z "$HOST" ] && HOST=`nvram get ddns_hostname_x`
[ -z "$POLL" ] && POLL=180

# 定时检查状态(cron 方案: 每分钟由 crond 执行 ddns-check.sh)
CRONN=`cru l 2>/dev/null | grep -c autoddns_check`
NRUN="$CRONN"
LASTCHECK=`cat /tmp/ddns-check/lastrun.txt 2>/dev/null`
# 兼容旧版本: 没有 lastrun.txt 时退回"最后一条日志时间"
[ -z "$LASTCHECK" ] && LASTCHECK=`grep "\[check\]" /jffs/ddns-bootrepair.log 2>/dev/null | tail -1 | cut -c1-19`
[ -z "$LASTCHECK" ] && LASTCHECK="暂无记录"
if [ "$AUTO" != "1" ]; then
	GUARD="已关闭自启动"
elif [ "$CRONN" -gt 0 ] 2>/dev/null; then
	GUARD="运行中 (每分钟检查)"
else
	GUARD="定时任务丢失! 请重新保存设置"
fi

UP=`cut -d' ' -f1 /proc/uptime 2>/dev/null`
KERNEL=`uname -r`
if [ "$UP" -lt 180 ] 2>/dev/null; then
	TXT="开机中"
else
	TXT="正常运行"
fi

E=`nvram get ddns_enable_x`
[ "$E" = "1" ] && ESTXT="已开启" || ESTXT="已关闭"

# 是否启用 IP 自动核对
IPC=`dbus get autoddns_ipcheck 2>/dev/null`
[ -z "$IPC" ] && IPC=`grep -o 'IPCHECK=[01]' /jffs/configs/ddns-bootrepair.conf 2>/dev/null | cut -d= -f2`
[ -z "$IPC" ] && IPC=1

# 当前公网 IP: 优先用 ddns_ipaddr(固件最近一次上报给 DDNS 的 IP)
# 依次回退到实时 WAN IP; 不要用 wan0_realip_ip, 某些情况下它是旧值
IP4=`nvram get ddns_ipaddr`
[ -z "$IP4" ] && IP4=`nvram get wan0_ipaddr`
[ -z "$IP4" ] && IP4=`nvram get wan0_realip_ip`
RC=`nvram get ddns_return_code_chk`
UPD=`nvram get ddns_updated`

# DNS 解析结果(用于和真实 IP 对比)
# 只取答案段(Name: 之后) + 纯 IPv4。不能简单取第一行 Address,
# 那会把 DNS 服务器地址(223.5.5.5 public1.alidns.com)当成解析结果。
DNS=""
[ -n "$HOST" ] && DNS=`nslookup "$HOST" 223.5.5.5 2>/dev/null \
	| awk '/^Name:/{f=1} f' \
	| sed -n 's/^Address [0-9]*: //p' \
	| awk '{print $1}' \
	| grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' \
	| head -n 1`

# 外部服务看到的真实出口 IP(比 nvram 权威, 用来发现"IP变了但固件没上报")
EXTIP=`curl -s --connect-timeout 4 --max-time 8 "http://members.3322.org/dyndns/getip" 2>/dev/null | tr -d ' \r\n'`
case "$EXTIP" in
	[0-9]*.[0-9]*.[0-9]*.[0-9]*) ;;
	*) EXTIP="" ;;
esac

# 用于判定/展示的"真实公网 IP": 优先用外部服务的结果
REAL="$EXTIP"
[ -z "$REAL" ] && REAL="$IP4"

# 上网是否真的可用(DNS + HTTP), 用来发现 PPPoE 假死
NETR=`curl -s -o /dev/null -w "%{http_code}" --connect-timeout 4 --max-time 8 http://www.baidu.com 2>/dev/null`
case "$NETR" in
	200|204|301|302) NETOK="ok"; NETTXT="可以正常上网 (HTTP $NETR)";;
	000|"") NETOK="bad"; NETTXT="无法上网! 出网已断 (HTTP 无响应)";;
	*) NETOK="warn"; NETTXT="状态异常 (HTTP $NETR)";;
esac

# 自动重拨开关
RDL=`dbus get autoddns_redial 2>/dev/null`
[ -z "$RDL" ] && RDL=`grep -o 'REDIAL=[01]' /jffs/configs/ddns-bootrepair.conf 2>/dev/null | cut -d= -f2`
[ -z "$RDL" ] && RDL=0

# 定时检查是否还在(cron 条目)
if [ "$CRONN" -gt 0 ]; then
	CRONOK="on"; CRONTXT="已启用 (每分钟检查一次)"
else
	CRONOK="off"; CRONTXT="未启用!"
fi

# IP 核对结论
if [ "$IPC" != "1" ]; then
	IPOK="off"; IPTXT="已关闭自动核对"
elif [ -z "$DNS" ] || [ -z "$REAL" ]; then
	IPOK="unknown"; IPTXT="无法判定(缺少解析或公网IP)"
elif [ "$DNS" = "$REAL" ]; then
	IPOK="ok"; IPTXT="一致 ($DNS)"
else
	IPOK="bad"; IPTXT="不一致: 解析=$DNS 实际=$REAL"
fi

if [ "$E" = "1" ] && [ "$IPOK" = "ok" ] && [ "$UPD" = "1" ]; then
	OK=1; OKTXT="正常"
else
	OK=0; OKTXT="注意"
fi

RUNDAY=`date '+%F %T'`

# 累计修复次数(从日志里数)
FIXN=0
[ -f /jffs/ddns-bootrepair.log ] && FIXN=`grep -c "修复后:" /jffs/ddns-bootrepair.log 2>/dev/null`
[ -z "$FIXN" ] && FIXN=0

# IP 核对: 累计自动修正次数 + 上次核对结果
IPFIX=0
[ -f /jffs/ddns-bootrepair.log ] && IPFIX=`grep -c "IP核对: 重新注册成功" /jffs/ddns-bootrepair.log 2>/dev/null`
[ -z "$IPFIX" ] && IPFIX=0
IPLAST=`grep "IP核对" /jffs/ddns-bootrepair.log 2>/dev/null | tail -n 1 | cut -c1-19`
[ -z "$IPLAST" ] && IPLAST="暂无记录"
FIXLAST=`grep "修复后:" /jffs/ddns-bootrepair.log 2>/dev/null | tail -n 1 | cut -c1-19`
[ -z "$FIXLAST" ] && FIXLAST="暂无记录"

# 本次采集时间(绝对时间)
# 说明: 这台固件的 BusyBox 没有 stat, date 也不支持 -d, 算不出可靠的"x 分钟前",
#       所以直接显示绝对时间, 你自己一眼就能判断数据是不是新鲜的。
STAMP=`date +%Y%m%d%H%M%S`
AGE="$RUNDAY"

# 输出成网页可直接用 <script src> 加载的形式
# 注意: 变量名必须与 /res/autoddns.js 里读取的名字一致
cat > /jffs/.koolshare/res/autoddns_status.htm <<EOF
autoddns_stamp = $STAMP;
autoddns_status = {
"auto":"$AUTO",
"host":"$HOST",
"server":"`nvram get ddns_server_x`",
"poll":"$POLL",
"uptime":"${UP}",
"uptime_txt":"$TXT",
"enable":"$E",
"enable_txt":"$ESTXT",
"ipv4":"$IP4",
"dns":"$DNS",
"rc":"$RC",
"updated":"$UPD",
"ok":"$OK",
"ok_txt":"$OKTXT",
"ipcheck":"$IPC",
"ip_ok":"$IPOK",
"ip_txt":"$IPTXT",
"net_ok":"$NETOK",
"net_txt":"$NETTXT",
"redial_on":"$RDL",
"ip_fix":"$IPFIX",
"ip_last":"$IPLAST",
"ext_ip":"$EXTIP",
"running":"$NRUN",
"guard_txt":"$GUARD",
"cron_ok":"$CRONOK",
"cron_txt":"$CRONTXT",
"cron_count":"$CRONN",
"last_check":"$LASTCHECK",
"fix_count":"$FIXN",
"last_run":"$FIXLAST",
"log_time":"$RUNDAY",
"age_txt":"$AGE",
"log":"/jffs/ddns-bootrepair.log",
"kernel":"$KERNEL"
};
EOF

# 同时保留一份纯文本(方便命令行查看)
cat > /tmp/autoddns_status.json <<EOF2
autoddns_auto=$AUTO
autoddns_host=$HOST
autoddns_poll=$POLL
ddns_enable_x=$E
ddns_hostname=$HOST
ddns_ipv4=$IP4
ddns_dns=$DNS
ddns_rc=$RC
ddns_updated=$UPD
guard_running=$NRUN
fix_count=$FIXN
last_run=$LASTRUN
EOF2

exit 0
