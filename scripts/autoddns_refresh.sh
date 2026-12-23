#!/bin/sh
#==========================================================================
# autoddns_refresh.sh -- 网页"刷新状态"按钮调用
# 重新生成状态文件和配置文件的 js(不是只读取旧文件)
#==========================================================================
export PATH=/sbin:/bin:/usr/sbin:/usr/bin:/opt/bin:/opt/sbin

[ -x /koolshare/scripts/autoddns_status.sh ] && /koolshare/scripts/autoddns_status.sh
[ -x /koolshare/scripts/autoddns_cfgload.sh ] && /koolshare/scripts/autoddns_cfgload.sh

echo "状态已刷新: WAN=$(nvram get wan0_ipaddr) DDNS=$(nvram get ddns_ipaddr) enable=$(nvram get ddns_enable_x) host=$(nvram get ddns_hostname_x)"
exit 0
