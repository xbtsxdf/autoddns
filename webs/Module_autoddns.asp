<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta HTTP-EQUIV="Pragma" CONTENT="no-cache" />
<meta HTTP-EQUIV="Expires" CONTENT="-1" />
<link rel="shortcut icon" href="images/favicon.png" />
<link rel="icon" href="images/favicon.png" />
<link rel="stylesheet" type="text/css" href="index_style.css" />
<link rel="stylesheet" type="text/css" href="form_style.css" />
<link rel="stylesheet" type="text/css" href="usp_style.css" />
<link rel="stylesheet" type="text/css" href="ParentalControl.css" />
<link rel="stylesheet" type="text/css" href="css/icon.css" />
<link rel="stylesheet" type="text/css" href="css/element.css" />
<link rel="stylesheet" type="text/css" href="/res/softcenter.css" />
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/validator.js"></script>
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/res/softcenter.js"></script>
<!-- 注意: 本固件 httpd 会在 .asp 响应中插入 NUL 字节(0x00),
     页面内嵌的 <script> 会整块失效, 因此本页所有逻辑都放在外部 js 里 -->
<script type="text/javascript" src="/res/autoddns_v240.js"></script>
<script type="text/javascript" src="/res/version.js"></script>
</head>

<!-- 说明: 对比了同固件里能正常嵌入软件中心的插件(rustdesk / usb2jffs),
     它们的 body 都带 id="app" 和 skin 属性, 框架的 css/js 靠这两个渲染外框
     (顶部横幅 + 左侧导航 + 返回按钮)。缺了它们页面就是"光秃秃"的独立页。 -->
<body id="app" skin='<% nvram_get("sc_skin"); %>' onload="autoddns_init();">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>

<!-- 本页面通过 /_api/ 接口读写配置(JSON), 不再使用 form 提交 -->
<div id="autoddns-root"></div>

<table class="content" align="center" cellpadding="0" cellspacing="0">
<tr><td>

<!-- 标题 + 返回按钮: 完全照抄同固件里 rustdesk / usb2jffs 的写法,
     它们就是用这个"返回软件中心"图标做导航的(图标在 /www/images/backprev.png) -->
<div style="margin-left:5px;">
	<div style="float:left;" class="formfonttitle">DDNS 自愈 - 状态 <span id="ver_tag" style="font-size:12px;color:#8ac;">(版本 ...)</span></div>
	<div style="float:right; width:15px; height:25px; margin-top:10px;">
		<img id="return_btn" alt="" onclick="autoddns_Back();" align="right"
			style="cursor:pointer; position:absolute; margin-left:-30px; margin-top:-25px;"
			title="返回软件中心" src="/images/backprev.png"
			onmouseover="this.src='/images/backprevclick.png'"
			onmouseout="this.src='/images/backprev.png'" />
	</div>
	<div style="clear:both;"></div>
</div>
<div style="margin:10px 0 10px 5px;" class="splitLine"></div>

<table width="98%" border="1" align="center" cellpadding="4" cellspacing="0" class="FormTable">
<tr>
	<th width="30%">当前判定</th>
	<td><strong id="st_ok" style="color:#aaa;font-weight:bold;">读取中...</strong></td>
</tr>
<tr><th>DDNS 开关</th><td id="st_enable">—</td></tr>
<tr><th>DDNS 域名</th><td id="st_host">—</td></tr>
<tr><th>DDNS 服务商</th><td id="st_server">—</td></tr>
<tr><th>当前公网 IP</th><td id="st_ipv4">—</td></tr>
<tr><th>域名解析结果</th><td id="st_dns">—</td></tr>
<tr><th>实际出口公网 IP</th><td id="st_extip">—</td></tr>
<tr><th>能否上网</th><td id="st_net">—</td></tr>
<tr><th>IP 核对结果</th><td id="st_ipok">—</td></tr>
<tr><th>定时检查(cron)</th><td id="st_cron">—</td></tr>
<tr><th>最近一次检查</th><td id="st_lastcheck">—</td></tr>
<tr><th>固件返回码</th><td id="st_rc">—</td></tr>
<tr><th>最近更新状态</th><td id="st_updated">—</td></tr>
<tr><th>系统运行时长</th><td id="st_uptime">—</td></tr>
<tr><th>自愈守护进程</th><td id="st_guard">—</td></tr>
<tr><th>累计自动修复</th><td id="st_fixcount">—</td></tr>
<tr><th>累计 IP 自动修正</th><td id="st_ipfix">—</td></tr>
<tr><th>最近修复时间</th><td id="st_lastrun">—</td></tr>
<tr><th>最近 IP 核对</th><td id="st_iplast">—</td></tr>
<tr><th>日志文件</th><td id="st_log">—</td></tr>
<tr><th>本次采集时间</th><td id="st_age">—</td></tr>
</table>

<div style="margin:15px 0 5px 5px;">
	<input type="button" class="button_gen" value="刷新状态" onclick="autoddns_Refresh();" />
	<input type="button" class="button_gen" value="立即核对 IP" onclick="autoddns_Verify();" />
	<input type="button" class="button_gen" value="重新拨号" onclick="autoddns_Redial();" />
</div>
<div style="margin:5px 0 5px 5px; color:#aaa; font-size:12px;">
	说明: “当前判定”为正常, 表示开关已开启、域名解析结果与实际出口公网 IP 一致、且固件报告更新成功。<br />
	「刷新状态」= 重新采集一次(不是读旧文件)。<br />
	「立即核对 IP」= 比对域名解析与实际公网 IP, 不一致就当场重新注册 —— <b>先试这个</b>。<br />
	「重新拨号」= 断网十几秒重新拨号拿新 IP。只有「当前公网 IP」和「实际出口公网 IP」<b>不一样</b>时才需要它。
