#!/bin/sh
#==========================================================================
# install.sh -- DDNS 自愈 插件安装脚本 (koolshare 软件中心)
# 用法: sh install.sh   (或直接离线安装本插件包)
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

KS=/koolshare
NAME=autoddns
VERSION=2.4.0
DIR=`dirname $0`
[ "$DIR" = "." ] && DIR=`pwd`

echo "=========================================="
echo " 安装: DDNS 自愈 (${NAME} ${VERSION})"
echo "=========================================="
echo

# ---------- 0. 环境检查 ----------
if [ ! -d "$KS" ]; then
	echo "[错误] 未找到 $KS, 本插件需要 koolshare 软件中心环境"
	exit 1
fi
if [ "`nvram get jffs2_scripts`" != "1" ]; then
	echo "[警告] JFFS 自定义脚本未开启, 正在开启..."
	nvram set jffs2_scripts=1
	nvram commit
fi

# ---------- 1. 安装网页文件 ----------
echo "[1/6] 安装网页文件..."
mkdir -p $KS/webs
cp -f "$DIR/webs/Module_${NAME}.asp" $KS/webs/Module_${NAME}.asp
# qcasoft/rogsoft 等平台可能还要求 /jffs/webs
[ -d /jffs/webs ] && cp -f "$DIR/webs/Module_${NAME}.asp" /jffs/webs/Module_${NAME}.asp

# ---------- 2. 安装图标 ----------
echo "[2/6] 安装图标与前端 JS..."
mkdir -p $KS/res
[ -f "$DIR/res/icon-${NAME}.png" ] && cp -f "$DIR/res/icon-${NAME}.png" $KS/res/icon-${NAME}.png
[ -f "$DIR/res/${NAME}.js" ] && cp -f "$DIR/res/${NAME}.js" $KS/res/${NAME}_v240.js
# 旧版前端文件(带旧版本号)必须删掉, 否则可能被页面/缓存继续引用
rm -f $KS/res/${NAME}_v220.js $KS/res/${NAME}_v230.js $KS/res/${NAME}_v231.js $KS/res/${NAME}.js
[ -f "$DIR/res/version.js" ] && cp -f "$DIR/res/version.js" $KS/res/version.js

# ---------- 3. 安装脚本 ----------
echo "[3/6] 安装脚本..."
mkdir -p $KS/scripts
for f in autoddns_status.sh autoddns_config.sh autoddns_repair.sh autoddns_cfgload.sh autoddns_refresh.sh autoddns_verify.sh autoddns_redial.sh; do
	cp -f "$DIR/scripts/$f" $KS/scripts/$f
	chmod 755 $KS/scripts/$f
done

# ---------- 4. 安装检测脚本 ----------
echo "[4/6] 安装检测脚本..."
mkdir -p /jffs/scripts /jffs/configs
# 新版: cron 每分钟执行 ddns-check.sh(不再用常驻死循环)
for f in ddns-check.sh ddns-boot-early.sh; do
	if [ -f "$DIR/scripts/$f" ]; then
		cp -f "$DIR/scripts/$f" /jffs/scripts/$f
		chmod 755 /jffs/scripts/$f
		[ -d /cifs2/scripts ] && cp -f "/jffs/scripts/$f" "/cifs2/scripts/$f" 2>/dev/null
	fi
done
# 停掉旧的常驻进程(历史遗留)
killall ddns-bootrepair.sh 2>/dev/null
for p in $(pidof ddns-bootrepair.sh); do kill -9 $p 2>/dev/null; done
rm -f /jffs/scripts/ddns-bootrepair.sh /koolshare/scripts/ddns-bootrepair.sh 2>/dev/null
rm -f /cifs2/scripts/ddns-bootrepair.sh 2>/dev/null
rm -rf /var/lock/ddns-bootrepair.lock /tmp/ddns-check.lock

