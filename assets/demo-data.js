/* 演示模式示例数据：与 Excel 模板 v1 一致（12 个 CR 项目）。
 * 供应商、CR-001-M1-S2 的测算、Milkrun 批次、VMI 协议为示例占位。 */
window.CR_DEMO_DATA = function () {
  var P = [
    ['CR-001', '6061铝合金CNC散热底座', '1.采购与商务降本', '竞争性招标与份额重构', 'CN12', '采购部', '', '', null, null, null, 'Implemented', 1200000, 162500, 5000, '引入2家华南备选机加厂竞价，拆分铝锭价联动+阶梯加工费', ''],
    ['CR-002', 'M4/M6不锈钢标准紧固件包', '1.采购与商务降本', '集中采购与年度阶梯返利', 'CN12', '采购部', '', '', null, null, null, 'Implemented', 520000, 88000, 0, '整合3个事业部全年用量，开展年度框架集采(LTA)', ''],
    ['CR-003', '伺服电机线束总成', '1.采购与商务降本', '核价拆解与原材料联动', 'CN12', '采购部', '', '', '2026-11-01', '2027-03-31', null, 'Firm', 630000, 75600, 2000, '基于Should-Cost核价重谈连接器端子采购与人工工时费', ''],
    ['CR-004', '传感器安装支架', '2.设计与工程降本(VA/VE)', '公差优化与工艺性改进(DFM)', 'CN12', '研发部', '', '', null, null, null, 'Implemented', 880000, 500000, 45000, 'CNC整块铝铣削改为冲压折弯+局部攻牙，材质改Q235镀锌', ''],
    ['CR-005', '设备防护罩壳体', '2.设计与工程降本(VA/VE)', '公差优化与工艺性改进(DFM)', 'CN12', '研发部', '', '', '2026-10-01', '2027-02-28', null, 'Firm', 1380000, 252000, 3000, '非装配面公差由±0.05放宽至±0.2，取消内部非可视面喷砂', ''],
    ['CR-006', '导轨滑块垫片', '2.设计与工程降本(VA/VE)', '材料替代与结构一体化', 'CN12', '研发部', '', '', '2026-10-01', '2027-01-31', null, 'Firm', 420000, 216000, 18000, '材料由PEEK替换为高耐磨增强尼龙PA66+30%GF', ''],
    ['CR-007', '精密轴套车削加工', '3.制造与工艺降本', '加工节拍与夹具效率提升', 'CN12', '工艺部', '', '', null, null, null, 'Implemented', 750000, 138000, 28000, '导入液压多件同步夹具，单次装夹由1件提升至4件', ''],
    ['CR-008', '注塑结构件表面喷涂', '3.制造与工艺降本', '良率提升与废品/返工削减', 'CN12', '制造部', '', '', '2026-11-15', '2027-03-15', null, 'Firm', 900000, 80000, 12000, '优化前处理与烘烤温区参数，喷涂一次良率由90%提至97%', ''],
    ['CR-009', '热处理淬火工序', '3.制造与工艺降本', '间接费用与能源精细化管控', 'CN12', '制造部', '', '', null, null, null, 'Implemented', 432000, 91200, 0, '调整排产计划利用夜间谷电时段集中开炉，降低单位能耗', ''],
    ['CR-010', '大型钣金件周转包装', '4.物流与库存降本', '包装轻量化与循环周转箱', 'CN12', '物流部', '', '', null, null, null, 'Implemented', 270000, 144000, 36000, '可折叠循环围板箱替代一次性木箱+EPE珍珠棉内衬', ''],
    ['CR-011', '华东区域零担物流整合', '4.物流与库存降本', 'VMI寄售与就近本地化寻源', 'CN12', '物流部', '', '', '2026-11-01', '2027-01-31', null, 'Firm', 432000, 115200, 0, '启用牛奶取货(Milk-Run)拼车路线替代供应商单独零担发货', 'Milkrun 在策略矩阵中无独立策略行，建议新增'],
    ['CR-012', '研发与办公软件许可证', '5.组织与运营降本', '间接费用与能源精细化管控', 'CN12', 'IT与运营部', '', '', null, null, null, 'Implemented', 480000, 115000, 0, '回收闲置浮动License并转为按需并发授权池管理', '']
  ];
  var projects = P.map(function (a) {
    return { code: a[0], name: a[1], category: a[2], strategy: a[3], plant: a[4], dept: a[5], owner: a[6], owner_email: a[7], start_date: a[8], due_date: a[9], closed_date: a[10], status: a[11], annual_spend: a[12], target_saving: a[13], invest: a[14], description: a[15], note: a[16] };
  });
  var materials = [
    ['CR-001-M1', 'CR-001', 'MAT-0001', '6061铝合金CNC散热底座', '件', 25000, 48, null, 41.5, ''],
    ['CR-002-M1', 'CR-002', 'MAT-0002', 'M4/M6不锈钢标准紧固件包', '套', 80000, 6.5, 5.4, 5.4, ''],
    ['CR-003-M1', 'CR-003', 'MAT-0003', '伺服电机线束总成', '条', 18000, 35, 30.8, null, 'Should Cost 测算表待建立'],
    ['CR-004-M1', 'CR-004', 'MAT-0004', '传感器安装支架', '件', 40000, 22, 9.5, 9.5, ''],
    ['CR-005-M1', 'CR-005', 'MAT-0005', '设备防护罩壳体', '件', 12000, 115, 94, null, ''],
    ['CR-006-M1', 'CR-006', 'MAT-0006', '导轨滑块垫片', '件', 30000, 14, 6.8, null, ''],
    ['CR-007-M1', 'CR-007', 'MAT-0007', '精密轴套车削加工件', '件', 60000, 12.5, 10.2, 10.2, ''],
    ['CR-008-M1', 'CR-008', 'MAT-0008', '注塑结构件表面喷涂', '件', 50000, 18, 16.4, null, ''],
    ['CR-009-M1', 'CR-009', 'MAT-0009', '热处理淬火工序', '批次', 240, 1800, 1420, 1420, ''],
    ['CR-010-M1', 'CR-010', 'MAT-0010', '大型钣金件周转包装', '次', 6000, 45, 21, 21, ''],
    ['CR-011-M1', 'CR-011', 'MAT-0011', '华东区域零担物流', '车次', 360, 1200, 880, null, ''],
    ['CR-012-M1', 'CR-012', 'MAT-0012', '研发与办公软件许可证', '年', 1, 480000, 365000, 365000, '']
  ].map(function (a) { return { id: a[0], project_code: a[1], material_code: a[2], name: a[3], unit: a[4], annual_qty: a[5], baseline_price: a[6], target_price_input: a[7], actual_price: a[8], note: a[9] }; });
  var suppliers = [
    ['SUP-001', '华南机加厂A（示例）', ''], ['SUP-002', '华南机加厂B（示例）', ''], ['SUP-003', '紧固件框架供应商（示例）', ''],
    ['SUP-004', '线束连接器供应商（示例）', ''], ['SUP-005', '华东零担承运商（示例）', '']
  ].map(function (a) { return { code: a[0], name: a[1], note: a[2] }; });
  var material_suppliers = [
    ['CR-001-M1-S1', 'CR-001-M1', 'SUP-001', '一家', 0.6, '普通到货', '', '现有供应商；Should Cost V1'],
    ['CR-001-M1-S2', 'CR-001-M1', 'SUP-002', '备选', 0.4, '普通到货', '', '新引入备选厂；V1 为示例数据'],
    ['CR-002-M1-S1', 'CR-002-M1', 'SUP-003', '独家', 1, 'VMI寄售', '', '框架集采，见 VMI 协议'],
    ['CR-003-M1-S1', 'CR-003-M1', 'SUP-004', '独家', 1, '普通到货', '', 'Should Cost 测算表待建立'],
    ['CR-011-M1-S1', 'CR-011-M1', 'SUP-005', '独家', 1, 'Milkrun', '', '见 Milkrun 批次']
  ].map(function (a) { return { id: a[0], material_id: a[1], supplier_code: a[2], role: a[3], share: a[4], ship_mode: a[5], contract_no: a[6], note: a[7] }; });
  var sc = [];
  function scRows(link, rows) { rows.forEach(function (r) { sc.push({ id: 'sc_' + (sc.length + 1), link_id: link, version: 1, item: r[0], logic_before: r[1], cost_before: r[2], logic_after: r[3], cost_after: r[4], note: r[5] || '' }); }); }
  scRows('CR-001-M1-S1', [
    ['原材料成本', '毛坯重0.65kg × 26.0元/kg (含切损)', 16.9, '拼板套裁优化后毛坯0.58kg × 24.5元/kg', 14.21],
    ['加工工时费', '加工18分钟 × 1.00元/分钟 (3轴机)', 18, '放宽非配合面公差，刀路优化至15.5分钟 × 0.95元', 14.73],
    ['表面处理费', '按面积与挂具装夹计费', 4.5, '批量拼挂装夹，单件表面处理费降至3.80元', 3.8],
    ['包装与物流配送费', '独立吸塑盒+纸箱+零担运输', 2.2, '改用吸塑托盘多件叠放+整车拼单配送', 1.65],
    ['供应商管理费与合理利润', '按制造成本15.4%综合费率核算', 6.4, '竞争性引入备选厂商，综合管销利润率压降至12%', 4.11],
    ['其他/模具工装摊销', '共用通用虎钳，无额外摊销', 0, '新增简易定位治具5000元(另计入一次性投入)', 0]
  ]);
  scRows('CR-001-M1-S2', [
    ['原材料成本', '示例：毛坯0.60kg × 25.2元/kg', 16.9, '示例：套裁后0.57kg × 24.8元/kg', 14.14, '示例数据，待替换为实际报价'],
    ['加工工时费', '示例：加工19分钟 × 0.95元/分钟', 18, '示例：刀路优化至16分钟 × 0.95元', 15.2],
    ['表面处理费', '示例：按面积计费', 4.5, '示例：批量拼挂装夹', 4.0],
    ['包装与物流配送费', '示例：独立吸塑盒+纸箱', 2.2, '示例：吸塑托盘多件叠放', 1.9],
    ['供应商管理费与合理利润', '示例：按制造成本15.4%', 6.4, '示例：压降至12.5%', 4.53],
    ['其他/模具工装摊销', '示例：无', 0, '示例：无', 0]
  ]);
  var milestones = [];
  ['CR-003', 'CR-005', 'CR-006', 'CR-008', 'CR-011'].forEach(function (pid) {
    ['方案确认与基线锁定', '供应商/方案落地', '试样或小批验证', '财务确认闭环'].forEach(function (nm, i) {
      milestones.push({ id: 'ms_' + pid + '_' + (i + 1), project_code: pid, seq: i + 1, name: nm, owner: '', plan_date: null, actual_date: null, note: '' });
    });
  });
  var savings_periods = projects.map(function (p, i) {
    var pot = null, firm = null, impl = null;
    if (p.status === 'Implemented') impl = p.target_saving; else if (p.status === 'Firm') firm = p.target_saving; else pot = p.target_saving;
    return { id: 'sp_' + (i + 1), project_code: p.code, year_quarter: '2026 Q4', potential: pot, firm: firm, implemented: impl, confirmed_by: null, confirmed_date: null, note: impl ? '示例：请财务确认后填写确认人与日期' : '' };
  });
  var milkrun = [];
  [[1, '2026-12-01T08:00:00', '2026-12-01T08:45:00', 912], [3, '2026-12-03T08:00:00', null, null], [5, '2026-12-05T08:00:00', null, null], [8, '2026-12-08T08:00:00', null, null],
   [10, '2026-12-10T08:00:00', null, null], [12, '2026-12-12T08:00:00', null, null], [15, '2026-12-15T08:00:00', null, null], [17, '2026-12-17T08:00:00', null, null]].forEach(function (a) {
    var d = String(a[0]).length < 2 ? '0' + a[0] : String(a[0]);
    milkrun.push({ id: 'CR-011-R1-202612' + d + '-A', route_id: 'CR-011-R1', project_code: 'CR-011', carrier: '待填', plan_arrival: a[1], actual_arrival: a[2], stops: 3, target_cost: 880, actual_cost: a[3], note: a[2] ? '示例：首批实际晚到 45 分钟' : '' });
  });
  var vmi = [
    { id: 'VMI-001', project_code: 'CR-002', supplier_code: 'SUP-003', material_code: 'MAT-0002', stock_type: '寄售K', sa_number: '', stock_min: 20000, stock_max: 60000, target_days: 15, current_stock: 35000, expire_date: '2027-12-31', owner: '', note: '示例：紧固件框架协议下寄售' },
    { id: 'VMI-002', project_code: 'CR-001', supplier_code: 'SUP-001', material_code: 'MAT-0001', stock_type: '寄售K', sa_number: '', stock_min: 3000, stock_max: 10000, target_days: 10, current_stock: 12000, expire_date: '2027-06-30', owner: '', note: '示例：当前库存高于上限' }
  ];
  var dict = [];
  function D(cat, vals) { vals.forEach(function (v, i) { dict.push({ id: 'dict_' + cat + '_' + (i + 1), category: cat, value: v, label: v, sort: i + 1 }); }); }
  D('category', ['1.采购与商务降本', '2.设计与工程降本(VA/VE)', '3.制造与工艺降本', '4.物流与库存降本', '5.组织与运营降本']);
  D('strategy', ['竞争性招标与份额重构', '核价拆解与原材料联动', '集中采购与年度阶梯返利', '公差优化与工艺性改进(DFM)', '材料替代与结构一体化', '零部件标准化与平台通用化', '加工节拍与夹具效率提升', '良率提升与废品/返工削减', '包装轻量化与循环周转箱', 'VMI寄售与就近本地化寻源', '间接费用与能源精细化管控']);
  D('status', ['Potential', 'Firm', 'Implemented', 'Closed', 'Dropped']);
  D('quarter', ['2026 Q1', '2026 Q2', '2026 Q3', '2026 Q4', '2027 Q1', '2027 Q2', '2027 Q3', '2027 Q4']);
  D('sc_item', ['原材料成本', '加工工时费', '表面处理费', '包装与物流配送费', '供应商管理费与合理利润', '其他/模具工装摊销']);
  D('role', ['admin', 'editor', 'finance', 'viewer']);
  D('ms_role', ['独家', '一家', '备选', '候选']);
  D('ship_mode', ['VMI寄售', 'VMI非寄售', 'Milkrun', '普通到货']);
  D('stock_type', ['寄售K', '自有']);
  return { cr_projects: projects, materials: materials, suppliers: suppliers, material_suppliers: material_suppliers, sc_items: sc, milestones: milestones, savings_periods: savings_periods, milkrun_batches: milkrun, vmi_agreements: vmi, dict_entries: dict, profiles: [{ id: 'demo', email: 'demo@example.com', name: '演示用户', role: 'admin' }] };
};