</div>

<div class="formfonttitle" style="margin-top:20px;">参数设置</div>
<div style="margin:10px 0 10px 5px;" class="splitLine"></div>

<table width="98%" border="1" align="center" cellpadding="4" cellspacing="0" class="FormTable">
<tr>
	<th width="30%">开机自启动</th>
	<td>
		<select id="autoddns_enable" class="input_option">
			<option value="1">开启 (推荐)</option>
			<option value="0">关闭</option>
		</select>
		<input type="button" id="btn_start" class="button_gen" value="开启自启动" onclick="autoddns_Start();" />
		<input type="button" id="btn_stop" class="button_gen" value="停止自启动" onclick="autoddns_Stop();" />
		<div style="color:#aaa;font-size:12px;margin-top:4px;">
			点「开启自启动」= 保存设置 + 立即注册每分钟定时检查, 以后每次重启都会自动检查并修复 DDNS
		</div>
		<div style="color:#aaa;font-size:12px;">
			点「停止自启动」= 立即注销定时检查, 并且重启后也不会再自动运行(插件保留, 状态照常查看)
		</div>
		<div id="switch_state" style="font-size:13px;font-weight:bold;margin-top:5px;color:#aaa;">当前状态: 读取中...</div>
	</td>
</tr>
<tr>
	<th>DDNS 域名</th>
	<td>
		<input type="text" id="autoddns_hostname" class="input_25_table" maxlength="63" value="" />
		<div style="color:#aaa;font-size:12px;">被固件清空时会恢复成这个域名, 例如 myhome.asuscomm.com</div>
		<div id="cfg_hint" style="color:#8ac;font-size:12px;margin-top:4px;">读取中...</div>
	</td>
</tr>
<tr>
	<th>巡检间隔 (秒)</th>
	<td>
		<input type="text" id="autoddns_poll" class="input_6_table" maxlength="4" value="180" />
		<div style="color:#aaa;font-size:12px;">
			控制「上网检查」的频率(60~3600 秒, 默认 180 秒)。
			DDNS 域名的核对和状态刷新固定每分钟一次, 不受这里影响。
		</div>
	</td>
</tr>
<tr>
	<th>IP 自动核对</th>
	<td>
		<select id="autoddns_ipcheck" class="input_option">
			<option value="1">开启 (推荐)</option>
			<option value="0">关闭</option>
		</select>
		<div style="color:#aaa;font-size:12px;">
			开启后: 每分钟都会比对「域名解析结果」和「实际出口公网 IP」,
			<b>不一致就当场自动重新注册</b>。
		</div>
		<div style="color:#aaa;font-size:12px;">
			正常时只查本地 DNS(不出网), 只有不一致时才访问外部服务确认, 不会频繁打扰 DDNS 服务商。
		</div>
	</td>
</tr>
<tr>
	<th>修不好时自动重拨</th>
	<td>
		<select id="autoddns_redial" class="input_option">
			<option value="1">开启 (推荐)</option>
			<option value="0">关闭</option>
		</select>
		<div style="color:#aaa;font-size:12px;">
			这一项处理「<b>明明显示已联机, 但网页打不开</b>」——PPPoE 假死:
			拨号还挂着、固件仍显示已连接, 但出网其实已经断了(这就是你之前反复遇到的情况)。<br />
			开启后: 每轮检查都实测能不能上网, 连续 3 次不通就自动重新拨号(按默认 180 秒间隔约 9 分钟判定)。<br />
			「路由器 WAN IP 是旧的」那种情况, 连续 2 次核对失败也会自动重拨。<br />
			两次自动重拨至少间隔 10 分钟, 避免把宽带拨号搞出问题。<br />
			<b>重拨时断网十几秒。</b> 关掉就只在页面提示, 需要你手动点「重新拨号」。
		</div>
	</td>
</tr>
</table>

<div style="margin:15px 0 5px 5px;">
	<input type="button" class="button_gen" value="保存设置" onclick="autoddns_Save();" />
	<input type="button" class="button_gen" value="立即修复一次" onclick="autoddns_RunNow();" />
</div>
<div style="margin:5px 0 5px 5px;">
	<div id="cmd_result" style="color:#8ac;font-size:12px;"></div>
</div>

<div style="margin:20px 0 10px 5px; color:#888; font-size:12px; line-height:1.7;">
	<b>本插件解决的两个问题:</b><br />
	<b>1. 重启后 DDNS 被关掉:</b> 该改版固件在开机最早期(约 23 秒内)会把
	<code>ddns_enable_x</code> / <code>ddns_server_x</code> / <code>ddns_hostname_x</code>
	三个值清空, 导致界面上显示 DDNS 被关闭。
	本插件在开机钩子(<code>init-start</code> / <code>services-start</code> / <code>service-event</code> / <code>wan-start</code>)
	中检测到异常后自动恢复配置并重新注册, 通常 10 秒内恢复。<br />
	<b>2. IP 变了但域名没跟着变:</b> 分两种情况 ——<br />
	&nbsp;&nbsp;(a) 固件没及时上报: 核对发现不一致就强制重新注册即可解决;<br />
	&nbsp;&nbsp;(b) <b>路由器自己拿到的 WAN IP 就是旧的</b>(实际出口已经变了): 这种情况重新注册永远修不好, 必须重新拨号换 IP。
	插件默认会自动处理 (a), (b) 需要你点「重新拨号」, 或者打开「修不好时自动重拨」让它全自动。<br />
	脚本位置: <code>/jffs/scripts/ddns-check.sh</code> (并同步到 <code>/cifs2/scripts/</code> 以兼容 USB2JFFS)，由 crond 每分钟执行
</div>

</td></tr>
</table>
</div>
</body>
</html>
