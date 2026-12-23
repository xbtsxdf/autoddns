/*==========================================================================
 * autoddns.js -- DDNS 自愈 插件前端逻辑
 *
 * 两个必须遵守的约束(都是在这台改版固件上踩出来的):
 *   1. 本固件 httpd 会在 .asp 响应里插入 NUL 字节(0x00), 页面内嵌 <script> 会整块失效,
 *      所以全部逻辑必须放在这个外部 js 文件里。
 *   2. 本固件用新接口 /_api/, 不是老的 applydb.cgi(那个只会重定向到云同步页):
 *        读取:  GET  /_api/autoddns          -> {"result":[{...dbus键值...}]}
 *        写入:  POST /_api/                  -> {"id":随机,"method":"脚本.sh","params":[1],"fields":{...}}
 *==========================================================================*/

var autoddns_cfg = { auto: "1", host: "", poll: "180" };
var autoddns_status = null;

/* ---------- 读取配置: GET /_api/autoddns ---------- */
function autoddns_LoadCfg() {
	var xhr = new XMLHttpRequest();
	xhr.open("GET", "/_api/autoddns?t=" + new Date().getTime(), true);
	xhr.onreadystatechange = function() {
		if (xhr.readyState != 4) return;
		try {
			var data = JSON.parse(xhr.responseText);
			if (data && data.result && data.result[0]) {
				autoddns_cfg = data.result[0];
			}
		} catch (e) {
			/* 读不到就用默认值, 不阻塞页面 */
		}
		autoddns_ApplyCfg();
	};
	xhr.send(null);
}

function autoddns_ApplyCfg() {
	var c = autoddns_cfg || {};
	var en = c.autoddns_enable || "1";
	var e;
	e = document.getElementById("autoddns_enable");
	if (e) e.value = en;
	e = document.getElementById("autoddns_hostname");
	if (e && !e.value) e.value = c.autoddns_hostname || "";
	e = document.getElementById("autoddns_poll");
	if (e) e.value = c.autoddns_poll || "180";
	e = document.getElementById("autoddns_ipcheck");
	if (e) e.value = (c.autoddns_ipcheck === undefined ? "1" : c.autoddns_ipcheck);
	e = document.getElementById("autoddns_redial");
	if (e) e.value = (c.autoddns_redial === undefined ? "0" : c.autoddns_redial);
	autoddns_SetSwitch(en == "1");
}

function autoddns_SetSwitch(on) {
	var sel = document.getElementById("autoddns_enable");
	if (sel) sel.value = on ? "1" : "0";
	var st = document.getElementById("switch_state");
	if (st) {
		st.textContent = on ? "当前状态: 已开启 (重启后自动运行)" : "当前状态: 已停止 (重启后不会运行)";
		st.style.color = on ? "#5ddc7a" : "#ffb020";
	}
}

/* ---------- 保存: POST /_api/ ---------- */
function autoddns_Post(method, fields, onDone) {
	var payload = {
		id: parseInt(Math.random() * 100000000, 10),
		method: method,
		params: [1],
		fields: fields
	};
	var xhr = new XMLHttpRequest();
	xhr.open("POST", "/_api/", true);
	xhr.setRequestHeader("Content-Type", "application/json");
	xhr.timeout = 9000;
	var finished = false;
	function done(ok, detail) {
		if (finished) return;
		finished = true;
		if (onDone) onDone(ok, detail);
	}
	xhr.onreadystatechange = function() {
		if (xhr.readyState == 4) {
			var ok = (xhr.status == 200);
			done(ok, xhr.responseText);
		}
	};
	xhr.ontimeout = function() {
		/* 固件脚本执行较慢时客户端可能先超时, 但服务端通常已经执行完了 */
		done(true, "timeout");
	};
	xhr.onerror = function() { done(false, "network"); };
	xhr.send(JSON.stringify(payload));
}

