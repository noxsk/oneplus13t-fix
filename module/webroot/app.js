(function () {
  "use strict";

  const MODDIR = "/data/adb/modules/oneplus13t-fix";
  const STATUS_CMD = `MODDIR="${MODDIR}" sh "${MODDIR}/status.sh"`;
  const PATCH_5GA_CMD = `MODDIR="${MODDIR}" sh "${MODDIR}/patch_5ga.sh" webui`;
  const CONFIG_SCRIPT = `${MODDIR}/config.sh`;

  const GROUPS = ["signal", "battery", "camera", "system"];
  const STATUS_TEXT = {
    ok: "已生效",
    warn: "需注意",
    fail: "未生效",
    info: "提示",
    off: "未开启"
  };

  let latestData = null;
  let previewConfig = {
    ESIM_MODE: "2",
    ENABLE_THERMAL: "1",
    ENABLE_UFCS: "0",
    ENABLE_WIFI: "0"
  };
  let toastTimer = null;
  let isLoading = false;
  let isSavingConfig = false;

  const $ = (id) => document.getElementById(id);

  function hasKsuBridge() {
    return typeof window.ksu === "object" && window.ksu !== null && typeof window.ksu.exec === "function";
  }

  function ksuExec(command, options) {
    return new Promise((resolve) => {
      if (!hasKsuBridge()) {
        resolve({ errno: -1, stdout: "", stderr: "window.ksu bridge unavailable" });
        return;
      }

      const cbName = `op13t_cb_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
      let settled = false;

      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        try {
          delete window[cbName];
        } catch (_) {}
        resolve({ errno: 124, stdout: "", stderr: "Command timed out (15s)" });
      }, 15000);

      window[cbName] = function (errno, stdout, stderr) {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        try {
          delete window[cbName];
        } catch (_) {}
        resolve({
          errno: Number(errno),
          stdout: typeof stdout === "string" ? stdout : "",
          stderr: typeof stderr === "string" ? stderr : ""
        });
      };

      try {
        window.ksu.exec(command, JSON.stringify(options || {}), cbName);
      } catch (err) {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          try {
            delete window[cbName];
          } catch (_) {}
          resolve({ errno: -2, stdout: "", stderr: String(err) });
        }
      }
    });
  }

  function showToast(msg) {
    if (hasKsuBridge() && typeof window.ksu.toast === "function") {
      try {
        window.ksu.toast(msg);
      } catch (_) {}
    }
    const el = $("toast");
    if (!el) return;
    el.textContent = msg;
    el.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      el.classList.remove("show");
    }, 2200);
  }

  async function copyText(text) {
    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
        await navigator.clipboard.writeText(text);
        return true;
      }
    } catch (_) {}

    try {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      ta.style.pointerEvents = "none";
      document.body.appendChild(ta);
      ta.select();
      const ok = document.execCommand("copy");
      document.body.removeChild(ta);
      return ok;
    } catch (_) {
      return false;
    }
  }

  function parseStatusOutput(raw) {
    const data = {
      meta: {},
      config: {
        ESIM_MODE: "2",
        ENABLE_THERMAL: "1",
        ENABLE_UFCS: "0",
        ENABLE_WIFI: "0"
      },
      items: [],
      cameraMounts: [],
      logLines: []
    };

    let section = "";
    const lines = String(raw || "").split(/\r?\n/);

    for (const line of lines) {
      if (line === "@META" || line === "@CONFIG" || line === "@CHECKS" || line === "@CAMERA_MOUNTS" || line === "@LOG" || line === "@END") {
        section = line;
        continue;
      }

      if (section === "@META") {
        const eq = line.indexOf("=");
        if (eq > 0) {
          data.meta[line.slice(0, eq)] = line.slice(eq + 1);
        }
      } else if (section === "@CONFIG") {
        const eq = line.indexOf("=");
        if (eq > 0) {
          data.config[line.slice(0, eq)] = line.slice(eq + 1);
        }
      } else if (section === "@CHECKS") {
        if (!line.startsWith("ITEM\t")) continue;
        const parts = line.split("\t");
        data.items.push({
          id: parts[1] || "",
          group: parts[2] || "system",
          status: parts[3] || "info",
          title: parts[4] || "",
          summary: parts[5] || "",
          detail: parts[6] || "",
          tip: parts[7] || ""
        });
      } else if (section === "@CAMERA_MOUNTS") {
        if (!line.startsWith("MOUNT\t")) continue;
        const parts = line.split("\t");
        data.cameraMounts.push({
          path: parts[1] || "",
          state: parts[2] || "0"
        });
      } else if (section === "@LOG") {
        data.logLines.push(line);
      }
    }

    while (data.logLines.length > 0 && data.logLines[data.logLines.length - 1] === "") {
      data.logLines.pop();
    }

    return data;
  }

  function buildPreviewSample() {
    const cfg = previewConfig;
    const esimLine = cfg.ESIM_MODE === "0"
      ? "ITEM\tesim\tsignal\toff\teSIM 原生管理入口 & HAL\t已关闭（可在上方功能开关开启，推荐模式 2）\t配置模式: 0 (关闭);;原厂 eSIM HAL: running\t"
      : `ITEM\tesim\tsignal\tok\teSIM 原生管理入口 & HAL\t已生效 · 模式 ${cfg.ESIM_MODE} (${cfg.ESIM_MODE === "1" ? "SIM2 GPIO 切换模式" : "独立 LPA 模式，支持 eSTK/5ber/9eSIM"})\tro.vendor.oplus.esim.support: ${cfg.ESIM_MODE};;原厂 eSIM HAL (oplus.esim-1-0): running;;Google LPA (EuiccGoogle): 已就绪\t`;
    const ufcsLine = cfg.ENABLE_UFCS === "1"
      ? "ITEM\tufcs\tbattery\tok\tUFCS 融合快充 (可选)\t已启用 ufcs_support=true\t配置开关: 开启 (ENABLE_UFCS=1);;ufcs_support: true\t"
      : "ITEM\tufcs\tbattery\toff\tUFCS 融合快充 (可选·默认关闭)\t未开启（保持原厂 OxygenOS 策略）\t配置开关: 关闭 (ENABLE_UFCS=0);;devices_config.json: ufcs_support=false\t";
    const thermLine = cfg.ENABLE_THERMAL === "1"
      ? "ITEM\tthermal\tsystem\tinfo\t24821 温控与高温保护\t已启用 · 待通过 Update Module 同步 ColorOS 24821 温控文件\t配置开关: 开启 (ENABLE_THERMAL=1);;已打包 ColorOS 温控数: 0/3\t"
      : "ITEM\tthermal\tsystem\toff\t24821 温控与高温保护\t已关闭（使用 OxygenOS 13s 原厂温控）\t配置开关: 关闭 (ENABLE_THERMAL=0)\t";
    const wifiLine = cfg.ENABLE_WIFI === "1"
      ? "ITEM\twifi_sar\tsystem\tok\tWi-Fi 区域 SAR 解除 / 射频 (可选)\t已生效 · 动态解除印度 SAR 降功率 ([0,0])\t配置开关: 开启 (ENABLE_WIFI=1);;regdb.bin: 保留原厂 (保护 6GHz)\t"
      : "ITEM\twifi_sar\tsystem\toff\tWi-Fi 区域 SAR 解除 / 射频 (可选·默认关闭)\t未开启（保持原厂 Wi-Fi 与 6GHz 法规配置）\t配置开关: 关闭 (ENABLE_WIFI=0);;regdb.bin: 始终保留原厂不改动\t";

    const sample = [
      "@META",
      "mod_id=oneplus13t-fix",
      "mod_name=OnePlus 13T Fix for OxygenOS",
      "mod_version=CPH2723_17.0.1.201",
      "mod_version_code=18",
      "mod_author=noxsk",
      "model=CPH2723",
      "market_name=OnePlus 13s",
      "prjname=24821",
      "display_id=CPH2723_17.0.1.201(EX01)",
      "oplus_version=V17.0.0",
      "android_version=17",
      "slot=_b",
      "kernel_full=6.6.118-android15-8-gc4127a25dcf3",
      "kernel_version=6.6.118",
      "check_time=预览模式",
      "@CONFIG",
      `ESIM_MODE=${cfg.ESIM_MODE}`,
      `ENABLE_THERMAL=${cfg.ENABLE_THERMAL}`,
      `ENABLE_UFCS=${cfg.ENABLE_UFCS}`,
      `ENABLE_WIFI=${cfg.ENABLE_WIFI}`,
      "@CHECKS",
      "ITEM\tnvbk\tsignal\tok\t基带 NVBK 替换 (oplusstanvbk)\t已挂载 ColorOS 基带 (sdf8_mod)\t目标分区: /dev/block/bootdevice/by-name/oplusstanvbk_b;;指向设备: /dev/block/sdf8_mod;;镜像绑定: /data/adb/modules/oneplus13t-fix/nvbk/mounted;;源镜像大小: 964K;;源镜像 MD5: 1faf02944a52e2e72aeb7e0d1298453e\t",
      "ITEM\tsar\tsignal\tok\tSAR 区域属性重置\t已置空，解除海外频段/功率限制\t属性名: ro.vendor.oplus.radio.sar_regionmark;;当前值: (空)\t",
      "ITEM\ticon_5ga\tsignal\tok\t5G-A 状态栏图标特性\t已注入 icon_nrad_5ga 特性开关\t配置文件: /my_product/etc/extension/com.oplus.oplus-feature.xml;;icon_nrad_5ga: 已存在;;挂载状态: 已位于父目录 Overlay 之上 (#408 > #404)\t",
      "ITEM\tnrca\tsignal\tok\tNR-CA 多载波聚合 & 运营商\tNR-CA 开关已启用 · 当前网络 NR_SA,LTE\tnr_nrca_rus_control: 已存在;;在网运营商: 中国联通,CHINA MOBILE;;网络制式: NR_SA,LTE;;卡槽1配置: 1002_CU;;卡槽2配置: 1006_CMHK\t",
      esimLine,
      "ITEM\tconflict_mod\tsignal\tok\t旧版独立模块冲突检测\t无冲突模块\t扫描目录: /data/adb/modules;;结果: 未发现冲突\t",
      "ITEM\tpower_profile\tbattery\tok\t电池容量配置 (power_profile)\t已生效 (6260 mAh · 设置应用可见)\t目录挂载: 已挂载 /odm/etc/power_profile;;power_profile 容量: 6260 mAh;;内核设计容量: 6260 mAh;;设置应用可见性: 可见\t",
      "ITEM\tfastchg\tbattery\tok\t硅碳电池与快充固件 (fastchg)\t已挂载 24821 快充配置与 3/3 硅碳电池表\t目录挂载: 已挂载 /odm/firmware/fastchg;;机型目录 24821: 存在;;硅碳电池配置表: 3/3 (si_loss / dchg_ctrl / eis)\t",
      ufcsLine,
      "ITEM\tcam_libs\tcamera\tok\t相机核心库 (lib64)\t2/2 挂载正常\t/odm/lib64/camera: 已挂载;;/odm/lib64/hw/camera.oemlayer.so: 已挂载\t",
      "ITEM\tcam_configs\tcamera\tok\t相机配置与算法模型 (etc/camera)\t13/13 项挂载正常\t已挂载项: 13/13;;包含目录: config / dng / omoji / Owl_Algo_model 及 9 项配置文件\t",
      "ITEM\tcam_mask\tcamera\tok\t冲突相机配置屏蔽\t原厂系统不含该冲突文件（无需屏蔽）\t目标文件: /odm/etc/camera/oplus_camera_algo_traversal_config.json;;状态: 当前 OxygenOS 版本不存在该冲突文件\t",
      thermLine,
      wifiLine,
      "ITEM\tdtbo\tsystem\tok\t机型校验 & OOS 15 dtbo 引导\t24821 匹配 · 内核 6.6.118 无需修补 dtbo\t设备项目号: 24821 (OnePlus 13T CN);;内核版本: 6.6.118-android15;;dtbo 引导补丁: 无需（OOS 16/17 内核 >= 6.6.89）\t",
      "@CAMERA_MOUNTS",
      "MOUNT\t/odm/etc/camera/config\t1",
      "MOUNT\t/odm/etc/camera/dng\t1",
      "MOUNT\t/odm/etc/camera/omoji\t1",
      "MOUNT\t/odm/etc/camera/Owl_Algo_model\t1",
      "MOUNT\t/odm/etc/camera/CameraHWConfiguration.config\t1",
      "MOUNT\t/odm/etc/camera/camera_engmode.xml\t1",
      "MOUNT\t/odm/etc/camera/eis_camera.vcfg\t1",
      "MOUNT\t/odm/etc/camera/fwk_config.json\t1",
      "MOUNT\t/odm/etc/camera/mvg_sat_config.json\t1",
      "MOUNT\t/odm/etc/camera/oplus_eis_camera.vcfg\t1",
      "MOUNT\t/odm/etc/camera/settings_fdc_lite.txt\t1",
      "MOUNT\t/odm/etc/camera/settings_fdc.txt\t1",
      "MOUNT\t/odm/etc/camera/vainr_cfg.json\t1",
      "MOUNT\t/odm/lib64/camera\t1",
      "MOUNT\t/odm/lib64/hw/camera.oemlayer.so\t1",
      "MOUNT\t/odm/etc/camera/oplus_camera_algo_traversal_config.json\t2",
      "@LOG",
      "[08:00:01] Slot: _b, target: /dev/block/bootdevice/by-name/oplusstanvbk_b",
      "[08:00:01] OK oplusstanvbk: /dev/block/bootdevice/by-name/oplusstanvbk_b -> /dev/block/sdf8_mod",
      "[08:00:02] [post-fs-data] OK 5G-A/NR-CA: bound patched /my_product/etc/extension/com.oplus.oplus-feature.xml (5ga=1, nrca=0)",
      "[08:00:02] [post-fs-data] OK eSIM: set ro.vendor.oplus.esim.support=2",
      "[08:00:02] [post-fs-data] SKIP UFCS: disabled by config (default off)",
      "[08:00:02] [post-fs-data] SKIP Wi-Fi: disabled by config (default off)",
      "[08:00:03] [post-mount] OK 5G-A/NR-CA: bound patched /my_product/etc/extension/com.oplus.oplus-feature.xml (5ga=1, nrca=0)",
      "@END"
    ].join("\n");
    return parseStatusOutput(sample);
  }

  function createChevronSvg() {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("width", "18");
    svg.setAttribute("height", "18");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "2");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.classList.add("check-chevron");

    const poly = document.createElementNS(ns, "polyline");
    poly.setAttribute("points", "6 9 12 15 18 9");
    svg.appendChild(poly);
    return svg;
  }

  function renderCheckCard(item) {
    const card = document.createElement("article");
    const shouldAutoOpen = item.status === "fail" || item.status === "warn";
    card.className = `check-card status-${item.status}${shouldAutoOpen ? " open" : ""}`;

    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "check-summary";
    btn.setAttribute("aria-expanded", String(shouldAutoOpen));

    const dot = document.createElement("span");
    dot.className = `check-indicator ${item.status}`;
    dot.setAttribute("aria-hidden", "true");

    const main = document.createElement("div");
    main.className = "check-main";

    const topRow = document.createElement("div");
    topRow.className = "check-row-top";

    const title = document.createElement("span");
    title.className = "check-title";
    title.textContent = item.title;

    const badge = document.createElement("span");
    badge.className = `badge ${item.status}`;
    badge.textContent = STATUS_TEXT[item.status] || item.status;

    topRow.appendChild(title);
    topRow.appendChild(badge);

    const desc = document.createElement("div");
    desc.className = "check-desc";
    desc.textContent = item.summary;

    main.appendChild(topRow);
    main.appendChild(desc);

    btn.appendChild(dot);
    btn.appendChild(main);
    btn.appendChild(createChevronSvg());

    const details = document.createElement("div");
    details.className = "check-details";

    if (item.detail) {
      const rows = document.createElement("div");
      rows.className = "detail-rows";
      const entries = item.detail.split(";;").filter(Boolean);
      for (const entry of entries) {
        const row = document.createElement("div");
        row.className = "detail-row";
        const colon = entry.indexOf(":");
        if (colon > 0) {
          const k = document.createElement("span");
          k.className = "detail-key";
          k.textContent = entry.slice(0, colon + 1);
          const v = document.createElement("span");
          v.className = "detail-val";
          v.textContent = entry.slice(colon + 1).trim();
          row.appendChild(k);
          row.appendChild(v);
        } else {
          const v = document.createElement("span");
          v.className = "detail-val";
          v.textContent = entry;
          row.appendChild(v);
        }
        rows.appendChild(row);
      }
      details.appendChild(rows);
    }

    if (item.tip) {
      const tip = document.createElement("div");
      tip.className = `tip-box ${item.status === "ok" ? "info" : item.status}`;
      tip.textContent = item.tip;
      details.appendChild(tip);
    }

    btn.addEventListener("click", () => {
      const open = card.classList.toggle("open");
      btn.setAttribute("aria-expanded", String(open));
    });

    card.appendChild(btn);
    card.appendChild(details);
    return card;
  }

  function renderConfigControls(config) {
    const esimVal = String(config.ESIM_MODE ?? "2");
    document.querySelectorAll("#segEsim .seg-btn").forEach((btn) => {
      const active = btn.getAttribute("data-val") === esimVal;
      btn.classList.toggle("active", active);
      btn.setAttribute("aria-checked", String(active));
    });
    const tThermal = $("toggleThermal");
    const tUfcs = $("toggleUfcs");
    const tWifi = $("toggleWifi");
    if (tThermal) tThermal.checked = String(config.ENABLE_THERMAL ?? "1") === "1";
    if (tUfcs) tUfcs.checked = String(config.ENABLE_UFCS ?? "0") === "1";
    if (tWifi) tWifi.checked = String(config.ENABLE_WIFI ?? "0") === "1";
  }

  function renderData(data) {
    latestData = data;
    const { meta, config, items, cameraMounts, logLines } = data;

    renderConfigControls(config || {});

    // Header & Device metadata
    $("modVersionBadge").textContent = meta.mod_version || "未知版本";
    const modelText = [meta.model, meta.prjname ? `(${meta.prjname})` : ""].filter(Boolean).join(" ");
    $("metaModel").textContent = modelText || "--";
    $("metaOs").textContent = meta.display_id || meta.oplus_version || "--";
    $("metaSlot").textContent = meta.slot || "--";
    $("metaKernel").textContent = meta.kernel_version || meta.kernel_full || "--";
    $("metaTime").textContent = `上次检测：${meta.check_time || "--"}`;
    $("metaCode").textContent = `versionCode ${meta.mod_version_code || "--"}`;

    // Overall summary calculation (exclude disabled-by-config "off" items from denominator)
    const activeItems = items.filter((x) => x.status !== "off");
    const total = activeItems.length;
    const failCount = activeItems.filter((x) => x.status === "fail").length;
    const warnCount = activeItems.filter((x) => x.status === "warn").length;
    const okCount = activeItems.filter((x) => x.status === "ok" || x.status === "info").length;
    const offCount = items.length - total;
    const ratioPct = total > 0 ? Math.round((okCount / total) * 100) : 0;

    const ring = $("overallRing");
    const fill = $("progressFill");
    ring.className = "status-ring";
    fill.className = "progress-fill";

    $("overallRatio").textContent = `${okCount}/${total}`;
    fill.style.width = `${ratioPct}%`;

    if (total === 0) {
      $("overallTitle").textContent = "未获取到检查项";
      $("overallSub").textContent = "请点击右上角刷新重试";
    } else if (failCount > 0) {
      ring.classList.add("fail");
      fill.classList.add("fail");
      $("overallTitle").textContent = `发现 ${failCount} 项未生效`;
      $("overallSub").textContent = warnCount > 0
        ? `另有 ${warnCount} 项需注意，已自动展开异常项供排查`
        : "已自动展开未生效项，可查看原因与处理建议";
    } else if (warnCount > 0) {
      ring.classList.add("warn");
      fill.classList.add("warn");
      $("overallTitle").textContent = `核心已生效 · ${warnCount} 项需注意`;
      $("overallSub").textContent = "请查看自动展开的提示项（例如重启生效或设置 Umount）";
    } else {
      ring.classList.add("ok");
      $("overallTitle").textContent = "全部已启用修补正常";
      $("overallSub").textContent = offCount > 0
        ? `${total} 项启用检测全部通过 · 另有 ${offCount} 项可选增强未开启`
        : `信号、5G-A、eSIM、电池与相机共 ${total} 项检测全部通过`;
    }

    // Highlight 5G-A repair action card if icon_5ga failed
    const item5ga = items.find((x) => x.id === "icon_5ga");
    const repairCard = $("repairCard");
    if (item5ga && item5ga.status === "fail") {
      repairCard.classList.remove("hidden");
    } else {
      repairCard.classList.add("hidden");
    }

    // Render grouped sections
    for (const grp of GROUPS) {
      const grpItems = items.filter((x) => x.group === grp);
      const grpActive = grpItems.filter((x) => x.status !== "off");
      const listEl = $(`list-${grp}`);
      const badgeEl = $(`badge-${grp}`);
      const cntEl = $(`cnt-${grp}`);
      const dotEl = $(`dot-${grp}`);

      listEl.innerHTML = "";
      for (const item of grpItems) {
        listEl.appendChild(renderCheckCard(item));
      }

      const grpPass = grpActive.filter((x) => x.status === "ok" || x.status === "info").length;
      const grpFail = grpActive.some((x) => x.status === "fail");
      const grpWarn = grpActive.some((x) => x.status === "warn");

      const ratioStr = `${grpPass}/${grpActive.length}`;
      badgeEl.textContent = `${ratioStr} 通过`;
      cntEl.textContent = ratioStr;
      dotEl.className = `pill-dot ${grpFail ? "fail" : grpWarn ? "warn" : "ok"}`;
    }

    // Render Camera Mount Matrix
    const mountListEl = $("cameraMountList");
    mountListEl.innerHTML = "";
    const mountedCount = cameraMounts.filter((m) => m.state === "1" || m.state === "2").length;
    $("cameraMountSummary").textContent = `${mountedCount}/${cameraMounts.length} 正常`;

    for (const m of cameraMounts) {
      const row = document.createElement("div");
      row.className = "mount-row";
      const pathEl = document.createElement("span");
      pathEl.className = "mount-path";
      pathEl.textContent = m.path;
      const stEl = document.createElement("span");
      const isOk = m.state === "1" || m.state === "2";
      stEl.className = `mount-state ${isOk ? "ok" : "fail"}`;
      stEl.textContent = m.state === "2" ? "无需屏蔽" : m.state === "1" ? "已生效" : "未挂载";
      row.appendChild(pathEl);
      row.appendChild(stEl);
      mountListEl.appendChild(row);
    }

    // Render Boot Log
    const logBox = $("bootLogBox");
    logBox.innerHTML = "";
    $("logLineCount").textContent = `${logLines.length} 行`;

    if (logLines.length === 0) {
      logBox.textContent = "(暂无日志)";
    } else {
      for (const line of logLines) {
        const span = document.createElement("span");
        let cls = "log-line";
        if (/\bERROR\b/.test(line)) cls += " fail";
        else if (/\bSKIP\b/.test(line)) cls += " warn";
        else if (/\bOK\b/.test(line)) cls += " ok";
        span.className = cls;
        span.textContent = line;
        logBox.appendChild(span);
      }
    }
  }

  function buildDiagnosticReport(data) {
    if (!data) return "";
    const { meta, config, items, cameraMounts, logLines } = data;
    const out = [];
    out.push(`# OnePlus 13T Fix 诊断报告`);
    out.push(`- 模块版本: ${meta.mod_version || "?"} (versionCode=${meta.mod_version_code || "?"})`);
    out.push(`- 机型 / 项目号: ${meta.model || "?"} / ${meta.prjname || "?"}`);
    out.push(`- 系统版本: ${meta.display_id || "?"}`);
    out.push(`- 激活槽位: ${meta.slot || "?"}`);
    out.push(`- 内核版本: ${meta.kernel_full || "?"}`);
    out.push(`- 检测时间: ${meta.check_time || "?"}`);
    if (config) {
      out.push(`- 功能开关: ESIM_MODE=${config.ESIM_MODE}, THERMAL=${config.ENABLE_THERMAL}, UFCS=${config.ENABLE_UFCS}, WIFI=${config.ENABLE_WIFI}`);
    }
    out.push("");
    out.push("## 修补状态明细");
    for (const item of items) {
      const tag = `[${(item.status || "").toUpperCase()}]`;
      out.push(`- ${tag} ${item.title}: ${item.summary}`);
      if (item.detail) {
        for (const d of item.detail.split(";;").filter(Boolean)) {
          out.push(`    - ${d}`);
        }
      }
    }
    const mountedCount = cameraMounts.filter((m) => m.state === "1" || m.state === "2").length;
    out.push("");
    out.push(`## 相机挂载汇总 (${mountedCount}/${cameraMounts.length})`);
    const missingMounts = cameraMounts.filter((m) => m.state !== "1" && m.state !== "2");
    if (missingMounts.length === 0) {
      out.push("- 全部已挂载");
    } else {
      for (const m of missingMounts) {
        out.push(`- [MISSING] ${m.path}`);
      }
    }
    out.push("");
    out.push("## post-fs-data.log");
    out.push("```text");
    out.push(logLines.join("\n"));
    out.push("```");
    return out.join("\n");
  }

  function setLoading(loading) {
    isLoading = loading;
    $("btnRefresh").disabled = loading;
    $("refreshIcon").classList.toggle("spin", loading);
  }

  async function refreshStatus(silent) {
    if (isLoading) return;
    setLoading(true);
    $("errorBanner").classList.add("hidden");

    if (!hasKsuBridge()) {
      $("previewBanner").classList.remove("hidden");
      renderData(buildPreviewSample());
      setLoading(false);
      if (!silent) showToast("已刷新模拟预览数据");
      return;
    }

    $("previewBanner").classList.add("hidden");
    const res = await ksuExec(STATUS_CMD);
    setLoading(false);

    if (res.errno !== 0 || !res.stdout.includes("@META")) {
      const errBanner = $("errorBanner");
      errBanner.textContent = `读取状态失败 (errno=${res.errno}): ${res.stderr || res.stdout || "未找到 status.sh，请确认模块已正确安装"}`;
      errBanner.classList.remove("hidden");
      if (!silent) showToast("读取状态失败");
      return;
    }

    const parsed = parseStatusOutput(res.stdout);
    renderData(parsed);
    if (!silent) showToast("状态已刷新");
  }

  async function runPatch5ga(triggerBtn) {
    if (!hasKsuBridge()) {
      showToast("预览模式下不可执行系统命令");
      return;
    }
    if (triggerBtn) triggerBtn.disabled = true;
    const res = await ksuExec(PATCH_5GA_CMD);
    if (triggerBtn) triggerBtn.disabled = false;

    if (res.errno === 0) {
      showToast("已重新注入 5G-A 特性，重启后完全生效");
      await refreshStatus(true);
    } else {
      showToast(`注入失败 (errno=${res.errno})`);
    }
  }

  async function updateConfig(key, value) {
    if (isSavingConfig) return;
    isSavingConfig = true;
    setConfigDisabled(true);

    if (!hasKsuBridge()) {
      previewConfig[key] = String(value);
      $("rebootHintBadge").classList.remove("hidden");
      renderData(buildPreviewSample());
      setConfigDisabled(false);
      isSavingConfig = false;
      showToast(`预览模式：已切换 ${key}=${value}`);
      return;
    }

    const cmd = `sh "${CONFIG_SCRIPT}" set ${key} ${value}`;
    const res = await ksuExec(cmd);
    setConfigDisabled(false);
    isSavingConfig = false;

    if (res.errno === 0) {
      $("rebootHintBadge").classList.remove("hidden");
      showToast("配置已保存，重启手机后生效");
      await refreshStatus(true);
    } else {
      showToast(`保存失败 (errno=${res.errno}): ${res.stderr || res.stdout}`);
      if (latestData && latestData.config) {
        renderConfigControls(latestData.config);
      }
    }
  }

  function setConfigDisabled(disabled) {
    document.querySelectorAll("#segEsim .seg-btn").forEach((b) => {
      b.disabled = disabled;
    });
    ["toggleThermal", "toggleUfcs", "toggleWifi"].forEach((id) => {
      const el = $(id);
      if (el) el.disabled = disabled;
    });
  }

  function bindEvents() {
    $("btnRefresh").addEventListener("click", () => refreshStatus(false));

    document.querySelectorAll("#segEsim .seg-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const val = btn.getAttribute("data-val");
        if (val !== null) updateConfig("ESIM_MODE", val);
      });
    });

    ["toggleThermal", "toggleUfcs", "toggleWifi"].forEach((id) => {
      const el = $(id);
      if (!el) return;
      el.addEventListener("change", () => {
        const key = el.getAttribute("data-key");
        if (key) updateConfig(key, el.checked ? "1" : "0");
      });
    });

    $("btnCopy").addEventListener("click", async () => {
      if (!latestData) {
        showToast("暂无可复制的诊断数据");
        return;
      }
      const ok = await copyText(buildDiagnosticReport(latestData));
      showToast(ok ? "已复制完整诊断报告" : "复制失败");
    });

    $("btnCopyLog").addEventListener("click", async () => {
      if (!latestData || latestData.logLines.length === 0) {
        showToast("暂无日志可复制");
        return;
      }
      const ok = await copyText(latestData.logLines.join("\n"));
      showToast(ok ? "已复制启动日志" : "复制失败");
    });

    $("btnPatch5ga").addEventListener("click", () => runPatch5ga($("btnPatch5ga")));
    $("btnPatch5gaQuiet").addEventListener("click", () => runPatch5ga($("btnPatch5gaQuiet")));

    document.querySelectorAll(".group-pill").forEach((pill) => {
      pill.addEventListener("click", () => {
        const targetId = pill.getAttribute("data-target");
        const target = targetId ? $(targetId) : null;
        if (target) {
          target.scrollIntoView({ behavior: "smooth", block: "start" });
        }
      });
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    bindEvents();
    refreshStatus(true);
  });
})();