# 清理历史交付残留: v2.1 遗留的 koolshare 入口脚本(引用已删除的 ddns-bootrepair.sh)
# 与早期重复的钩子备份, 避免以后误执行/误还原
rm -f /koolshare/scripts/ddns-boot-early.sh
rm -f /jffs/scripts/services-start.bak-ddns /jffs/scripts/wan-start.bak-ddns
rm -f /cifs2/scripts/services-start.bak-ddns /cifs2/scripts/wan-start.bak-ddns
rm -f /tmp/hook-probe.log

cat > /jffs/configs/ddns-bootrepair.conf <<EOF
WANT_HOST=`dbus get autoddns_hostname 2>/dev/null`
POLL=`dbus get autoddns_poll 2>/dev/null`
IPCHECK=`dbus get autoddns_ipcheck 2>/dev/null`
REDIAL=`dbus get autoddns_redial 2>/dev/null`
EOF
chmod 755 /jffs/scripts/ddns-check.sh /jffs/scripts/ddns-boot-early.sh 2>/dev/null

# ---------- 5. 注册开机钩子 ----------
echo "[5/6] 注册开机钩子..."
mkdir -p /jffs/scripts-bak-autoddns
HOOKCMD='[ -x /jffs/scripts/ddns-boot-early.sh ] && /jffs/scripts/ddns-boot-early.sh >/dev/null 2>&1 &'

for h in init-start services-start wan-start; do
	# 只在钩子还是"原件"时才备份: 已含本插件行的文件是我们改过的,
	# 拿它当原件备份会导致卸载时"还原"出一个仍带插件行的钩子。
	[ -f "/jffs/scripts/$h" ] && [ ! -f "/jffs/scripts-bak-autoddns/$h" ] && ! grep -q "ddns-boot-early" "/jffs/scripts/$h" && cp "/jffs/scripts/$h" "/jffs/scripts-bak-autoddns/$h"
	if [ ! -f "/jffs/scripts/$h" ]; then
		printf '#!/bin/sh\n%s\n' "$HOOKCMD" > "/jffs/scripts/$h"
	fi
	grep -q "ddns-boot-early" "/jffs/scripts/$h" || printf '%s\n' "$HOOKCMD" >> "/jffs/scripts/$h"
	chmod 755 "/jffs/scripts/$h"
done

# service-event: 高频复查(仅异常时才动作)
[ -f /jffs/scripts/service-event ] && [ ! -f /jffs/scripts-bak-autoddns/service-event ] && ! grep -q "ddns-boot-early" /jffs/scripts/service-event && cp /jffs/scripts/service-event /jffs/scripts-bak-autoddns/service-event
if ! grep -q "ddns-boot-early" /jffs/scripts/service-event 2>/dev/null; then
	cat > /jffs/scripts/service-event <<'EOS'
#!/bin/sh
if [ "$(nvram get ddns_enable_x)" != "1" ] || [ -z "$(nvram get ddns_hostname_x)" ]; then
	[ -x /jffs/scripts/ddns-boot-early.sh ] && /jffs/scripts/ddns-boot-early.sh >/dev/null 2>&1 &
fi
exit 0
EOS
	: # 注意: 必须保留上面的双引号, 否则 nvram 值为空时 test 会报语法错
	chmod 755 /jffs/scripts/service-event
fi

# 同步钩子到内置 JFFS
if [ -d /cifs2/scripts ]; then
	for h in init-start services-start wan-start service-event; do
		cp -f "/jffs/scripts/$h" "/cifs2/scripts/$h" 2>/dev/null
		chmod 755 "/cifs2/scripts/$h" 2>/dev/null
	done
fi