/* ---------- 采集表单值 ---------- */
function autoddns_FormFields() {
	var f = {
		autoddns_enable: document.getElementById("autoddns_enable").value,
		autoddns_hostname: document.getElementById("autoddns_hostname").value,
		autoddns_poll: document.getElementById("autoddns_poll").value
	};
	var ipc = document.getElementById("autoddns_ipcheck");
	if (ipc) f.autoddns_ipcheck = ipc.value;
	var rdl = document.getElementById("autoddns_redial");
	if (rdl) f.autoddns_redial = rdl.value;
	return f;
}

function autoddns_CheckForm() {
	var f = autoddns_FormFields();
	if (f.autoddns_poll == "" || isNaN(f.autoddns_poll)) { alert("巡检间隔必须是数字"); return false; }
	if (parseInt(f.autoddns_poll, 10) < 60) { alert("巡检间隔不能小于 60 秒"); return false; }
	if (f.autoddns_hostname == "") { alert("DDNS 域名不能为空"); return false; }
	return true;
}

function autoddns_Msg(t, color) {
	var r = document.getElementById("cmd_result");
	if (r) { r.textContent = t; r.style.color = color || "#8ac"; }
}

function autoddns_AfterSave(ok) {
	if (ok) {
		autoddns_Msg("设置已保存并生效", "#5ddc7a");
		if (typeof showLoadingBar == "function") showLoadingBar('', 1);
	} else {
		autoddns_Msg("保存失败, 请重试", "#ff6b6b");
	}
	setTimeout(autoddns_LoadStatus, 2500);
	setTimeout(autoddns_LoadCfg, 2500);
}

function autoddns_Start() {
	if (!autoddns_CheckForm()) return false;
	autoddns_SetSwitch(true);
	autoddns_Msg("正在开启自启动...", "#8ac");
	var f = autoddns_FormFields();
	f.autoddns_enable = "1";
	autoddns_Post("autoddns_config.sh", f, function(ok, detail) {
		if (detail === "timeout") autoddns_Msg("已提交(脚本执行较慢, 稍后会生效)", "#8ac");
		else autoddns_AfterSave(ok);
	});
	return false;
}

function autoddns_Stop() {
	if (!autoddns_CheckForm()) return false;
	autoddns_SetSwitch(false);
	autoddns_Msg("正在停止自启动...", "#ffb020");
	var f = autoddns_FormFields();
	f.autoddns_enable = "0";
	autoddns_Post("autoddns_config.sh", f, function(ok, detail) {
		if (detail === "timeout") autoddns_Msg("已提交(脚本执行较慢, 稍后会生效)", "#8ac");
		else autoddns_AfterSave(ok);
	});
	return false;
}

function autoddns_Save() {
	if (!autoddns_CheckForm()) return false;
	autoddns_Msg("正在保存设置...", "#8ac");
	autoddns_Post("autoddns_config.sh", autoddns_FormFields(), function(ok, detail) {
		if (detail === "timeout") autoddns_Msg("已提交(脚本执行较慢, 稍后会生效)", "#8ac");
		else autoddns_AfterSave(ok);
	});
	return false;
}

/* ---------- 刷新状态 ----------
   重要: 不能只重新读取状态文件! 状态文件是脚本生成的, 守护进程没在跑时
   (比如关了自启动) 它会一直停留在旧内容, IP 和时间都是旧的。
   所以刷新 = 先用 /_api/ 重新生成文件, 再读取。 */
var _lastRefresh = 0;

function autoddns_Refresh() {
	var now = new Date().getTime();
	if (now - _lastRefresh < 2000) return;   /* 防连点 */
	_lastRefresh = now;
	autoddns_Msg("正在刷新状态...", "#8ac");
	autoddns_Post("autoddns_refresh.sh", {}, function(ok, detail) {
		if (detail === "timeout") {
			autoddns_Msg("状态刷新中(脚本较慢), 稍后自动读取", "#8ac");
			setTimeout(autoddns_LoadStatus, 3000);
		} else {
			autoddns_Msg(ok ? "状态已刷新" : "刷新失败", ok ? "#5ddc7a" : "#ff6b6b");
			setTimeout(autoddns_LoadStatus, 400);
		}
	});
}

