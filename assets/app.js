/* =====================================================================
 * 降本项目管理系统  前端应用  v2.0
 * 结构：CR 项目 → 物料 → 物料×供应商 → Should Cost / Milkrun / VMI
 * 两种运行模式：
 *   live — index.html（数据存 Supabase，需登录；配置见 supabase-config.js）
 *   demo — demo.html（内置示例数据，存浏览器 localStorage，无需登录）
 * ===================================================================== */
(function () {
  'use strict';

  var MODE = window.CR_MODE || 'live';
  function today() { return new Date().toISOString().slice(0, 10); }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function num(v) { if (v === '' || v === null || v === undefined) return null; var n = Number(v); return isNaN(n) ? null : n; }
  function uid(p) { return (p || 'id') + '_' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7); }

  /* ---------------- DOM 小工具 ---------------- */
  function h(tag, attrs, children) {
    var e = document.createElement(tag);
    if (attrs) Object.keys(attrs).forEach(function (k) {
      if (k === 'class') e.className = attrs[k];
      else if (k === 'style') e.style.cssText = attrs[k];
      else if (k.slice(0, 2) === 'on') e.addEventListener(k.slice(2), attrs[k]);
      else if (attrs[k] !== null && attrs[k] !== undefined) e.setAttribute(k, attrs[k]);
    });
    if (children != null) (Array.isArray(children) ? children : [children]).forEach(function (c) {
      if (c == null) return;
      e.appendChild(typeof c === 'string' || typeof c === 'number' ? document.createTextNode(String(c)) : c);
    });
    return e;
  }
  var fmt = {
    int: function (v) { return v == null ? '' : Number(v).toLocaleString('zh-CN', { maximumFractionDigits: 0 }); },
    number: function (v) { return v == null ? '' : Number(v).toLocaleString('zh-CN', { maximumFractionDigits: 2 }); },
    money: function (v) { return v == null ? '' : Number(v).toLocaleString('zh-CN', { minimumFractionDigits: 2, maximumFractionDigits: 2 }); },
    price: function (v) { return v == null ? '' : Number(v).toFixed(2); },
    pct: function (v) { return v == null ? '' : (Number(v) * 100).toFixed(1) + '%'; },
    date: function (v) { return v ? String(v).slice(0, 10) : ''; },
    datetime: function (v) {
      if (!v) return '';
      var d = new Date(v);
      return isNaN(d.getTime()) ? String(v) : d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
    }
  };
  function toast(msg, kind) {
    var box = document.getElementById('toast');
    if (!box) return;
    box.innerHTML = '';
    box.appendChild(h('div', { class: 'toast ' + (kind || 'ok') }, msg));
    box.style.display = 'block';
    setTimeout(function () { box.style.display = 'none'; }, 4000);
  }
  function csvCell(v) { var s = v == null ? '' : String(v); return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; }
  function csvDownload(filename, rows) {
    var txt = rows.map(function (r) { return r.map(csvCell).join(','); }).join('\r\n');
    var blob = new Blob(['\ufeff' + txt], { type: 'text/csv;charset=utf-8;' });
    var a = document.createElement('a');
    a.href = URL.createObjectURL(blob); a.download = filename; a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
  }
  function openModal(content) {
    var overlay = h('div', { class: 'overlay', onclick: function (e) { if (e.target === overlay) close(); } }, h('div', { class: 'modal' }, content));
    document.body.appendChild(overlay);
    function close() { if (overlay.parentNode) document.body.removeChild(overlay); }
    return { close: close };
  }
  /* 数据库/网络错误 → 人话 */
  var PG_MSG = {
    '23505': '编号重复：已存在相同的记录',
    '23503': '关联数据不存在：请先建好对应的 CR 项目 / 物料 / 供应商',
    '23514': '取值不合法：请检查下拉选项和数值范围',
    '42501': '没有权限执行此操作',
    '42P01': '数据表不存在：请先在 Supabase SQL Editor 执行建表脚本',
    'PGRST204': '数据库版本过旧：请在 Supabase SQL Editor 执行 downloads/CostReduction_Upgrade_v2.sql，然后刷新页面',
    'PGRST205': '数据表不存在：请先执行建表脚本，再到 Supabase Settings → API 点 Reload schema',
    'PGRST116': '记录不存在或已被删除，请刷新页面',
    'user_already_exists': '该邮箱已经注册过，请直接登录（或换一个邮箱）',
    'over_request_rate_limit': '操作太频繁，请稍等几秒再试',
    'weak_password': '密码太简单：请至少 6 位，并混用字母和数字',
    'email_address_invalid': '邮箱格式不正确或不在允许范围内',
    'email_address_not_authorized': '该邮箱不在允许注册范围内（Supabase → Authentication → Providers → Email）'
  };
  function friendly(e) {
    var m = (e && (e.message || e.description || e.msg || e.error_description)) || String(e);
    if (e && e.code && PG_MSG[e.code]) return PG_MSG[e.code];
    if (/Failed to fetch|NetworkError|Load failed|Network request failed/i.test(m)) return '连不上 Supabase：请检查网络，以及 supabase-config.js 里的 url 是否正确';
    return m;
  }
  function err(e) { toast(friendly(e), 'err'); }

  /* ---------------- 运行期上下文（索引与 Should Cost 汇总） ---------------- */
  var C = { dict: {}, dictLabels: {} };
  function buildCtx(cache) {
    C.projectByCode = {}; C.materialById = {}; C.supplierByCode = {}; C.linkById = {}; C.dict = {}; C.dictLabels = {};
    (cache.cr_projects || []).forEach(function (r) { C.projectByCode[r.code] = r; });
    (cache.materials || []).forEach(function (r) { C.materialById[r.id] = r; });
    (cache.suppliers || []).forEach(function (r) { C.supplierByCode[r.code] = r; });
    (cache.material_suppliers || []).forEach(function (r) { C.linkById[r.id] = r; });
    (cache.dict_entries || []).forEach(function (r) {
      (C.dict[r.category] = C.dict[r.category] || []).push(r.value);
      C.dictLabels[r.category + '|' + r.value] = r.label || r.value;
    });
    [['ms_role', ['独家', '一家', '备选', '候选']], ['ship_mode', ['VMI寄售', 'VMI非寄售', 'Milkrun', '普通到货']],
     ['stock_type', ['寄售K', '自有']], ['role', ['admin', 'editor', 'finance', 'viewer']]].forEach(function (p) {
      if (!C.dict[p[0]] || !C.dict[p[0]].length) C.dict[p[0]] = p[1].slice();
    });
    var byLink = {}, bySheet = {};
    (cache.sc_items || []).forEach(function (r) {
      var ver = Number(r.version || 1), k = r.link_id + '|V' + ver;
      bySheet[k] = bySheet[k] || { link_id: r.link_id, version: ver, sheet_id: r.link_id + '-V' + ver, before: 0, after: 0 };
      bySheet[k].before += Number(r.cost_before || 0);
      bySheet[k].after += Number(r.cost_after || 0);
    });
    Object.keys(bySheet).forEach(function (k) {
      var s = bySheet[k];
      if (!byLink[s.link_id] || s.version > byLink[s.link_id].version) byLink[s.link_id] = s;
    });
    C.scByLink = byLink; C.scBySheet = bySheet;
    C.matSavingByProject = {};
    (cache.materials || []).forEach(function (m) {
      var s = unitSaving(m), q = num(m.annual_qty);
      if (s == null || q == null) return;
      C.matSavingByProject[m.project_code] = (C.matSavingByProject[m.project_code] || 0) + s * q;
    });
  }
  function dictOptions(cat) { return C.dict[cat] || []; }
  function matName(id) { var m = C.materialById[id]; return m ? m.name : ''; }
  function supName(code) { var s = C.supplierByCode[code]; return s ? s.name : ''; }
  function linkTarget(linkId) { var s = C.scByLink[linkId]; return s ? s.after : null; }
  function linksOfMaterial(mid) { return (Store.cache.material_suppliers || []).filter(function (l) { return l.material_id === mid; }); }
  function weightedTarget(m) {
    var n = 0, d = 0;
    linksOfMaterial(m.id).forEach(function (l) { var t = linkTarget(l.id); if (t != null && l.share != null) { n += t * num(l.share); d += num(l.share); } });
    return d ? n / d : null;
  }
  function adoptedTarget(m) { var w = weightedTarget(m); return w != null ? w : num(m.target_price_input); }
  function currentPrice(m) { return m.actual_price != null && m.actual_price !== '' ? num(m.actual_price) : adoptedTarget(m); }
  function unitSaving(m) { var c = currentPrice(m); return (m.baseline_price == null || c == null) ? null : num(m.baseline_price) - c; }
  function msStats(code) {
    var total = 0, done = 0, overdue = 0;
    (Store.cache.milestones || []).forEach(function (m) {
      if (m.project_code !== code) return;
      total++; if (m.actual_date) done++; else if (m.plan_date && String(m.plan_date).slice(0, 10) < today()) overdue++;
    });
    return { total: total, done: done, overdue: overdue };
  }
  function msRate(p) { var s = msStats(p.code); return s.total ? s.done / s.total : null; }
  function milkStatus(r) {
    if (!r.plan_arrival) return '未排期';
    if (!r.actual_arrival) return '未到';
    return new Date(r.actual_arrival) <= new Date(r.plan_arrival) ? '准点' : '延误';
  }
  function vmiLevel(r) {
    if (num(r.current_stock) == null || num(r.stock_min) == null || num(r.stock_max) == null) return '';
    return num(r.current_stock) < num(r.stock_min) ? '低于下限' : (num(r.current_stock) > num(r.stock_max) ? '高于上限' : '正常');
  }
  function health(p) {
    var s = msStats(p.code), rate = s.total ? s.done / s.total : null;
    if (s.overdue > 0) return '红';
    if (p.status !== 'Implemented' && p.status !== 'Closed' && p.due_date && String(p.due_date).slice(0, 10) < today()) return '红';
    if (rate != null && rate < 1) return '黄';
    return '绿';
  }

  /* ---------------- 表与列定义 ---------------- */
  var TABLES = {
    cr_projects: {
      label: '项目主表', pk: 'code', desc: 'CR 编号是父键。负责人到人、计划日期到日是问责的起点；灰色列为自动计算。',
      cols: [
        { key: 'code', label: 'CR编号', type: 'text', required: true, width: 90, placeholder: 'CR-013' },
        { key: 'name', label: '项目名称', type: 'text', required: true, width: 160 },
        { key: 'category', label: '降本类型', type: 'select', dict: 'category', width: 150 },
        { key: 'strategy', label: '对应策略', type: 'select', dict: 'strategy', width: 170 },
        { key: 'plant', label: '工厂', type: 'text', width: 70 },
        { key: 'dept', label: '责任部门', type: 'text', width: 90 },
        { key: 'owner', label: '负责人', type: 'text', width: 80 },
        { key: 'owner_email', label: '负责人邮箱', type: 'email', width: 150 },
        { key: 'start_date', label: '计划开始', type: 'date', width: 100 },
        { key: 'due_date', label: '计划完成', type: 'date', width: 100 },
        { key: 'closed_date', label: '实际完成', type: 'date', width: 100 },
        { key: 'status', label: '状态', type: 'select', dict: 'status', width: 110, cls: 'st', default: 'Potential' },
        { key: 'annual_spend', label: '年度基准支出', type: 'money', width: 120 },
        { key: 'target_saving', label: '目标年化降本', type: 'money', width: 120 },
        { key: 'invest', label: '一次性投入', type: 'money', width: 100 },
        { key: 'net', label: '首年净收益', type: 'money', computed: true, width: 110, compute: function (r) { return r.target_saving == null ? null : num(r.target_saving) - num(r.invest || 0); } },
        { key: 'est_saving', label: '当前预计年化降本', type: 'money', computed: true, width: 130, compute: function (r) { return C.matSavingByProject[r.code] || 0; } },
        { key: 'ms_rate', label: '里程碑完成率', type: 'pct', computed: true, width: 100, compute: msRate },
        { key: 'overdue', label: '逾期里程碑', type: 'int', computed: true, width: 80, compute: function (r) { return msStats(r.code).overdue; } },
        { key: 'health', label: '健康灯', type: 'text', computed: true, width: 70, cls: 'health', compute: health },
        { key: 'description', label: '方案简述', type: 'textarea', width: 260 },
        { key: 'note', label: '备注', type: 'textarea', width: 180 }
      ]
    },
    materials: {
      label: '物料表', pk: 'id', desc: '物料挂在项目下。有供应商 Should Cost 测算时目标价按份额加权；否则用「目标价(录入)」。',
      cols: [
        { key: 'id', label: '物料行ID', type: 'text', required: true, width: 120, placeholder: 'CR-001-M1' },
        { key: 'project_code', label: 'CR编号', type: 'ref', required: true, ref: { table: 'cr_projects', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 110 },
        { key: 'material_code', label: '物料编码', type: 'text', width: 100, placeholder: 'SAP 物料号' },
        { key: 'name', label: '物料名称', type: 'text', required: true, width: 150 },
        { key: 'unit', label: '计量单位', type: 'text', width: 70 },
        { key: 'annual_qty', label: '年需求量', type: 'number', width: 90 },
        { key: 'baseline_price', label: '基线价', type: 'price', width: 90 },
        { key: 'target_price_input', label: '目标价(录入)', type: 'price', width: 90 },
        { key: 'target_weighted', label: '目标价(供应商加权)', type: 'price', computed: true, width: 120, compute: weightedTarget },
        { key: 'target_adopted', label: '采用目标价', type: 'price', computed: true, width: 90, compute: adoptedTarget },
        { key: 'actual_price', label: '实际价', type: 'price', width: 90 },
        { key: 'current_price', label: '当前价', type: 'price', computed: true, width: 90, compute: currentPrice },
        { key: 'unit_saving', label: '单件降本', type: 'price', computed: true, width: 90, compute: unitSaving },
        { key: 'pct', label: '单件降幅', type: 'pct', computed: true, width: 80, compute: function (r) { var s = unitSaving(r); return (s == null || !num(r.baseline_price)) ? null : s / num(r.baseline_price); } },
        { key: 'annual_saving', label: '年化降本', type: 'money', computed: true, width: 120, compute: function (r) { var s = unitSaving(r); return (s == null || r.annual_qty == null) ? null : s * num(r.annual_qty); } },
        { key: 'note', label: '备注', type: 'textarea', width: 160 }
      ]
    },
    material_suppliers: {
      label: '物料供应商', pk: 'id', desc: '物料 × 供应商 关联。目标价自动取该关联最新版本 Should Cost 的降本后合计；份额用于计算物料的加权目标价。',
      cols: [
        { key: 'id', label: '关联ID', type: 'text', required: true, width: 130, placeholder: 'CR-001-M1-S1' },
        { key: 'material_id', label: '物料行ID', type: 'ref', required: true, ref: { table: 'materials', key: 'id', label: function (r) { return r.id + ' ' + r.name; } }, width: 170 },
        { key: 'project_code', label: 'CR编号', type: 'text', computed: true, width: 90, compute: function (r) { var m = C.materialById[r.material_id]; return m ? m.project_code : ''; } },
        { key: 'supplier_code', label: '供应商编码', type: 'ref', required: true, ref: { table: 'suppliers', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 160 },
        { key: 'supplier_name', label: '供应商名称', type: 'text', computed: true, width: 150, compute: function (r) { return supName(r.supplier_code); } },
        { key: 'role', label: '角色', type: 'select', dict: 'ms_role', width: 70, default: '一家' },
        { key: 'share', label: '份额', type: 'pct', width: 70, default: 1 },
        { key: 'target_sc', label: '目标价(ShouldCost)', type: 'price', computed: true, width: 120, compute: function (r) { return linkTarget(r.id); } },
        { key: 'weighted', label: '加权贡献', type: 'price', computed: true, width: 90, compute: function (r) { var t = linkTarget(r.id); return (t == null || r.share == null) ? null : t * num(r.share); } },
        { key: 'ship_mode', label: '送货方式', type: 'select', dict: 'ship_mode', width: 90, default: '普通到货' },
        { key: 'contract_no', label: '合同/协议号', type: 'text', width: 120 },
        { key: 'note', label: '备注', type: 'textarea', width: 180 }
      ]
    },
    sc_items: {
      label: 'Should Cost 测算', pk: 'id', desc: '挂在 物料×供应商 下。同一关联可建多个版本（重谈一次加一个版本），下方比价区按关联取最新版本。',
      cols: [
        { key: 'link_id', label: '关联ID', type: 'ref', required: true, ref: { table: 'material_suppliers', key: 'id', label: function (r) { return r.id + ' ' + supName(r.supplier_code); } }, width: 170 },
        { key: 'version', label: '版本', type: 'number', required: true, width: 60, default: 1 },
        { key: 'material_name', label: '物料', type: 'text', computed: true, width: 140, compute: function (r) { var l = C.linkById[r.link_id]; return l ? matName(l.material_id) : ''; } },
        { key: 'supplier_name', label: '供应商', type: 'text', computed: true, width: 140, compute: function (r) { var l = C.linkById[r.link_id]; return l ? supName(l.supplier_code) : ''; } },
        { key: 'item', label: '成本科目', type: 'select', dict: 'sc_item', required: true, width: 150 },
        { key: 'logic_before', label: '原报价测算逻辑', type: 'textarea', width: 240 },
        { key: 'cost_before', label: '原单件成本', type: 'price', width: 90 },
        { key: 'logic_after', label: '降本后测算逻辑', type: 'textarea', width: 240 },
        { key: 'cost_after', label: '降本后单件成本', type: 'price', width: 100 },
        { key: 'saving', label: '单件降本额', type: 'price', computed: true, width: 90, compute: function (r) { return (r.cost_before == null || r.cost_after == null) ? null : num(r.cost_before) - num(r.cost_after); } },
        { key: 'contrib', label: '降本贡献占比', type: 'pct', computed: true, width: 100, compute: function (r) { var s = C.scBySheet[r.link_id + '|V' + (r.version || 1)]; if (!s) return null; var d = s.before - s.after; return d ? (num(r.cost_before) - num(r.cost_after)) / d : null; } },
        { key: 'note', label: '备注', type: 'textarea', width: 140 }
      ]
    },
    milkrun_batches: {
      label: 'Milkrun 批次', pk: 'id', desc: '每一批次一行。计划/实际到货时间自动算延迟与准点状态；车次目标与实际成本自动算差异。',
      cols: [
        { key: 'id', label: '批次号', type: 'text', required: true, width: 190, placeholder: 'CR-011-R1-20261203-A' },
        { key: 'route_id', label: '路线ID', type: 'text', width: 110, placeholder: 'CR-011-R1' },
        { key: 'project_code', label: 'CR编号', type: 'ref', ref: { table: 'cr_projects', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 110 },
        { key: 'carrier', label: '承运商', type: 'text', width: 100 },
        { key: 'plan_arrival', label: '计划到货', type: 'datetime', width: 140 },
        { key: 'actual_arrival', label: '实际到货', type: 'datetime', width: 140 },
        { key: 'late_hours', label: '延迟(小时)', type: 'number', computed: true, width: 80, compute: function (r) { return (r.plan_arrival && r.actual_arrival) ? Math.round((new Date(r.actual_arrival) - new Date(r.plan_arrival)) / 360000) / 10 : null; } },
        { key: 'ontime', label: '准点状态', type: 'text', computed: true, width: 80, cls: 'st', compute: milkStatus },
        { key: 'stops', label: '停靠供应商数', type: 'number', width: 90 },
        { key: 'target_cost', label: '车次目标成本', type: 'price', width: 100 },
        { key: 'actual_cost', label: '车次实际成本', type: 'price', width: 100 },
        { key: 'cost_diff', label: '成本差异', type: 'price', computed: true, width: 90, compute: function (r) { return (r.target_cost == null || r.actual_cost == null) ? null : num(r.target_cost) - num(r.actual_cost); } },
        { key: 'note', label: '备注', type: 'textarea', width: 160 }
      ]
    },
    vmi_agreements: {
      label: 'VMI 协议', pk: 'id', desc: '按 供应商 × 物料 一份协议。当前寄售库存低于下限或高于上限自动预警。',
      cols: [
        { key: 'id', label: '协议ID', type: 'text', required: true, width: 90, placeholder: 'VMI-001' },
        { key: 'project_code', label: 'CR编号', type: 'ref', ref: { table: 'cr_projects', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 110 },
        { key: 'supplier_code', label: '供应商编码', type: 'ref', ref: { table: 'suppliers', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 160 },
        { key: 'supplier_name', label: '供应商名称', type: 'text', computed: true, width: 150, compute: function (r) { return supName(r.supplier_code); } },
        { key: 'material_code', label: '物料编码', type: 'text', width: 100 },
        { key: 'material_name', label: '物料名称', type: 'text', computed: true, width: 140, compute: function (r) { var m = (Store.cache.materials || []).filter(function (x) { return x.material_code && x.material_code === r.material_code; })[0]; return m ? m.name : ''; } },
        { key: 'stock_type', label: '库存类型', type: 'select', dict: 'stock_type', width: 80, default: '寄售K' },
        { key: 'sa_number', label: 'SAP计划协议号', type: 'text', width: 130 },
        { key: 'stock_min', label: '最低库存', type: 'number', width: 90 },
        { key: 'stock_max', label: '最高库存', type: 'number', width: 90 },
        { key: 'target_days', label: '目标覆盖天数', type: 'number', width: 100 },
        { key: 'current_stock', label: '当前寄售库存', type: 'number', width: 110 },
        { key: 'level', label: '水位状态', type: 'text', computed: true, width: 90, cls: 'st', compute: vmiLevel },
        { key: 'expire_date', label: '协议到期日', type: 'date', width: 100 },
        { key: 'owner', label: '负责人', type: 'text', width: 80 },
        { key: 'attachment_name', label: '协议附件', type: 'text', computed: true, width: 190, compute: function (r) { return r.attachment_name || ''; } },
        { key: 'note', label: '备注', type: 'textarea', width: 160 }
      ]
    },
    milestones: {
      label: '里程碑', pk: 'id', desc: '每个项目建议固定四步：方案确认 → 供应商/方案落地 → 试样或小批验证 → 财务确认闭环。状态按日期自动计算。',
      cols: [
        { key: 'project_code', label: 'CR编号', type: 'ref', required: true, ref: { table: 'cr_projects', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 110 },
        { key: 'project_name', label: '项目名称', type: 'text', computed: true, width: 150, compute: function (r) { var p = C.projectByCode[r.project_code]; return p ? p.name : ''; } },
        { key: 'seq', label: '序号', type: 'number', required: true, width: 50, default: 1 },
        { key: 'name', label: '里程碑', type: 'text', required: true, width: 160 },
        { key: 'owner', label: '负责人', type: 'text', width: 80 },
        { key: 'plan_date', label: '计划日期', type: 'date', width: 100 },
        { key: 'actual_date', label: '实际日期', type: 'date', width: 100 },
        { key: 'status', label: '状态', type: 'text', computed: true, width: 80, cls: 'st', compute: function (r) { if (r.actual_date) return '已完成'; if (!r.plan_date) return '未排期'; return String(r.plan_date).slice(0, 10) < today() ? '逾期' : '进行中'; } },
        { key: 'note', label: '备注', type: 'textarea', width: 180 }
      ]
    },
    savings_periods: {
      label: '季度金额', pk: 'id', desc: 'FTG 三态桶：Potential → Firm → Implemented。同一项目同一季度只能一行。Implemented 与财务确认字段仅财务/管理员可填。',
      cols: [
        { key: 'project_code', label: 'CR编号', type: 'ref', required: true, ref: { table: 'cr_projects', key: 'code', label: function (r) { return r.code + ' ' + r.name; } }, width: 110 },
        { key: 'project_name', label: '项目名称', type: 'text', computed: true, width: 150, compute: function (r) { var p = C.projectByCode[r.project_code]; return p ? p.name : ''; } },
        { key: 'year_quarter', label: '年季度', type: 'select', dict: 'quarter', required: true, width: 90 },
        { key: 'potential', label: 'Potential', type: 'money', width: 110 },
        { key: 'firm', label: 'Firm', type: 'money', width: 110 },
        { key: 'implemented', label: 'Implemented', type: 'money', width: 110, lockFor: ['editor'] },
        { key: 'pipeline', label: 'Total Pipeline', type: 'money', computed: true, width: 120, compute: function (r) { return num(r.potential || 0) + num(r.firm || 0) + num(r.implemented || 0); } },
        { key: 'confirmed_by', label: '财务确认人', type: 'text', width: 100, lockFor: ['editor'] },
        { key: 'confirmed_date', label: '确认日期', type: 'date', width: 100, lockFor: ['editor'] },
        { key: 'note', label: '备注', type: 'textarea', width: 180 }
      ]
    },
    suppliers: {
      label: '供应商', pk: 'code', desc: '当前账号的供应商主数据，可在本账号的不同项目间复用。编码建议与 SAP 供应商编码一致。',
      cols: [
        { key: 'code', label: '供应商编码', type: 'text', required: true, width: 120, placeholder: 'SUP-001' },
        { key: 'name', label: '供应商名称', type: 'text', required: true, width: 220 },
        { key: 'note', label: '备注', type: 'textarea', width: 240 }
      ]
    },
    dict_entries: {
      label: '字典', pk: 'id', desc: '所有下拉的数据源。类别：category 降本类型 / strategy 对应策略 / status 状态 / quarter 年季度 / sc_item 成本科目。',
      cols: [
        { key: 'category', label: '类别', type: 'text', required: true, width: 130 },
        { key: 'value', label: '值', type: 'text', required: true, width: 220 },
        { key: 'label', label: '显示名', type: 'text', width: 220 },
        { key: 'sort', label: '排序', type: 'number', width: 70 }
      ]
    },
    profiles: {
      label: '用户', pk: 'id', desc: '第一个注册的用户自动成为 admin；其他用户默认 viewer（上级只读），由 admin 改为 editor（下属填报）或 finance（财务确认）。',
      cols: [
        { key: 'email', label: '邮箱', type: 'email', width: 220 },
        { key: 'name', label: '姓名', type: 'text', width: 140 },
        { key: 'role', label: '角色', type: 'select', dict: 'role', width: 140, default: 'viewer' }
      ]
    }
  };
  var DATA_TABLES = Object.keys(TABLES);

  /* ---------------- 数据层 ---------------- */
  var Store = { sb: null, cache: {}, me: null, ready: false };
  Store.can = function (perm) {
    var role = Store.me ? Store.me.role : '';
    if (perm === 'edit') return role === 'admin' || role === 'editor';
    if (perm === 'confirm') return role === 'admin' || role === 'finance';
    if (perm === 'admin') return role === 'admin';
    return false;
  };
  Store.locked = function (col) { return !!(col.lockFor && Store.me && col.lockFor.indexOf(Store.me.role) >= 0); };
  function afterLoad() { buildCtx(Store.cache); }

  var DemoStore = {
    key: 'cr_demo_db_v2',
    init: function () {
      var raw = null;
      try { raw = localStorage.getItem(this.key); } catch (e) {}
      try { Store.cache = raw ? JSON.parse(raw) : null; } catch (e) { Store.cache = null; }
      if (!Store.cache || !Store.cache.cr_projects) Store.cache = window.CR_DEMO_DATA();
      Store.me = { id: 'demo', email: 'demo@example.com', name: '演示用户', role: 'admin' };
      Store.ready = true;
      this.save();
      return Promise.resolve();
    },
    save: function () { try { localStorage.setItem(this.key, JSON.stringify(Store.cache)); } catch (e) {} },
    load: function () { afterLoad(); return Promise.resolve(); },
    upsert: function (t, row) {
      var T = TABLES[t], rows = Store.cache[t] = Store.cache[t] || [];
      var i = rows.findIndex(function (r) { return r[T.pk] === row[T.pk]; });
      if (i >= 0) rows[i] = Object.assign({}, rows[i], row); else rows.push(row);
      this.save(); afterLoad();
      return Promise.resolve(row);
    },
    remove: function (t, val) {
      var T = TABLES[t];
      Store.cache[t] = (Store.cache[t] || []).filter(function (r) { return r[T.pk] !== val; });
      this.save(); afterLoad();
      return Promise.resolve();
    },
    insertMany: function (t, rows) {
      var T = TABLES[t], all = Store.cache[t] = Store.cache[t] || [];
      rows.forEach(function (r) { r[T.pk] = uid(t.slice(0, 2)); all.push(r); });
      this.save(); afterLoad();
      return Promise.resolve();
    },
    reset: function () { Store.cache = window.CR_DEMO_DATA(); this.save(); afterLoad(); },
    signOut: function () { return Promise.resolve(); }
  };

  var SupaStore = {
    init: function () {
      var cfg = window.SUPABASE_CONFIG || {};
      if (!/^https?:\/\/\S+$/i.test(cfg.url || '') || /YOUR/i.test(cfg.url) || !cfg.anonKey || /YOUR/i.test(cfg.anonKey)) throw new Error('CONFIG_MISSING');
      if (!window.supabase || typeof window.supabase.createClient !== 'function') throw new Error('SDK_MISSING');
      Store.sb = window.supabase.createClient(cfg.url, cfg.anonKey);
    },
    loadProfile: function () {
      return Store.sb.auth.getUser().then(function (res) {
        var u = res.data.user;
        if (!u) { Store.me = null; return; }
        return Store.sb.from('profiles').select('*').eq('id', u.id).maybeSingle().then(function (r) {
          if (r.error) throw r.error;
          if (!r.data) throw new Error('PROFILE_MISSING');
          Store.me = r.data;
        });
      });
    },
    load: function () {
      return Promise.all(DATA_TABLES.map(function (t) {
        // 显式请求 v2 字段：旧库会在加载时给出明确升级提示，而不是保存附件时才失败。
        var selection = '*';
        if (t !== 'profiles' && t !== 'dict_entries') selection += ',owner_id';
        if (t === 'vmi_agreements') selection += ',attachment_path,attachment_name,attachment_size,attachment_type,attachment_uploaded_at';
        return Store.sb.from(t).select(selection).then(function (r) {
          if (r.error) { r.error.message = TABLES[t].label + '：' + r.error.message; throw r.error; }
          return r.data || [];
        });
      })).then(function (arr) {
        var cache = {};
        DATA_TABLES.forEach(function (t, i) { cache[t] = arr[i]; });
        Store.cache = cache; Store.ready = true; afterLoad();
      });
    },
    upsert: function (t, row) {
      var T = TABLES[t];
      // 新增还是修改，看这条主键在缓存里是否已存在（新记录的编号是用户在表单里填的，不能拿它当依据）
      var known = (Store.cache[t] || []).some(function (r) { return r[T.pk] === row[T.pk]; });
      var q = known ? Store.sb.from(t).update(row).eq(T.pk, row[T.pk]) : Store.sb.from(t).insert(row);
      return q.select().single().then(function (r) {
        if (r.error && !known && r.error.code === '23505' && row[T.pk] != null && row[T.pk] !== '') {   // 缓存过期：其实已存在 → 改为更新
          return Store.sb.from(t).update(row).eq(T.pk, row[T.pk]).select().single().then(function (r2) {
            if (r2.error) throw r2.error;
            return SupaStore.load().then(function () { return r2.data; });
          });
        }
        if (r.error) throw r.error;
        return SupaStore.load().then(function () { return r.data; });
      });
    },
    remove: function (t, val) {
      var T = TABLES[t];
      return Store.sb.from(t).delete().eq(T.pk, val).then(function (r) {
        if (r.error) throw r.error;
        return SupaStore.load();
      });
    },
    signIn: function (email, pw) {
      return Store.sb.auth.signInWithPassword({ email: email, password: pw }).then(function (r) {
        if (r.error) throw r.error;
        return SupaStore.loadProfile();
      });
    },
    signUp: function (email, pw, name) {
      // 邮件确认链接必须回到当前部署的网站，而不是 Supabase 默认的 localhost。
      // 同时需要在 Supabase → Authentication → URL Configuration 里把本站加入 Redirect URLs。
      var backTo = window.location.origin + window.location.pathname;
      return Store.sb.auth.signUp({ email: email, password: pw, options: { data: { name: name }, emailRedirectTo: backTo } }).then(function (r) {
        if (r.error) throw r.error;
        if (!r.data.session) throw new Error('NEED_CONFIRM');
        return SupaStore.loadProfile();
      });
    },
    insertMany: function (t, rows) {
      return Store.sb.from(t).insert(rows).then(function (r) {
        if (r.error) throw r.error;
        return SupaStore.load();
      });
    },
    signOut: function () {
      // 即使网络请求失败也清掉本地登录态，避免卡在系统里
      return Store.sb.auth.signOut().catch(function () {}).then(function () { Store.me = null; Store.ready = false; });
    }
  };
  var DS = MODE === 'demo' ? DemoStore : SupaStore;

  /* ---------------- 通用表格页 ---------------- */
  function statusClass(v) {
    if (v === '红' || v === '逾期' || v === '延误' || v === '低于下限' || v === 'Dropped') return 'st-bad';
    if (v === '黄' || v === '进行中' || v === '未到' || v === '高于上限' || v === 'Firm' || v === 'Potential') return 'st-warn';
    if (v === '绿' || v === '已完成' || v === '准点' || v === '正常' || v === 'Implemented' || v === 'Closed') return 'st-good';
    return '';
  }
  function cellValue(c, r) { return c.computed ? c.compute(r) : r[c.key]; }
  function cellText(c, r) {
    var v = cellValue(c, r);
    return v == null || v === '' ? '' : (fmt[c.type] ? fmt[c.type](v) : String(v));
  }
  function csvRows(t, rows) {
    var cols = TABLES[t].cols;
    return [cols.map(function (c) { return c.label; })].concat(rows.map(function (r) {
      return cols.map(function (c) { var v = cellValue(c, r); return (c.type === 'pct' && v != null) ? Number(v).toFixed(4) : v; });
    }));
  }
  function canWrite(t) {
    if (t === 'dict_entries' || t === 'profiles') return Store.can('admin');
    if (t === 'savings_periods') return Store.can('edit') || Store.can('confirm');
    return Store.can('edit');
  }
  function canInsert(t) {
    if (t === 'savings_periods') return Store.can('edit');
    return canWrite(t);
  }
  function actionButton(label, fn, kind, title) {
    return h('button', { type: 'button', class: 'op-btn ' + (kind || ''), title: title || null, onclick: fn }, label);
  }
  function quickUpdate(tname, row, patch, onDone, message) {
    var payload = {}; payload[TABLES[tname].pk] = row[TABLES[tname].pk];
    Object.assign(payload, patch);
    DS.upsert(tname, payload).then(function () { if (onDone) onDone(); toast(message || '已更新'); }).catch(err);
  }
  function removeRow(tname, row, onDone) {
    var T = TABLES[tname], label = row[T.pk] + (row.name ? ' ' + row.name : '');
    if (!confirm('确认删除「' + label + '」？此操作不可恢复。')) return;
    DS.remove(tname, row[T.pk]).then(function () {
      if (MODE === 'live' && tname === 'vmi_agreements' && row.attachment_path) return Store.sb.storage.from('vmi-agreements').remove([row.attachment_path]).then(function () {});
    }).then(function () { if (onDone) onDone(); toast('已删除'); }).catch(err);
  }
  function rowOps(tname, r, onDone) {
    var ops = h('td', { class: 'ops' });
    if (canWrite(tname)) ops.appendChild(actionButton('编辑', function () { openForm(tname, r, onDone); }));
    if (tname === 'milestones' && canWrite(tname)) {
      ops.appendChild(actionButton(r.actual_date ? '重开' : '完成', function () {
        quickUpdate(tname, r, { actual_date: r.actual_date ? null : today() }, onDone, r.actual_date ? '里程碑已重开' : '里程碑已完成');
      }, r.actual_date ? '' : 'good'));
    }
    if (tname === 'milkrun_batches' && canWrite(tname) && !r.actual_arrival) {
      ops.appendChild(actionButton('到货', function () { quickUpdate(tname, r, { actual_arrival: new Date().toISOString() }, onDone, '已登记实际到货时间'); }, 'good'));
    }
    if (tname === 'savings_periods' && Store.can('confirm') && !r.confirmed_date) {
      ops.appendChild(actionButton('财务确认', function () {
        if (!confirm('确认该季度 Implemented 金额及财务信息？')) return;
        quickUpdate(tname, r, { confirmed_by: Store.me.name || Store.me.email, confirmed_date: today() }, onDone, '财务确认已完成');
      }, 'good'));
    }
    if (tname === 'vmi_agreements' && canWrite(tname)) ops.appendChild(actionButton('附件', function () { openVmiAttachment(r, onDone); }));
    if (tname === 'material_suppliers' && canWrite(tname)) {
      ops.appendChild(actionButton('+SC', function () {
        var version = 1;
        (Store.cache.sc_items || []).forEach(function (s) { if (s.link_id === r.id) version = Math.max(version, Number(s.version || 0) + 1); });
        openForm('sc_items', null, onDone, { link_id: r.id, version: version });
      }, '', '为此物料×供应商新增 Should Cost 科目'));
    }
    if (Store.can('admin')) ops.appendChild(actionButton('删除', function () { removeRow(tname, r, onDone); }, 'danger'));
    if (!ops.childNodes.length) ops.appendChild(h('span', { class: 'muted' }, '只读'));
    return ops;
  }
  function emptyText(tname) {
    if (tname === 'cr_projects') return '暂无项目。点击上方「＋ 新增」创建第一个 CR 项目；正式账号不会自动载入演示数据。';
    if (tname === 'materials') return (Store.cache.cr_projects || []).length ? '暂无物料。点击「＋ 新增」，将物料挂到 CR 项目下。' : '请先创建 CR 项目，再回来添加物料。';
    if (tname === 'suppliers') return '暂无供应商。点击「＋ 新增」建立本账号的供应商主数据。';
    if (tname === 'material_suppliers') return '暂无关联。请先准备物料与供应商，再建立「物料 × 供应商」。';
    if (tname === 'sc_items') return '暂无 Should Cost。可先在「物料供应商」行内点 +SC，或点击「＋ 新增」。';
    if (tname === 'vmi_agreements') return '暂无 VMI 协议。新增后可上传协议附件并跟踪库存水位。';
    if (tname === 'milkrun_batches') return '暂无批次。新增计划到货后，可在行内直接登记实际到货。';
    if (tname === 'milestones') return '暂无里程碑。可先创建项目，再使用「为项目生成四步模板」。';
    if (tname === 'savings_periods') return '暂无季度金额。请按项目与季度建立 Potential / Firm / Implemented 记录。';
    return '暂无数据。';
  }
  function renderTablePage(box, tname, opts) {
    opts = opts || {};
    var T = TABLES[tname];
    function currentRows() {
      var r = (Store.cache[tname] || []).slice();
      if (opts.filter) r = r.filter(opts.filter);
      if (opts.sort) r.sort(opts.sort);
      return r;
    }
    var keyword = '';
    var tbody = h('tbody');
    var headCells = [h('th', { class: 'ops' }, '操作')].concat(T.cols.map(function (c) { return h('th', { style: 'min-width:' + c.width + 'px' }, c.label); }));
    var tbl = h('table', { class: 'grid' }, [h('thead', null, h('tr', null, headCells)), tbody]);
    var count = h('span', { class: 'muted' }, '');
    function draw() {
      tbody.innerHTML = '';
      var rows = currentRows();
      var list = keyword ? rows.filter(function (r) { return T.cols.some(function (c) { return cellText(c, r).toLowerCase().indexOf(keyword) >= 0; }); }) : rows;
      if (!list.length) {
        tbody.appendChild(h('tr', null, h('td', { class: 'empty-cell', colspan: T.cols.length + 1 }, keyword ? '没有符合搜索条件的记录。' : emptyText(tname))));
      }
      list.forEach(function (r) {
        var tds = [rowOps(tname, r, draw)];
        T.cols.forEach(function (c) {
          var cls = [c.computed ? 'calc' : '', c.cls === 'st' ? statusClass(cellValue(c, r)) : '', c.cls === 'health' ? 'health ' + statusClass(cellValue(c, r)) : '', c.type === 'textarea' ? 'wrap' : '', c.type === 'money' || c.type === 'number' || c.type === 'price' || c.type === 'pct' ? 'r' : ''].filter(Boolean).join(' ');
          var td = h('td', { class: cls });
          if (tname === 'vmi_agreements' && c.key === 'attachment_name' && r.attachment_path) {
            td.appendChild(actionButton('下载 ' + (r.attachment_name || '协议附件'), function () { downloadVmiAttachment(r); }, 'file-link'));
          } else td.appendChild(document.createTextNode(cellText(c, r) || ' '));
          tds.push(td);
        });
        tbody.appendChild(h('tr', null, tds));
      });
      count.textContent = '共 ' + list.length + ' 行';
    }
    if (!opts.noHead) box.appendChild(h('div', { class: 'page-head' }, [h('h1', null, T.label), h('p', { class: 'desc' }, T.desc)]));
    var toolbar = h('div', { class: 'toolbar' }, [
      h('input', { type: 'search', placeholder: '搜索…', oninput: function () { keyword = this.value.trim().toLowerCase(); draw(); } }),
      count, h('span', { class: 'spacer' })
    ]);
    if (canInsert(tname)) toolbar.appendChild(h('button', { class: 'primary', onclick: function () { openForm(tname, null, draw); } }, '＋ 新增'));
    toolbar.appendChild(h('button', { onclick: function () { csvDownload(T.label + '.csv', csvRows(tname, currentRows())); } }, '导出 CSV'));
    if (tname === 'savings_periods') toolbar.appendChild(h('button', { onclick: function () { csvDownload('FTG_export.csv', ftgExport()); } }, '导出 FTG 格式'));
    if (tname === 'milestones' && canInsert(tname)) toolbar.appendChild(h('button', { onclick: addMilestoneTemplate, disabled: (Store.cache.cr_projects || []).length ? null : '' }, '为项目生成四步模板'));
    box.appendChild(toolbar);
    box.appendChild(h('div', { class: 'grid-wrap' }, tbl));
    draw();
  }

  function addMilestoneTemplate() {
    var sel = h('select');
    (Store.cache.cr_projects || []).forEach(function (p) { sel.appendChild(h('option', { value: p.code }, p.code + ' ' + p.name)); });
    var go = h('button', { class: 'primary', onclick: function () {
      var code = sel.value, existing = (Store.cache.milestones || []).filter(function (m) { return m.project_code === code; });
      if (existing.length) { toast(code + ' 已有 ' + existing.length + ' 条里程碑', 'err'); return; }
      var tpl = ['方案确认与基线锁定', '供应商/方案落地', '试样或小批验证', '财务确认闭环'];
      // 四条一次性写入（一次请求），主键由数据库生成
      var chain = DS.insertMany('milestones', tpl.map(function (nm, i) {
        return { project_code: code, seq: i + 1, name: nm, owner: '', plan_date: null, actual_date: null, note: '' };
      }));
      chain.then(function () { modal.close(); render(); toast('已为 ' + code + ' 生成 4 条里程碑'); }).catch(err);
    } }, '生成');
    var modal = openModal(h('div', null, [h('h2', null, '选择项目'), h('p', { class: 'desc' }, '将生成 4 条里程碑：方案确认 → 供应商/方案落地 → 试样或小批验证 → 财务确认闭环'), h('label', { class: 'field' }, ['项目', sel]), h('div', { class: 'modal-foot' }, [h('button', { onclick: function () { modal.close(); } }, '取消'), go])]));
  }

  function openForm(tname, row, onDone, defaults) {
    var T = TABLES[tname], isNew = !row;
    row = Object.assign({}, defaults || {}, row || {});
    var hidePk = isNew && T.pk === 'id' && tname !== 'materials' && tname !== 'material_suppliers' && tname !== 'milkrun_batches' && tname !== 'vmi_agreements';
    var fields = {};
    var body = h('div', { class: 'form' });
    T.cols.forEach(function (c) {
      if (c.computed) return;
      if (isNew && c.default != null && row[c.key] == null) row[c.key] = c.default;
      var cur = row[c.key], input, isPk = c.key === T.pk;
      if (c.type === 'select' || c.type === 'ref') {
        input = h('select');
        if (!c.required) input.appendChild(h('option', { value: '' }, '—'));
        var opts = c.type === 'select' ? dictOptions(c.dict).map(function (v) { return { v: v, l: C.dictLabels[c.dict + '|' + v] || v }; })
          : (Store.cache[c.ref.table] || []).map(function (r) { return { v: r[c.ref.key], l: c.ref.label(r) }; });
        opts.forEach(function (o) { input.appendChild(h('option', { value: o.v }, o.l)); });
        if (cur != null && cur !== '' && !opts.some(function (o) { return o.v === cur; })) input.appendChild(h('option', { value: cur }, String(cur) + '（未在字典/主数据中）'));
        input.value = cur == null ? '' : String(cur);
      } else if (c.type === 'textarea') {
        input = h('textarea', { rows: 3 }, cur == null ? '' : String(cur));
      } else {
        var itype = (c.type === 'number' || c.type === 'money' || c.type === 'price' || c.type === 'pct') ? 'number' : (c.type === 'datetime' ? 'datetime-local' : c.type);
        var val = cur == null ? '' : String(cur);
        if (c.type === 'pct') val = cur == null ? '' : String(Number(cur) * 100);
        if (c.type === 'datetime' && val) { var d = new Date(val); val = d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + 'T' + pad(d.getHours()) + ':' + pad(d.getMinutes()); }
        input = h('input', { type: itype, step: (c.type === 'money' || c.type === 'price' || c.type === 'pct') ? 'any' : null });
        input.value = val;
        if (c.placeholder) input.placeholder = c.placeholder;
        if (c.type === 'pct') input.placeholder = '例如 60 表示 60%';
      }
      if (isPk && !isNew) input.disabled = true;
      if (Store.locked(c)) { input.disabled = true; input.title = '当前角色不可修改此字段'; }
      fields[c.key] = { input: input, col: c };
      if (isPk && hidePk) return;
      body.appendChild(h('label', { class: 'field' + (c.type === 'textarea' ? ' wide' : '') }, [h('span', { class: 'flabel' }, c.label + (c.required ? ' *' : '')), input]));
    });
    var saveBtn = h('button', { class: 'primary' }, '保存');
    saveBtn.addEventListener('click', function () {
      var payload = {}, missing = [];
      if (!isNew) payload[T.pk] = row[T.pk];        // 编辑时一定带上主键（即使表单里没有这一列，如用户档案）
      T.cols.forEach(function (c) {
        if (c.computed) return;
        var f = fields[c.key], raw = f.input.value;
        if (f.input.disabled) { if (row[c.key] != null) payload[c.key] = row[c.key]; return; }
        if (c.key === T.pk && hidePk) return;
        if (raw === '' || raw == null) { payload[c.key] = null; if (c.required) missing.push(c.label); return; }
        if (c.type === 'number' || c.type === 'money' || c.type === 'price') payload[c.key] = num(raw);
        else if (c.type === 'pct') payload[c.key] = num(raw) / 100;
        else if (c.type === 'datetime') payload[c.key] = new Date(raw).toISOString();
        else payload[c.key] = raw;
      });
      if (missing.length) { toast('请填写：' + missing.join('、'), 'err'); return; }
      if (isNew && hidePk && MODE === 'demo') payload[T.pk] = uid(tname.slice(0, 2));
      saveBtn.disabled = true;
      DS.upsert(tname, payload).then(function () { modal.close(); toast('已保存'); if (onDone) onDone(); }).catch(function (e) { saveBtn.disabled = false; err(e); });
    });
    var modal = openModal(h('div', null, [h('h2', null, (isNew ? '新增' : '编辑') + T.label), body, h('div', { class: 'modal-foot' }, [h('button', { onclick: function () { modal.close(); } }, '取消'), saveBtn])]));
    var first = body.querySelector('input:not([disabled]),select:not([disabled]),textarea');
    if (first) first.focus();
  }

  /* ---------------- VMI 协议附件（私有存储 / 演示本地文件） ---------------- */
  var ATTACH_EXT = ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'png', 'jpg', 'jpeg', 'zip'];
  function saveBlob(blob, filename) {
    var a = document.createElement('a');
    a.href = URL.createObjectURL(blob); a.download = filename || 'VMI协议附件'; a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1500);
  }
  function validateAttachment(file) {
    if (!file) return '请选择要上传的协议文件';
    var ext = (file.name.split('.').pop() || '').toLowerCase();
    if (ATTACH_EXT.indexOf(ext) < 0) return '仅支持 PDF、Word、Excel、图片或 ZIP 文件';
    var limit = MODE === 'demo' ? 2 * 1024 * 1024 : 10 * 1024 * 1024;
    if (file.size > limit) return '文件过大：' + (MODE === 'demo' ? '演示模式限 2MB' : '正式版限 10MB');
    return '';
  }
  function openVmiAttachment(agreement, onDone) {
    var input = h('input', { type: 'file', accept: '.pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.zip' });
    var current = h('div', { class: 'attachment-current' }, agreement.attachment_path ? '当前附件：' + (agreement.attachment_name || '协议文件') : '当前尚未上传附件');
    var uploadBtn = h('button', { class: 'primary' }, agreement.attachment_path ? '上传并替换' : '上传附件');
    var downloadBtn = actionButton('下载当前附件', function () { downloadVmiAttachment(agreement); });
    var removeBtn = actionButton('移除附件', function () {
      if (!confirm('确认移除该协议附件？协议记录会保留。')) return;
      var payload = { id: agreement.id, attachment_path: null, attachment_name: null, attachment_size: null, attachment_type: null, attachment_uploaded_at: null };
      if (MODE === 'demo') payload.attachment_data = null;
      DS.upsert('vmi_agreements', payload).then(function () {
        if (MODE === 'live' && agreement.attachment_path) return Store.sb.storage.from('vmi-agreements').remove([agreement.attachment_path]).then(function () {});
      }).then(function () { modal.close(); if (onDone) onDone(); toast('附件已移除'); }).catch(err);
    }, 'danger');
    uploadBtn.addEventListener('click', function () {
      var file = input.files && input.files[0], problem = validateAttachment(file);
      if (problem) { toast(problem, 'err'); return; }
      uploadBtn.disabled = true;
      var oldPath = agreement.attachment_path;
      var safeName = file.name.replace(/[\\/:*?"<>|]/g, '_');
      var path = Store.me.id + '/' + agreement.id + '/' + uid('vmi') + '.' + safeName.split('.').pop().toLowerCase();
      var uploadPromise;
      if (MODE === 'demo') {
        uploadPromise = new Promise(function (resolve, reject) {
          var reader = new FileReader();
          reader.onload = function () { resolve({ path: 'demo/' + agreement.id + '/' + safeName, data: reader.result }); };
          reader.onerror = function () { reject(new Error('读取文件失败')); };
          reader.readAsDataURL(file);
        });
      } else {
        uploadPromise = Store.sb.storage.from('vmi-agreements').upload(path, file, { upsert: false, contentType: file.type || 'application/octet-stream' }).then(function (r) {
          if (r.error) throw r.error;
          return { path: path, data: null };
        });
      }
      uploadPromise.then(function (uploaded) {
        var payload = { id: agreement.id, attachment_path: uploaded.path, attachment_name: safeName, attachment_size: file.size, attachment_type: file.type || null, attachment_uploaded_at: new Date().toISOString() };
        if (MODE === 'demo') payload.attachment_data = uploaded.data;
        return DS.upsert('vmi_agreements', payload).then(function () {
          if (MODE === 'live' && oldPath && oldPath !== uploaded.path) return Store.sb.storage.from('vmi-agreements').remove([oldPath]).then(function () {});
        });
      }).then(function () { modal.close(); if (onDone) onDone(); toast('协议附件已上传'); }).catch(function (e) {
        uploadBtn.disabled = false;
        if (MODE === 'live' && path) Store.sb.storage.from('vmi-agreements').remove([path]).then(function () {});
        err(e);
      });
    });
    var buttons = [h('button', { onclick: function () { modal.close(); } }, '取消')];
    if (agreement.attachment_path) { buttons.push(downloadBtn); buttons.push(removeBtn); }
    buttons.push(uploadBtn);
    var modal = openModal(h('div', null, [
      h('h2', null, 'VMI 协议附件 · ' + agreement.id), current,
      h('p', { class: 'desc' }, '正式版保存到 Supabase 私有存储，仅当前账号可上传和下载。单个文件不超过 10MB。'),
      h('label', { class: 'field' }, [h('span', { class: 'flabel' }, '选择协议文件'), input]),
      h('div', { class: 'modal-foot' }, buttons)
    ]));
  }
  function downloadVmiAttachment(agreement) {
    var p;
    if (MODE === 'demo') {
      p = agreement.attachment_data ? fetch(agreement.attachment_data).then(function (r) { return r.blob(); }) : Promise.resolve(new Blob([
        'VMI 寄售协议（演示文件）\n协议：' + agreement.id + '\n供应商：' + supName(agreement.supplier_code) + '\nSAP计划协议号：' + (agreement.sa_number || '未填') + '\n\n此文件由演示模式生成，仅用于展示附件下载流程。'
      ], { type: 'text/plain;charset=utf-8' }));
    } else {
      p = Store.sb.storage.from('vmi-agreements').download(agreement.attachment_path).then(function (r) { if (r.error) throw r.error; return r.data; });
    }
    p.then(function (blob) { saveBlob(blob, agreement.attachment_name || agreement.id + '.txt'); toast('附件下载已开始'); }).catch(err);
  }

  function ftgExport() {
    var rows = [['Master Project ID', 'Child Plant', 'Calendar Year/Quarter', 'Status', 'SCR Savings', 'Project', 'Total Pipeline', 'Implemented Saving', 'Firm Saving', 'Potential Saving', 'Project Initiated by', 'Total Annual Spend']];
    (Store.cache.savings_periods || []).forEach(function (r) {
      var p = C.projectByCode[r.project_code] || {};
      rows.push([p.code, p.plant, r.year_quarter, p.status, p.category, p.name,
        num(r.potential || 0) + num(r.firm || 0) + num(r.implemented || 0), num(r.implemented || 0), num(r.firm || 0), num(r.potential || 0), p.owner_email, p.annual_spend]);
    });
    return rows;
  }

  /* ---------------- 看板 ---------------- */
  function sum(arr, f) { return arr.reduce(function (s, r) { return s + (num(f(r)) || 0); }, 0); }
  function kpiTable(items) {
    var t = h('table', { class: 'kpi' }, h('tbody', null, [
      h('tr', null, items.map(function (k) { return h('td', { class: 'k' }, k[0]); })),
      h('tr', null, items.map(function (k) { return h('td', { class: 'v' + (k[2] ? ' ' + k[2] : '') }, k[1]); }))
    ]));
    return h('div', { class: 'kpi-wrap' }, t);
  }
  function pageDashboard(box) {
    var projs = Store.cache.cr_projects || [], pers = Store.cache.savings_periods || [];
    var milestones = Store.cache.milestones || [], batches = Store.cache.milkrun_batches || [];
    var vmis = Store.cache.vmi_agreements || [], links = Store.cache.material_suppliers || [];
    var overdueList = milestones.filter(function (m) { return !m.actual_date && m.plan_date && String(m.plan_date).slice(0, 10) < today(); });
    var lateBatches = batches.filter(function (b) { return milkStatus(b) === '延误'; });
    var vmiWarnings = vmis.filter(function (v) { return vmiLevel(v) === '低于下限' || vmiLevel(v) === '高于上限'; });
    var noTarget = links.filter(function (l) { return linkTarget(l.id) == null; });
    var est = 0; Object.keys(C.matSavingByProject).forEach(function (k) { est += C.matSavingByProject[k]; });
    box.appendChild(h('div', { class: 'page-head' }, [h('h1', null, '看板'), h('p', { class: 'desc' }, MODE === 'demo' ? '完整示例数据，仅用于体验。金额单位：元。' : '当前账号的独立业务看板；正式版不自动载入示例数据。金额单位：元。')]));
    box.appendChild(kpiTable([
      ['项目总数', fmt.int(projs.length)], ['目标年化降本', fmt.money(sum(projs, function (p) { return p.target_saving; }))],
      ['当前预计年化降本', fmt.money(est)], ['Implemented', fmt.money(sum(pers, function (r) { return r.implemented; }))],
      ['Firm', fmt.money(sum(pers, function (r) { return r.firm; }))], ['Potential', fmt.money(sum(pers, function (r) { return r.potential; }))]
    ]));
    box.appendChild(kpiTable([
      ['逾期里程碑', fmt.int(overdueList.length), overdueList.length ? 'bad' : ''], ['延误批次', fmt.int(lateBatches.length), lateBatches.length ? 'bad' : ''],
      ['VMI 库存预警', fmt.int(vmiWarnings.length), vmiWarnings.length ? 'warn' : ''],
      ['在办项目', fmt.int(projs.filter(function (p) { return p.status !== 'Implemented' && p.status !== 'Closed' && p.status !== 'Dropped'; }).length)],
      ['未填负责人', fmt.int(projs.filter(function (p) { return !p.owner; }).length)],
      ['未填计划完成', fmt.int(projs.filter(function (p) { return !p.due_date && p.status !== 'Implemented' && p.status !== 'Closed'; }).length)]
    ]));
    if (!projs.length) {
      var startBtn = canInsert('cr_projects') ? h('button', { class: 'primary', onclick: function () { openForm('cr_projects', null, render); } }, '＋ 新建第一个 CR 项目') : null;
      box.appendChild(h('div', { class: 'empty-panel' }, [
        h('h2', null, '从第一个 CR 项目开始'),
        h('p', null, '当前账号没有业务数据。这里不会继承其他账号或演示页的数据。'),
        h('ol', { class: 'startup-steps' }, [
          h('li', null, '创建 CR 项目，填写降本类型、策略、负责人和计划日期。'),
          h('li', null, '添加物料与供应商，再建立「物料 × 供应商」关联。'),
          h('li', null, '按需要录入 Should Cost、Milkrun、VMI 与协议附件。'),
          h('li', null, '生成里程碑模板，按季度跟踪三态金额并完成财务确认。')
        ]), startBtn,
        MODE === 'live' ? h('a', { class: 'btn-link', href: 'demo.html' }, '去演示页查看完整示例') : null
      ]));
      return;
    }

    box.appendChild(h('h2', { class: 'sub' }, '项目进度（可直接编辑）'));
    var tb = h('tbody');
    var sorted = projs.slice().sort(function (a, b) { return a.code > b.code ? 1 : -1; });
    sorted.forEach(function (p) {
      var st = msStats(p.code);
      tb.appendChild(h('tr', null, [rowOps('cr_projects', p, render),
        h('td', null, h('a', { href: '#/cr_projects', onclick: function (e) { e.preventDefault(); location.hash = '#/cr_projects'; render(); } }, p.code)),
        h('td', null, p.name), h('td', null, p.category || ' '), h('td', null, p.owner || h('span', { class: 'muted' }, '未填')),
        h('td', { class: statusClass(p.status) }, p.status), h('td', null, fmt.date(p.due_date) || ' '),
        h('td', { class: 'r' }, fmt.money(p.target_saving)), h('td', { class: 'r' }, fmt.money(C.matSavingByProject[p.code] || 0)),
        h('td', { class: 'r' }, fmt.pct(msRate(p)) || ' '), h('td', { class: 'r' + (st.overdue ? ' st-bad' : '') }, String(st.overdue)),
        h('td', { class: 'health ' + statusClass(health(p)) }, health(p))
      ]));
    });
    box.appendChild(h('div', { class: 'grid-wrap' }, h('table', { class: 'grid' }, [
      h('thead', null, h('tr', null, [h('th', { class: 'ops' }, '操作')].concat(['CR编号', '项目名称', '降本类型', '负责人', '状态', '计划完成', '目标年化降本', '当前预计年化降本', '里程碑完成率', '逾期', '健康灯'].map(function (x) { return h('th', null, x); })))), tb
    ])));

    var todos = [];
    projs.forEach(function (p) {
      if (!p.owner || (!p.due_date && p.status !== 'Implemented' && p.status !== 'Closed')) todos.push({ level: '待完善', text: p.code + ' 缺少' + (!p.owner ? '负责人' : '计划完成日期'), action: function () { openForm('cr_projects', p, render); }, label: '补充' });
    });
    overdueList.forEach(function (m) {
      todos.push({ level: '逾期', text: m.project_code + ' · ' + m.name + '（计划 ' + fmt.date(m.plan_date) + '）', action: function () { quickUpdate('milestones', m, { actual_date: today() }, render, '里程碑已完成'); }, label: '完成' });
    });
    batches.forEach(function (b) {
      if (!b.actual_arrival) todos.push({ level: milkStatus(b) === '未到' ? '跟进' : '待办', text: 'Milkrun ' + b.id + ' 尚未登记到货', action: function () { quickUpdate('milkrun_batches', b, { actual_arrival: new Date().toISOString() }, render, '已登记实际到货时间'); }, label: '到货' });
    });
    lateBatches.forEach(function (b) { todos.push({ level: '延误', text: 'Milkrun ' + b.id + ' 已延误，请补充原因与成本', action: function () { openForm('milkrun_batches', b, render); }, label: '处理' }); });
    vmiWarnings.forEach(function (v) { todos.push({ level: '预警', text: 'VMI ' + v.id + ' ' + vmiLevel(v), action: function () { openForm('vmi_agreements', v, render); }, label: '调整' }); });
    noTarget.forEach(function (l) { todos.push({ level: '测算', text: l.id + ' 尚无 Should Cost', action: function () { openForm('sc_items', null, render, { link_id: l.id, version: 1 }); }, label: '+SC' }); });
    pers.forEach(function (s) {
      if (num(s.implemented) > 0 && !s.confirmed_date && Store.can('confirm')) todos.push({ level: '财务', text: s.project_code + ' ' + s.year_quarter + ' 待财务确认', action: function () { quickUpdate('savings_periods', s, { confirmed_by: Store.me.name || Store.me.email, confirmed_date: today() }, render, '财务确认已完成'); }, label: '确认' });
    });
    box.appendChild(h('h2', { class: 'sub' }, '待办与异常（' + todos.length + '）'));
    if (!todos.length) box.appendChild(h('div', { class: 'empty-panel compact' }, '暂无待办。项目责任信息、执行进度与财务确认均已完成。'));
    else {
      var todoBody = h('tbody');
      todos.slice(0, 30).forEach(function (item) {
        todoBody.appendChild(h('tr', null, [h('td', null, h('span', { class: 'todo-level' }, item.level)), h('td', { class: 'wrap' }, item.text), h('td', null, actionButton(item.label, item.action, 'good'))]));
      });
      box.appendChild(h('div', { class: 'grid-wrap' }, h('table', { class: 'grid narrow todo-table' }, [h('thead', null, h('tr', null, ['类型', '事项', '快捷处理'].map(function (x) { return h('th', null, x); }))), todoBody])));
      if (todos.length > 30) box.appendChild(h('p', { class: 'desc' }, '仅显示前 30 项，其余请进入对应模块处理。'));
    }

    box.appendChild(h('h2', { class: 'sub' }, '按降本类型汇总'));
    var cats = {}, sumT = 0, sumE = 0;
    sorted.forEach(function (p) {
      var k = p.category || '未分类'; cats[k] = cats[k] || { n: 0, target: 0, est: 0 };
      cats[k].n++; cats[k].target += num(p.target_saving) || 0; cats[k].est += C.matSavingByProject[p.code] || 0;
    });
    Object.keys(cats).forEach(function (k) { sumT += cats[k].target; sumE += cats[k].est; });
    var cb = h('tbody');
    Object.keys(cats).sort().forEach(function (k) { cb.appendChild(h('tr', null, [h('td', null, k), h('td', { class: 'r' }, String(cats[k].n)), h('td', { class: 'r' }, fmt.money(cats[k].target)), h('td', { class: 'r' }, fmt.money(cats[k].est)), h('td', { class: 'r' }, fmt.pct(sumE ? cats[k].est / sumE : null))])); });
    cb.appendChild(h('tr', { class: 'sum' }, [h('td', null, '合计'), h('td', { class: 'r' }, String(sorted.length)), h('td', { class: 'r' }, fmt.money(sumT)), h('td', { class: 'r' }, fmt.money(sumE)), h('td', { class: 'r' }, '100.0%')]));
    box.appendChild(h('div', { class: 'grid-wrap' }, h('table', { class: 'grid narrow' }, [h('thead', null, h('tr', null, ['降本类型', '项目数', '目标年化降本', '当前预计年化降本', '贡献占比'].map(function (x) { return h('th', null, x); }))), cb])));
  }

  function pageSc(box) {
    renderTablePage(box, 'sc_items');
    box.appendChild(h('h2', { class: 'sub' }, '比价区（每个关联取最新版本）'));
    var links = (Store.cache.material_suppliers || []).slice();
    var bb = h('tbody');
    links.forEach(function (l) {
      var s = C.scByLink[l.id];
      if (!s) return;
      bb.appendChild(h('tr', null, [
        h('td', null, s.sheet_id), h('td', { class: 'r' }, String(s.version)), h('td', null, matName(l.material_id)), h('td', null, supName(l.supplier_code)),
        h('td', { class: 'r' }, fmt.price(s.before)), h('td', { class: 'r' }, fmt.price(s.after)), h('td', { class: 'r' }, fmt.pct(s.before ? (s.before - s.after) / s.before : null)),
        h('td', { class: 'r' }, fmt.pct(num(l.share)))
      ]));
    });
    box.appendChild(h('div', { class: 'grid-wrap' }, h('table', { class: 'grid narrow' }, [
      h('thead', null, h('tr', null, ['测算ID', '版本', '物料', '供应商', '原报价合计', '降本后合计', '综合降幅', '份额'].map(function (x) { return h('th', null, x); }))), bb
    ])));
    box.appendChild(h('p', { class: 'desc' }, '同一物料下多行即为多家供应商并排比价；物料表的目标价 = Σ(降本后合计 × 份额) ÷ Σ份额。'));
  }

  function pageAdmin(box) {
    box.appendChild(h('div', { class: 'page-head' }, [h('h1', null, '字典与用户'), h('p', { class: 'desc' }, '仅管理员可见。用户角色：admin 系统管理员 / editor 下属填报 / finance 财务确认 / viewer 上级只读。')]));
    box.appendChild(h('h2', { class: 'sub' }, '用户'));
    renderTablePage(box, 'profiles', { noHead: true });
    box.appendChild(h('h2', { class: 'sub' }, '供应商主数据'));
    renderTablePage(box, 'suppliers', { noHead: true });
    box.appendChild(h('h2', { class: 'sub' }, '字典'));
    renderTablePage(box, 'dict_entries', { noHead: true, sort: function (a, b) { return (a.category + String(a.sort)) > (b.category + String(b.sort)) ? 1 : -1; } });
  }

  /* ---------------- 登录 ---------------- */
  function loginErr(e) {
    var m = (e && (e.message || e.description || e.msg || e.error_description)) || String(e);
    if (m.indexOf('Invalid login credentials') >= 0) return '邮箱或密码不正确';
    if (m === 'NEED_CONFIRM') return '注册成功：请到邮箱点击确认链接后再登录（或在 Supabase → Authentication → Providers → Email 关闭 Confirm email）';
    if (m === 'PROFILE_MISSING') return '用户档案不存在：请在 Supabase SQL Editor 重新执行一次建表脚本（含触发器），然后重新登录';
    if (m === 'SDK_MISSING') return '缺少 assets/supabase.js：请确认上传时包含整个 assets 文件夹';
    if (m === 'CONFIG_MISSING') return '尚未配置 Supabase：请按 guide.html 填写 supabase-config.js';
    return friendly(e);
  }
  function renderLogin(app) {
    app.innerHTML = '';
    var email = h('input', { type: 'email', placeholder: 'name@company.com' });
    var pw = h('input', { type: 'password', placeholder: '至少 6 位' });
    var name = h('input', { type: 'text', placeholder: '注册时填写' });
    var msg = h('div', { class: 'login-msg' });
    var loginBtn = h('button', { class: 'primary' }, '登录');
    var signupBtn = h('button', null, '注册');
    function run(btn, p) {
      btn.disabled = true; msg.className = 'login-msg'; msg.textContent = '处理中…';
      p.then(function () { return SupaStore.load(); }).then(render).catch(function (e) { btn.disabled = false; msg.className = 'login-msg err'; msg.textContent = loginErr(e); });
    }
    loginBtn.addEventListener('click', function () { run(loginBtn, SupaStore.signIn(email.value.trim(), pw.value)); });
    pw.addEventListener('keydown', function (e) { if (e.key === 'Enter') loginBtn.click(); });
    signupBtn.addEventListener('click', function () { run(signupBtn, SupaStore.signUp(email.value.trim(), pw.value, name.value.trim())); });
    app.appendChild(h('div', { class: 'login-wrap' }, h('div', { class: 'login-card' }, [
      h('h1', null, '降本项目管理系统'),
      h('p', { class: 'desc' }, '使用 Supabase 邮箱账号登录。每个账号拥有独立、空白的业务数据空间；第一个注册账号自动成为管理员。'),
      h('label', { class: 'field' }, [h('span', { class: 'flabel' }, '邮箱'), email]),
      h('label', { class: 'field' }, [h('span', { class: 'flabel' }, '密码'), pw]),
      h('label', { class: 'field' }, [h('span', { class: 'flabel' }, '姓名'), name]),
      msg,
      h('div', { class: 'row' }, [loginBtn, signupBtn]),
      h('div', { class: 'row links' }, [h('a', { href: 'demo.html' }, '先看演示模式（无需登录）'), h('a', { href: 'guide.html' }, '配置指南')])
    ])));
  }

  /* ---------------- 路由与框架 ---------------- */
  var NAV = [['dashboard', '看板'], ['cr_projects', '项目主表'], ['materials', '物料表'], ['material_suppliers', '物料供应商'], ['sc', 'Should Cost'], ['milkrun_batches', 'Milkrun 批次'], ['vmi_agreements', 'VMI 协议'], ['milestones', '里程碑'], ['savings_periods', '季度金额'], ['admin', '字典与用户']];
  var ROLE_LABEL = { admin: '管理员', editor: '填报', finance: '财务', viewer: '只读' };
  var renderedHash = null;
  function render() {
    var app = document.getElementById('app');
    renderedHash = location.hash;
    app.innerHTML = '';
    if (MODE === 'live' && !Store.ready) { renderLogin(app); return; }
    var hash = (location.hash.replace(/^#\/?/, '').split('?')[0]) || 'dashboard';
    var nav = Store.can('admin') ? NAV : NAV.filter(function (n) { return n[0] !== 'admin'; });
    var box = h('div', { class: 'page' });
    var topbar = h('div', { class: 'topbar' }, [
      h('div', { class: 'brand' }, '降本项目管理系统'), h('span', { class: 'version' }, 'v2.0'),
      MODE === 'demo' ? h('span', { class: 'badge-demo' }, '演示模式') : h('span', { class: 'badge-private' }, '账号独立数据'),
      h('span', { class: 'spacer' }),
      h('span', { class: 'muted' }, (Store.me.name || Store.me.email) + ' · ' + (ROLE_LABEL[Store.me.role] || Store.me.role)),
      MODE === 'demo' ? h('button', { onclick: function () { if (confirm('重置为初始演示数据？你在演示模式里的修改会丢失。')) { DemoStore.reset(); render(); toast('演示数据已重置'); } } }, '重置演示数据') : null,
      MODE === 'demo' ? h('a', { class: 'btn-link', href: 'index.html' }, '去正式版') : null,
      MODE === 'live' ? h('button', { onclick: function () { DS.signOut().then(render).catch(err); } }, '退出') : null
    ]);
    var layout = h('div', { class: 'layout' }, [
      h('aside', { class: 'side' }, [h('div', { class: 'side-title' }, '导航'), h('nav', null, nav.map(function (n) {
        return h('a', { class: 'nav-item' + (hash === n[0] ? ' active' : ''), href: '#/' + n[0], onclick: function (e) { e.preventDefault(); location.hash = '#/' + n[0]; render(); } }, n[1]);
      }))]),
      h('main', { class: 'main' }, [topbar, box])
    ]);
    app.appendChild(layout);
    if (hash === 'dashboard') pageDashboard(box);
    else if (hash === 'sc') pageSc(box);
    else if (hash === 'admin' && Store.can('admin')) pageAdmin(box);
    else if (TABLES[hash]) renderTablePage(box, hash);
    else pageDashboard(box);
    window.scrollTo(0, 0);
  }

  /* ---------------- 启动 ---------------- */
  function boot() {
    var app = document.getElementById('app');
    if (MODE === 'demo') {
      if (!window.CR_DEMO_DATA) { app.innerHTML = '<p>缺少 assets/demo-data.js</p>'; return; }
      DemoStore.init().then(function () { return DemoStore.load(); }).then(render).catch(err);
      return;
    }
    try { SupaStore.init(); } catch (e) {
      app.innerHTML = '';
      app.appendChild(h('div', { class: 'login-wrap' }, h('div', { class: 'login-card' }, [
        h('h1', null, '降本项目管理系统'),
        h('p', { class: 'desc', style: 'white-space:pre-line' }, e.message === 'SDK_MISSING' ? '页面没有加载到 assets/supabase.js。\n请确认 assets 文件夹已完整上传到网站根目录后刷新本页。' : '尚未配置 Supabase。请按配置指南完成三步（建表、填写 supabase-config.js、刷新本页）后即可登录。'),
        h('div', { class: 'row' }, [h('a', { class: 'btn-link', href: 'guide.html' }, '打开配置指南'), h('a', { class: 'btn-link', href: 'demo.html' }, '先看演示模式')])
      ])));
      return;
    }
    SupaStore.loadProfile().then(function () {
      if (!Store.me) { renderLogin(app); return null; }     // 未登录：不拉业务数据
      return SupaStore.load();
    }).then(function (loaded) { if (loaded !== null) render(); }).catch(function (e) {
      renderLogin(app);
      toast(loginErr(e), 'err');      // 表没建 / 配置错 / 网络不通：在登录卡上方直接说明原因
    });
    Store.sb.auth.onAuthStateChange(function (ev) { if (ev && ev.event === 'SIGNED_OUT') { Store.me = null; Store.ready = false; render(); } });
    window.addEventListener('hashchange', function () { if (location.hash !== renderedHash) render(); });
  }
  boot();
})();
