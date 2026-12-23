#!/bin/sh
#==========================================================================
# uninstall.sh -- DDNS 自愈 插件卸载脚本
# 会把 /jffs/scripts/ 里的钩子恢复成本插件安装前的样子
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

KS=/koolshare
NAME=autoddns

echo "=========================================="
echo " 卸载: DDNS 自愈"
echo "=========================================="

echo "[1/5] 停止守护进程..."
killall ddns-bootrepair.sh 2>/dev/null

echo "[2/5] 还原开机钩子..."
if [ -d /jffs/scripts-bak-autoddns ]; then
	for h in init-start services-start wan-start service-event; do
		if [ -f "/jffs/scripts-bak-autoddns/$h" ]; then
			cp -f "/jffs/scripts-bak-autoddns/$h" "/jffs/scripts/$h"
			echo "  已还原 $h"
		else
			# 备份里没有 = 当初是本插件新建的, 直接删掉
			rm -f "/jffs/scripts/$h"
			echo "  已删除本插件新建的 $h"
		fi
		[ -d /cifs2/scripts ] && { cp -f "/jffs/scripts/$h" "/cifs2/scripts/$h" 2>/dev/null || rm -f "/cifs2/scripts/$h"; }
	done
else
	echo "  未找到备份目录, 改为逐条清理钩子内容"
	for h in init-start services-start wan-start service-event; do
		[ -f "/jffs/scripts/$h" ] && sed -i '/ddns-boot-early/d' "/jffs/scripts/$h"
		[ -f "/cifs2/scripts/$h" ] && sed -i '/ddns-boot-early/d' "/cifs2/scripts/$h"
	done
fi

echo "[3/5] 删除脚本文件..."
# 停掉 cron 定时任务
cru d autoddns_check 2>/dev/null
cru d ddns_check 2>/dev/null
# 停掉历史遗留的常驻进程
killall ddns-bootrepair.sh 2>/dev/null
for p in $(pidof ddns-bootrepair.sh); do kill -9 $p 2>/dev/null; done
rm -rf /var/lock/ddns-bootrepair.lock /tmp/ddns-check.lock /tmp/ddns-check /tmp/ddns-boot.lock

for f in ddns-bootrepair.sh ddns-check.sh ddns-boot-early.sh; do
	rm -f /jffs/scripts/$f $KS/scripts/$f /cifs2/scripts/$f
done
for f in autoddns_status.sh autoddns_config.sh autoddns_repair.sh autoddns_cfgload.sh autoddns_refresh.sh autoddns_verify.sh autoddns_redial.sh; do
	rm -f $KS/scripts/$f
done

echo "[4/5] 删除网页与图标..."
rm -f $KS/webs/Module_${NAME}.asp
rm -f /jffs/webs/Module_${NAME}.asp 2>/dev/null
rm -f $KS/res/icon-${NAME}.png
rm -f $KS/res/${NAME}.js $KS/res/version.js
rm -f $KS/res/${NAME}_v*.js $KS/res/${NAME}_cfg.js $KS/res/${NAME}_status.htm
rm -f /jffs/.koolshare/res/${NAME}_status.htm /jffs/.koolshare/res/${NAME}_cfg.js
# 早期版本留下的重复备份钩子(内容与本插件备份目录重复), 一并清掉
rm -f /jffs/scripts/services-start.bak-ddns /jffs/scripts/wan-start.bak-ddns
rm -f /cifs2/scripts/services-start.bak-ddns /cifs2/scripts/wan-start.bak-ddns

echo "[5/5] 清理注册信息与配置..."
for k in install name title version description home_url; do
	dbus remove softcenter_module_${NAME}_${k}
done
dbus remove autoddns_config
dbus remove autoddns_enable
dbus remove autoddns_auto_repair
dbus remove autoddns_hostname
dbus remove autoddns_poll
dbus remove autoddns_ipcheck
dbus remove autoddns_redial
rm -f /jffs/configs/ddns-bootrepair.conf

echo
echo "=========================================="
echo " 卸载完成 (日志文件保留在 /jffs/ddns-bootrepair.log)"
echo " 注意: DDNS 本身的配置没有被改动"
echo "=========================================="
exit 0