/* ---------- 立即修复一次 ---------- */
function autoddns_RunNow() {
	autoddns_Msg("正在执行修复...", "#8ac");
	autoddns_Post("autoddns_repair.sh", {}, function(ok, detail) {
		if (detail === "timeout") {
			autoddns_Msg("修复脚本执行中(约 15 秒后自动刷新)", "#8ac");
		} else {
			var t = "";
			try {
				var d = JSON.parse(detail);
				t = (d && d.result) ? String(d.result).replace(/\r?\n/g, " ｜ ").substring(0, 300) : "";
			} catch (e) {}
			autoddns_Msg("修复已执行 " + t, ok ? "#5ddc7a" : "#ff6b6b");
		}
		setTimeout(autoddns_LoadStatus, 16000);
		setTimeout(autoddns_LoadCfg, 16000);
	});
	return false;
}

/* ---------- 重新拨号(解决"路由器WAN IP是旧的"这种病) ---------- */
function autoddns_Redial() {
	if (!confirm("重新拨号会断网约 15 秒, 然后拿到新的公网 IP 并重新注册 DDNS。\n\n只有在「当前公网 IP」和「实际出口公网 IP」不一样时才需要。\n\n确定继续?")) return false;
	autoddns_Msg("正在重新拨号, 请稍候(约 1 分钟)...", "#ffb020");
	autoddns_Post("autoddns_redial.sh", {}, function(ok, detail) {
		if (detail === "timeout") {
			autoddns_Msg("重新拨号中(约 1 分钟), 完成后会自动刷新", "#ffb020");
		} else {
			var t = "";
			try {
				var d = JSON.parse(detail);
				t = (d && d.result) ? String(d.result).replace(/\r?\n/g, " ｜ ").replace(/\s+/g, " ").substring(0, 260) : "";
			} catch (e) {}
			autoddns_Msg(ok ? ("重拨完成 " + t) : ("重拨未成功 " + t), ok ? "#5ddc7a" : "#ff6b6b");
		}
		setTimeout(autoddns_LoadStatus, 45000);
		setTimeout(autoddns_LoadCfg, 45000);
	});
	return false;
}

/* ---------- 立即核对 IP(不用重启路由器/重新拨号) ---------- */
function autoddns_Verify() {
	autoddns_Msg("正在核对域名解析与实际公网 IP...", "#8ac");
	autoddns_Post("autoddns_verify.sh", {}, function(ok, detail) {
		if (detail === "timeout") {
			autoddns_Msg("正在重新注册, 可能已修正(约 20 秒后自动刷新)", "#8ac");
		} else {
			var t = "";
			try {
				var d = JSON.parse(detail);
				t = (d && d.result) ? String(d.result).replace(/\r?\n/g, " ｜ ").replace(/\s+/g, " ").substring(0, 260) : "";
			} catch (e) {}
			autoddns_Msg(ok ? ("核对完成 " + t) : ("核对未通过 " + t), ok ? "#5ddc7a" : "#ffb020");
		}
		setTimeout(autoddns_LoadStatus, 20000);
		setTimeout(autoddns_LoadCfg, 20000);
	});
	return false;
}

/* ---------- 读取状态 ---------- */
function autoddns_LoadStatus() {
	autoddns_status = null;
	var s = document.createElement("script");
	s.src = "/res/autoddns_status.htm?t=" + new Date().getTime();
	s.onerror = function() {
		var b = document.getElementById("st_ok");
		if (b) { b.textContent = "状态读取失败"; b.style.color = "#ff6b6b"; }
	};
	document.head.appendChild(s);
	setTimeout(autoddns_RenderStatus, 350);
}

function autoddns_set(id, v) {
	var e = document.getElementById(id);
	if (!e) return;
	e.textContent = (v === undefined || v === null || v === "") ? "—" : String(v);
}