# ---------- 6. 初始化配置并注册到软件中心 ----------
echo "[6/6] 初始化配置并注册到软件中心..."
# 保留用户已有设置, 只在首次安装(没有值时)写默认值
[ -z "`dbus get autoddns_enable`" ] && dbus set autoddns_enable="1"
[ -z "`dbus get autoddns_hostname`" ] && dbus set autoddns_hostname="`nvram get ddns_hostname_x`"
[ -z "`dbus get autoddns_hostname`" ] && dbus set autoddns_hostname="`nvram get ddns_hostname`"
[ -z "`dbus get autoddns_poll`" ] && dbus set autoddns_poll="180"
[ -z "`dbus get autoddns_ipcheck`" ] && dbus set autoddns_ipcheck="1"
[ -z "`dbus get autoddns_redial`" ] && dbus set autoddns_redial="1"
dbus set autoddns_config="`dbus get autoddns_enable`|`dbus get autoddns_hostname`|`dbus get autoddns_poll`|`dbus get autoddns_ipcheck`|`dbus get autoddns_redial`"

if [ -z "`dbus get autoddns_hostname`" ]; then
	echo "[提示] 没有检测到 DDNS 域名 (可能是路由器还没配置 DDNS)"
	echo "       安装完成后请进入插件页面, 把「DDNS 域名」填成你自己的域名, 然后点「保存设置」"
fi

# 写入脚本配置文件(含 IP 核对与自动重拨开关)
mkdir -p /jffs/configs
SRV=`nvram get ddns_server_x`
[ -z "$SRV" ] && SRV="WWW.ASUS.COM"
USR=`nvram get ddns_username_x`
[ -z "$USR" ] && USR=`dbus get autoddns_hostname | cut -d. -f1`
cat > /jffs/configs/ddns-bootrepair.conf <<EOF
WANT_SERVER=${SRV}
WANT_HOST=`dbus get autoddns_hostname`
WANT_USER=${USR}
POLL=`dbus get autoddns_poll`
IPCHECK=`dbus get autoddns_ipcheck`
REDIAL=`dbus get autoddns_redial`
EOF

# 兼容旧版本键名
dbus remove autoddns_auto_repair 2>/dev/null

dbus set softcenter_module_${NAME}_install=1
dbus set softcenter_module_${NAME}_name=${NAME}
dbus set softcenter_module_${NAME}_title="DDNS 自愈"
dbus set softcenter_module_${NAME}_version=${VERSION}
dbus set softcenter_module_${NAME}_description="开机自动检查 DDNS, 被固件清空时自动恢复并重新注册"
dbus set softcenter_module_${NAME}_home_url="Module_${NAME}.asp"

# 生成网页读的配置文件
[ -x $KS/scripts/autoddns_cfgload.sh ] && $KS/scripts/autoddns_cfgload.sh

# 生成网页读的状态文件
[ -x $KS/scripts/autoddns_status.sh ] && $KS/scripts/autoddns_status.sh

# 注册 cron 定时检查(每分钟一次; 是否执行由 autoddns_enable 决定)
cru d autoddns_check 2>/dev/null
if [ "`dbus get autoddns_enable`" = "1" ] && [ -x /jffs/scripts/ddns-check.sh ]; then
	cru a autoddns_check "*/1 * * * * /jffs/scripts/ddns-check.sh cron"
	echo "定时检查已注册: $(cru l 2>/dev/null | grep autoddns_check)"
	/jffs/scripts/ddns-check.sh install >/dev/null 2>&1 &
	sleep 8
else
	echo "开机自启动为关闭状态, 不注册定时检查"
fi

echo
echo "=========================================="
echo " 安装完成"
echo " 插件入口: 软件中心 -> DDNS 自愈"
echo " 网页文件: $KS/webs/Module_${NAME}.asp"
echo " 图标文件: $KS/res/icon-${NAME}.png"
echo " 检测脚本: /jffs/scripts/ddns-check.sh  (由 crond 每分钟执行)"
echo " 定时任务: $(cru l 2>/dev/null | grep -c autoddns_check) 条"
echo " 日志文件: /jffs/ddns-bootrepair.log"
echo "=========================================="
exit 0
