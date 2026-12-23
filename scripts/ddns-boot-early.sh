#!/bin/sh
#==========================================================================
# ddns-boot-early.sh -- 开机早期入口(所有开机钩子都调它)
#
# 现在的架构: 检测由 crond 每分钟执行 ddns-check.sh 完成。
# 这个脚本只负责"开机时立刻检查一次", 让手边的故障尽快被修掉,
# 不需要再启动任何常驻进程(旧版常驻进程曾因 sleep 卡死而彻底停摆)。
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin

ENABLE=`dbus get autoddns_enable 2>/dev/null`
[ -z "$ENABLE" ] && ENABLE=1
[ "$ENABLE" != "1" ] && exit 0

# 关键: cru 条目写在 /var/spool/cron/crontabs (tmpfs), 重启后必然丢失。
# 安装时注册的那条不会自己回来, 所以每次开机都在这里幂等补一次。
# 实测: 2.3.1 重启后 cru l 里只剩固件自带条目, 插件再也不会被 cron 拉起。
cru l 2>/dev/null | grep -q "ddns-check.sh" || cru a autoddns_check "*/1 * * * * /jffs/scripts/ddns-check.sh cron"

[ -x /jffs/scripts/ddns-check.sh ] || exit 0

# 防并发: 多个钩子同时触发时, 只有拿到锁的那个执行
if mkdir /tmp/ddns-boot.lock 2>/dev/null; then
	(
		sleep 3
		rmdir /tmp/ddns-boot.lock 2>/dev/null
	) &
	/jffs/scripts/ddns-check.sh boot >/dev/null 2>&1 &
fi
exit 0