function autoddns_RenderStatus() {
	var st = autoddns_status;
	if (!st) return;
	/* 注意: 不能用固件的 notificationon/off 类名, 那是给图标用的
	   (.notificationoff 是 display:none, 会把文字整格藏起来) */
	var box = document.getElementById("st_ok");
	if (box) {
		var ok = (st.ok == "1");
		box.textContent = st.ok_txt || (ok ? "正常" : "注意");
		box.style.color = ok ? "#5ddc7a" : "#ffb020";
		box.style.fontWeight = "bold";
	}
	autoddns_set("st_enable", st.enable_txt);
	autoddns_set("st_host", st.host);
	autoddns_set("st_server", st.server || "WWW.ASUS.COM");
	autoddns_set("st_ipv4", st.ipv4);
	autoddns_set("st_dns", st.dns);
	autoddns_set("st_extip", st.ext_ip);
	/* 能否上网(判断 PPPoE 是否假死) */
	var nt = document.getElementById("st_net");
	if (nt) {
		nt.textContent = st.net_txt || "—";
		nt.style.fontWeight = "bold";
		if (st.net_ok == "ok") nt.style.color = "#5ddc7a";
		else if (st.net_ok == "bad") nt.style.color = "#ff6b6b";
		else nt.style.color = "#ffb020";
	}
	/* IP 核对结果按状态上色 */
	var ip = document.getElementById("st_ipok");
	if (ip) {
		ip.textContent = st.ip_txt || "—";
		ip.style.fontWeight = "bold";
		if (st.ip_ok == "ok") ip.style.color = "#5ddc7a";
		else if (st.ip_ok == "bad") ip.style.color = "#ff6b6b";
		else if (st.ip_ok == "off") ip.style.color = "#aaa";
		else ip.style.color = "#ffb020";
	}
	/* 定时检查(cron)状态 —— 这是判断"检测有没有在跑"的关键 */
	var cr = document.getElementById("st_cron");
	if (cr) {
		cr.textContent = st.cron_txt || "—";
		cr.style.fontWeight = "bold";
		cr.style.color = (st.cron_ok == "on") ? "#5ddc7a" : "#ff6b6b";
	}
	autoddns_set("st_lastcheck", st.last_check);
	autoddns_set("st_ipfix", (st.ip_fix === undefined ? "0" : st.ip_fix) + " 次");
	autoddns_set("st_iplast", st.ip_last);
	autoddns_set("st_rc", st.rc);
	autoddns_set("st_updated", st.updated == "1" ? "成功 (1)" : st.updated);
	autoddns_set("st_uptime", (st.uptime_txt || "") + " (" + (st.uptime || "?") + " 秒)");
	autoddns_set("st_guard", st.guard_txt || ((st.running > 0) ? ("运行中 (进程数 " + st.running + ")") : "未运行"));
	autoddns_set("st_fixcount", st.fix_count + " 次");
	autoddns_set("st_lastrun", st.last_run);
	autoddns_set("st_age", st.age_txt);
	var l = document.getElementById("st_log");
	if (l) l.textContent = st.log || "/jffs/ddns-bootrepair.log";
}

/* 返回软件中心: 优先用框架的 reload_Soft_Center, 没有就直接跳转 */
function autoddns_Back() {
	try {
		if (typeof reload_Soft_Center == "function") { reload_Soft_Center(); return; }
	} catch (e) {}
	location.href = "/Module_Softcenter.asp";
}

/* ---------- 入口 ---------- */
function autoddns_init() {
	/* 标准软件中心插件开头三件事: 渲染外框菜单 / 设置皮肤 / 读数据
	   (set_skin 把 nvram 里的 sc_skin 写到 #app 的 skin 属性上,
	    框架的样式靠 skin 生效; 缺了它页面就成了"光秃秃"的独立页) */
	try { if (typeof show_menu == "function") show_menu(menu_hook); } catch (e) {}
	autoddns_set_skin();
	var v = document.getElementById("ver_tag");
	if (v) v.textContent = "(版本 " + (typeof autoddns_ver != "undefined" ? autoddns_ver : "?") + ")";
	autoddns_LoadCfg();
	autoddns_LoadStatus();
}

function autoddns_set_skin() {
	try {
		var a = document.getElementById("app");
		if (a && typeof sc_skin != "undefined" && sc_skin) a.setAttribute("skin", sc_skin);
	} catch (e) {}
}

function menu_hook(title, tab) {
	try {
		tabtitle[tabtitle.length - 1] = new Array("", "DDNS 自愈");
		tablink[tablink.length - 1] = new Array("", "Module_autoddns.asp");
	} catch (e) {}
}
