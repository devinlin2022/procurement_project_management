-- =====================================================================
-- 降本项目管理系统  Supabase 建表脚本  v1.1
-- 用法：Supabase 控制台 → SQL Editor → 新建查询 → 粘贴本文件全部内容 → Run（只跑一次）
-- 跑完后 Results 区会显示一行「建表完成 …」，表示全部成功。
--
-- v1.1 修订（v1.0 在全新的库里第一条语句就会报错）：
--   1. 先建表、再建函数。v1.0 把 fn_role() 写在 profiles 表之前，
--      PostgreSQL 校验函数体时找不到 public.profiles，整个脚本在第一句就中止。
--   2. 权限策略全部改成一条一条的静态语句，不再用 DO 块拼 SQL 动态执行；
--      所有函数、表、字段都带 schema 前缀（public. / auth.），不依赖 search_path。
--   3. 补上显式 GRANT（不依赖 Supabase 的默认权限）。
--   4. 堵住一个提权漏洞：v1.0 里普通用户可以把自己改成 admin。
--   5. 脚本末尾自动补建用户档案（之前已注册过的账号也能登录）并给出自检结果。
-- 重复执行安全：全部使用 IF NOT EXISTS / OR REPLACE / DROP IF EXISTS。
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. 表结构
-- ---------------------------------------------------------------------

-- 用户档案（与 auth.users 一一对应）
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text unique,
  name        text,
  role        text not null default 'viewer'
              check (role in ('admin','editor','finance','viewer')),
  created_at  timestamptz not null default now()
);

-- 项目主表（CR 项目，父表）
create table if not exists public.cr_projects (
  code            text primary key,                      -- CR-001
  name            text not null,
  category        text,                                  -- 降本类型（字典 category）
  strategy        text,                                  -- 对应策略（字典 strategy）
  plant           text,                                  -- 工厂（FTG Child Plant）
  dept            text,                                  -- 责任部门
  owner           text,                                  -- 负责人（到人）
  owner_email     text,
  start_date      date,
  due_date        date,
  closed_date     date,
  status          text not null default 'Potential'
                  check (status in ('Potential','Firm','Implemented','Closed','Dropped')),
  annual_spend    numeric(18,2) default 0,               -- 年度基准支出
  target_saving   numeric(18,2) default 0,               -- 目标年化降本
  invest          numeric(18,2) default 0,               -- 一次性投入
  description     text,
  note            text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- 物料表（挂在项目下）
create table if not exists public.materials (
  id                  text primary key,                  -- CR-001-M1
  project_code        text not null references public.cr_projects(code) on delete cascade,
  material_code       text,                              -- SAP 物料号
  name                text not null,
  unit                text,
  annual_qty          numeric(18,2) default 0,
  baseline_price      numeric(18,4),                     -- 基线价
  target_price_input   numeric(18,4),                    -- 目标价（无供应商测算时手工填）
  actual_price        numeric(18,4),                     -- 实际价
  note                text,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index if not exists idx_materials_project on public.materials(project_code);

-- 供应商主数据（跨项目共享）
create table if not exists public.suppliers (
  code         text primary key,                         -- SUP-001
  name         text not null,
  note         text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- 物料 × 供应商关联（执行方式的挂载点）
create table if not exists public.material_suppliers (
  id             text primary key,                       -- CR-001-M1-S1
  material_id    text not null references public.materials(id) on delete cascade,
  supplier_code  text not null references public.suppliers(code),
  role           text default '一家'
                 check (role in ('独家','一家','备选','候选')),
  share          numeric(6,4) default 1 check (share between 0 and 1),
  ship_mode      text default '普通到货'
                 check (ship_mode in ('VMI寄售','VMI非寄售','Milkrun','普通到货')),
  contract_no    text,
  note           text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index if not exists idx_ms_material on public.material_suppliers(material_id);

-- Should Cost 测算科目行（挂在 物料×供应商 下，按版本留痕）
create table if not exists public.sc_items (
  id            uuid primary key default gen_random_uuid(),
  link_id       text not null references public.material_suppliers(id) on delete cascade,
  version       integer not null default 1 check (version >= 1),
  item          text not null,                           -- 成本科目（字典 sc_item）
  logic_before  text,
  cost_before   numeric(18,4) default 0,
  logic_after   text,
  cost_after    numeric(18,4) default 0,
  note          text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_sc_link on public.sc_items(link_id, version);

-- 里程碑（项目进度与问责）
create table if not exists public.milestones (
  id            uuid primary key default gen_random_uuid(),
  project_code  text not null references public.cr_projects(code) on delete cascade,
  seq           integer not null default 1,
  name          text not null,
  owner         text,
  plan_date     date,
  actual_date   date,
  note          text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_ms_project on public.milestones(project_code, seq);

-- 季度金额（FTG 三态桶）
create table if not exists public.savings_periods (
  id             uuid primary key default gen_random_uuid(),
  project_code   text not null references public.cr_projects(code) on delete cascade,
  year_quarter   text not null,                          -- 2026 Q4
  potential      numeric(18,2) default 0,
  firm           numeric(18,2) default 0,
  implemented    numeric(18,2) default 0,
  confirmed_by   text,
  confirmed_date date,
  note           text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (project_code, year_quarter)
);

-- Milkrun 批次（每批次到货追踪）
create table if not exists public.milkrun_batches (
  id               text primary key,                     -- 批次号 CR-011-R1-20261203-A
  route_id         text,
  project_code     text references public.cr_projects(code) on delete set null,
  carrier          text,
  plan_arrival     timestamptz,
  actual_arrival   timestamptz,
  stops            integer,
  target_cost      numeric(18,2),
  actual_cost      numeric(18,2),
  note             text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

-- VMI 协议
create table if not exists public.vmi_agreements (
  id              text primary key,                      -- VMI-001
  project_code    text references public.cr_projects(code) on delete set null,
  supplier_code   text references public.suppliers(code),
  material_code   text,
  stock_type      text default '寄售K' check (stock_type in ('寄售K','自有')),
  sa_number       text,                                  -- SAP 计划协议号
  stock_min       numeric(18,2) default 0,
  stock_max       numeric(18,2) default 0,
  target_days     integer,
  current_stock   numeric(18,2) default 0,
  expire_date     date,
  owner           text,
  note            text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- 字典（所有下拉的数据源）
create table if not exists public.dict_entries (
  id        uuid primary key default gen_random_uuid(),
  category  text not null,
  value     text not null,
  label     text,
  sort      integer default 0,
  unique (category, value)
);

-- ---------------------------------------------------------------------
-- 2. 函数
-- ---------------------------------------------------------------------

-- 2.1 当前登录用户的角色（admin / editor / finance / viewer，未登录返回空串）
--     security definer + 固定 search_path：普通用户即使读不到 profiles 也能判断角色
create or replace function public.fn_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select p.role from public.profiles p where p.id = auth.uid()), '');
$$;

-- 2.2 updated_at 自动维护
create or replace function public.fn_touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end $$;

-- 2.3 新用户自动建档：没有管理员时第一个注册的人是 admin，其余默认 viewer
create or replace function public.fn_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email, name, role)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'name', split_part(new.email, '@', 1)),
    case
      when not exists (select 1 from public.profiles where role = 'admin') then 'admin'
      else 'viewer'
    end
  );
  return new;
end $$;

-- 2.4 用户档案保护：通过网页/API 操作时，只有 admin 能改角色 / 邮箱
--     （行级安全策略管不到"改哪一列"，这里补上；表所有者如在 SQL Editor 里操作不受限制）
create or replace function public.fn_profiles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE')
    into is_owner from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then
    return new;
  end if;
  if new.id is distinct from old.id then
    raise exception '不允许修改用户 ID';
  end if;
  if public.fn_role() <> 'admin' then
    if new.role is distinct from old.role then
      raise exception '只有管理员可以修改角色';
    end if;
    if new.email is distinct from old.email then
      raise exception '只有管理员可以修改邮箱';
    end if;
    if new.created_at is distinct from old.created_at then
      raise exception '不允许修改创建时间';
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 3. 触发器
-- ---------------------------------------------------------------------
drop trigger if exists trg_touch_cr_projects      on public.cr_projects;
drop trigger if exists trg_touch_materials        on public.materials;
drop trigger if exists trg_touch_suppliers        on public.suppliers;
drop trigger if exists trg_touch_material_suppliers on public.material_suppliers;
drop trigger if exists trg_touch_sc_items         on public.sc_items;
drop trigger if exists trg_touch_milestones       on public.milestones;
drop trigger if exists trg_touch_savings_periods  on public.savings_periods;
drop trigger if exists trg_touch_milkrun_batches  on public.milkrun_batches;
drop trigger if exists trg_touch_vmi_agreements   on public.vmi_agreements;
drop trigger if exists trg_profiles_guard         on public.profiles;

create trigger trg_touch_cr_projects      before update on public.cr_projects      for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_materials        before update on public.materials        for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_suppliers        before update on public.suppliers        for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_material_suppliers before update on public.material_suppliers for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_sc_items         before update on public.sc_items         for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_milestones       before update on public.milestones       for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_savings_periods  before update on public.savings_periods  for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_milkrun_batches  before update on public.milkrun_batches  for each row execute function public.fn_touch_updated_at();
create trigger trg_touch_vmi_agreements   before update on public.vmi_agreements   for each row execute function public.fn_touch_updated_at();
create trigger trg_profiles_guard         before update on public.profiles         for each row execute function public.fn_profiles_guard();

-- 注册时自动建档（挂在 Supabase 的 auth.users 上）
drop trigger if exists trg_on_auth_user_created on auth.users;
create trigger trg_on_auth_user_created
  after insert on auth.users
  for each row execute function public.fn_handle_new_user();

-- ---------------------------------------------------------------------
-- 4. 表权限（显式声明，不依赖默认权限）
--    anon = 未登录（一律不给）；authenticated = 已登录用户（能做什么由下面的 RLS 决定）
-- ---------------------------------------------------------------------
grant usage on schema public to authenticated;
revoke all on public.profiles, public.cr_projects, public.materials, public.suppliers,
                public.material_suppliers, public.sc_items, public.milestones, public.savings_periods,
                public.milkrun_batches, public.vmi_agreements, public.dict_entries
  from anon;
grant select, insert, update, delete on public.profiles, public.cr_projects, public.materials, public.suppliers,
                public.material_suppliers, public.sc_items, public.milestones, public.savings_periods,
                public.milkrun_batches, public.vmi_agreements, public.dict_entries
  to authenticated;
grant execute on function public.fn_role() to authenticated;

-- ---------------------------------------------------------------------
-- 5. 行级安全（RLS）
--    读：所有登录用户    写：editor / admin    财务：额外可改季度金额    删除：仅 admin
-- ---------------------------------------------------------------------
alter table public.profiles          enable row level security;
alter table public.cr_projects        enable row level security;
alter table public.materials          enable row level security;
alter table public.suppliers          enable row level security;
alter table public.material_suppliers enable row level security;
alter table public.sc_items           enable row level security;
alter table public.milestones         enable row level security;
alter table public.savings_periods    enable row level security;
alter table public.milkrun_batches    enable row level security;
alter table public.vmi_agreements     enable row level security;
alter table public.dict_entries       enable row level security;

-- 5.1 清理旧策略（重复执行安全）
drop policy if exists rls_read_cr_projects        on public.cr_projects;
drop policy if exists rls_insert_cr_projects      on public.cr_projects;
drop policy if exists rls_update_cr_projects      on public.cr_projects;
drop policy if exists rls_delete_cr_projects      on public.cr_projects;
drop policy if exists rls_read_materials          on public.materials;
drop policy if exists rls_insert_materials        on public.materials;
drop policy if exists rls_update_materials        on public.materials;
drop policy if exists rls_delete_materials        on public.materials;
drop policy if exists rls_read_suppliers          on public.suppliers;
drop policy if exists rls_insert_suppliers        on public.suppliers;
drop policy if exists rls_update_suppliers        on public.suppliers;
drop policy if exists rls_delete_suppliers        on public.suppliers;
drop policy if exists rls_read_material_suppliers on public.material_suppliers;
drop policy if exists rls_insert_material_suppliers on public.material_suppliers;
drop policy if exists rls_update_material_suppliers on public.material_suppliers;
drop policy if exists rls_delete_material_suppliers on public.material_suppliers;
drop policy if exists rls_read_sc_items           on public.sc_items;
drop policy if exists rls_insert_sc_items         on public.sc_items;
drop policy if exists rls_update_sc_items         on public.sc_items;
drop policy if exists rls_delete_sc_items         on public.sc_items;
drop policy if exists rls_read_milestones         on public.milestones;
drop policy if exists rls_insert_milestones       on public.milestones;
drop policy if exists rls_update_milestones       on public.milestones;
drop policy if exists rls_delete_milestones       on public.milestones;
drop policy if exists rls_read_savings_periods    on public.savings_periods;
drop policy if exists rls_insert_savings_periods  on public.savings_periods;
drop policy if exists rls_update_savings_periods  on public.savings_periods;
drop policy if exists rls_delete_savings_periods  on public.savings_periods;
drop policy if exists rls_finance_update_savings_periods on public.savings_periods;
drop policy if exists rls_read_milkrun_batches    on public.milkrun_batches;
drop policy if exists rls_insert_milkrun_batches  on public.milkrun_batches;
drop policy if exists rls_update_milkrun_batches  on public.milkrun_batches;
drop policy if exists rls_delete_milkrun_batches  on public.milkrun_batches;
drop policy if exists rls_read_vmi_agreements     on public.vmi_agreements;
drop policy if exists rls_insert_vmi_agreements   on public.vmi_agreements;
drop policy if exists rls_update_vmi_agreements   on public.vmi_agreements;
drop policy if exists rls_delete_vmi_agreements   on public.vmi_agreements;
drop policy if exists rls_read_dict_entries       on public.dict_entries;
drop policy if exists rls_insert_dict_entries     on public.dict_entries;
drop policy if exists rls_update_dict_entries     on public.dict_entries;
drop policy if exists rls_delete_dict_entries     on public.dict_entries;
drop policy if exists rls_read_profiles           on public.profiles;
drop policy if exists rls_update_profiles         on public.profiles;
drop policy if exists rls_self_update_profiles    on public.profiles;

-- 5.2 读：所有登录用户可读全部 11 张表
create policy rls_read_cr_projects        on public.cr_projects        for select to authenticated using (true);
create policy rls_read_materials          on public.materials          for select to authenticated using (true);
create policy rls_read_suppliers          on public.suppliers          for select to authenticated using (true);
create policy rls_read_material_suppliers on public.material_suppliers for select to authenticated using (true);
create policy rls_read_sc_items           on public.sc_items           for select to authenticated using (true);
create policy rls_read_milestones         on public.milestones         for select to authenticated using (true);
create policy rls_read_savings_periods    on public.savings_periods    for select to authenticated using (true);
create policy rls_read_milkrun_batches    on public.milkrun_batches    for select to authenticated using (true);
create policy rls_read_vmi_agreements     on public.vmi_agreements     for select to authenticated using (true);
create policy rls_read_dict_entries       on public.dict_entries       for select to authenticated using (true);
create policy rls_read_profiles           on public.profiles           for select to authenticated using (true);

-- 5.3 写：editor / admin 可新增、修改；只有 admin 可删除（9 张业务表）
create policy rls_insert_cr_projects        on public.cr_projects        for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_cr_projects        on public.cr_projects        for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_cr_projects        on public.cr_projects        for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_materials          on public.materials          for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_materials          on public.materials          for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_materials          on public.materials          for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_suppliers          on public.suppliers          for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_suppliers          on public.suppliers          for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_suppliers          on public.suppliers          for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_material_suppliers on public.material_suppliers for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_material_suppliers on public.material_suppliers for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_material_suppliers on public.material_suppliers for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_sc_items           on public.sc_items           for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_sc_items           on public.sc_items           for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_sc_items           on public.sc_items           for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_milestones         on public.milestones         for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_milestones         on public.milestones         for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_milestones         on public.milestones         for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_milkrun_batches    on public.milkrun_batches    for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_milkrun_batches    on public.milkrun_batches    for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_milkrun_batches    on public.milkrun_batches    for delete to authenticated using (public.fn_role() = 'admin');
create policy rls_insert_vmi_agreements     on public.vmi_agreements     for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_vmi_agreements     on public.vmi_agreements     for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_delete_vmi_agreements     on public.vmi_agreements     for delete to authenticated using (public.fn_role() = 'admin');

-- 5.4 季度金额：editor / admin 可新增；finance 和 editor / admin 都可修改；只有 admin 可删除
create policy rls_insert_savings_periods   on public.savings_periods   for insert to authenticated with check (public.fn_role() in ('admin','editor'));
create policy rls_update_savings_periods   on public.savings_periods   for update to authenticated using (public.fn_role() in ('admin','editor')) with check (public.fn_role() in ('admin','editor'));
create policy rls_finance_update_savings_periods on public.savings_periods for update to authenticated using (public.fn_role() = 'finance') with check (public.fn_role() = 'finance');
create policy rls_delete_savings_periods   on public.savings_periods   for delete to authenticated using (public.fn_role() = 'admin');

-- 5.5 字典：仅 admin 可增、改、删
create policy rls_insert_dict_entries      on public.dict_entries      for insert to authenticated with check (public.fn_role() = 'admin');
create policy rls_update_dict_entries      on public.dict_entries      for update to authenticated using (public.fn_role() = 'admin') with check (public.fn_role() = 'admin');
create policy rls_delete_dict_entries      on public.dict_entries      for delete to authenticated using (public.fn_role() = 'admin');

-- 5.6 用户档案：admin 可改所有；本人只能改自己的（改角色/邮箱由 fn_profiles_guard 拦截）；不允许新增/删除（由注册流程维护）
create policy rls_update_profiles          on public.profiles          for update to authenticated using (public.fn_role() = 'admin') with check (public.fn_role() = 'admin');
create policy rls_self_update_profiles     on public.profiles          for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- ---------------------------------------------------------------------
-- 6. 字典种子（与前端下拉一致）
-- ---------------------------------------------------------------------
insert into public.dict_entries (category, value, label, sort) values
  ('category','1.采购与商务降本','1.采购与商务降本',1),
  ('category','2.设计与工程降本(VA/VE)','2.设计与工程降本(VA/VE)',2),
  ('category','3.制造与工艺降本','3.制造与工艺降本',3),
  ('category','4.物流与库存降本','4.物流与库存降本',4),
  ('category','5.组织与运营降本','5.组织与运营降本',5),
  ('strategy','竞争性招标与份额重构','竞争性招标与份额重构',1),
  ('strategy','核价拆解与原材料联动','核价拆解与原材料联动',2),
  ('strategy','集中采购与年度阶梯返利','集中采购与年度阶梯返利',3),
  ('strategy','公差优化与工艺性改进(DFM)','公差优化与工艺性改进(DFM)',4),
  ('strategy','材料替代与结构一体化','材料替代与结构一体化',5),
  ('strategy','零部件标准化与平台通用化','零部件标准化与平台通用化',6),
  ('strategy','加工节拍与夹具效率提升','加工节拍与夹具效率提升',7),
  ('strategy','良率提升与废品/返工削减','良率提升与废品/返工削减',8),
  ('strategy','包装轻量化与循环周转箱','包装轻量化与循环周转箱',9),
  ('strategy','VMI寄售与就近本地化寻源','VMI寄售与就近本地化寻源',10),
  ('strategy','间接费用与能源精细化管控','间接费用与能源精细化管控',11),
  ('status','Potential','Potential 机会',1),
  ('status','Firm','Firm 已确认',2),
  ('status','Implemented','Implemented 已实现',3),
  ('status','Closed','Closed 关闭',4),
  ('status','Dropped','Dropped 放弃',5),
  ('role','admin','admin 系统管理员',1),
  ('role','editor','editor 下属填报',2),
  ('role','finance','finance 财务确认',3),
  ('role','viewer','viewer 上级只读',4),
  ('quarter','2026 Q1','2026 Q1',1),
  ('quarter','2026 Q2','2026 Q2',2),
  ('quarter','2026 Q3','2026 Q3',3),
  ('quarter','2026 Q4','2026 Q4',4),
  ('quarter','2027 Q1','2027 Q1',5),
  ('quarter','2027 Q2','2027 Q2',6),
  ('quarter','2027 Q3','2027 Q3',7),
  ('quarter','2027 Q4','2027 Q4',8),
  ('sc_item','原材料成本','原材料成本',1),
  ('sc_item','加工工时费','加工工时费',2),
  ('sc_item','表面处理费','表面处理费',3),
  ('sc_item','包装与物流配送费','包装与物流配送费',4),
  ('sc_item','供应商管理费与合理利润','供应商管理费与合理利润',5),
  ('sc_item','其他/模具工装摊销','其他/模具工装摊销',6)
on conflict (category, value) do update set label = excluded.label, sort = excluded.sort;

-- ---------------------------------------------------------------------
-- 7.（可选）12 个示例项目种子：如想从空白开始，把本节两段 insert 删掉即可
-- ---------------------------------------------------------------------
insert into public.cr_projects (code, name, category, strategy, dept, status, annual_spend, target_saving, invest, description) values
  ('CR-001','6061铝合金CNC散热底座','1.采购与商务降本','竞争性招标与份额重构','采购部','Implemented',1200000,162500,5000,'引入2家华南备选机加厂竞价，拆分铝锭价联动+阶梯加工费'),
  ('CR-002','M4/M6不锈钢标准紧固件包','1.采购与商务降本','集中采购与年度阶梯返利','采购部','Implemented',520000,88000,0,'整合3个事业部全年用量，开展年度框架集采(LTA)'),
  ('CR-003','伺服电机线束总成','1.采购与商务降本','核价拆解与原材料联动','采购部','Firm',630000,75600,2000,'基于Should-Cost核价重谈连接器端子采购与人工工时费'),
  ('CR-004','传感器安装支架','2.设计与工程降本(VA/VE)','公差优化与工艺性改进(DFM)','研发部','Implemented',880000,500000,45000,'CNC整块铝铣削改为冲压折弯+局部攻牙，材质改Q235镀锌'),
  ('CR-005','设备防护罩壳体','2.设计与工程降本(VA/VE)','公差优化与工艺性改进(DFM)','研发部','Firm',1380000,252000,3000,'非装配面公差由±0.05放宽至±0.2，取消内部非可视面喷砂'),
  ('CR-006','导轨滑块垫片','2.设计与工程降本(VA/VE)','材料替代与结构一体化','研发部','Firm',420000,216000,18000,'材料由PEEK替换为高耐磨增强尼龙PA66+30%GF'),
  ('CR-007','精密轴套车削加工','3.制造与工艺降本','加工节拍与夹具效率提升','工艺部','Implemented',750000,138000,28000,'导入液压多件同步夹具，单次装夹由1件提升至4件'),
  ('CR-008','注塑结构件表面喷涂','3.制造与工艺降本','良率提升与废品/返工削减','制造部','Firm',900000,80000,12000,'优化前处理与烘烤温区参数，喷涂一次良率由90%提至97%'),
  ('CR-009','热处理淬火工序','3.制造与工艺降本','间接费用与能源精细化管控','制造部','Implemented',432000,91200,0,'调整排产计划利用夜间谷电时段集中开炉，降低单位能耗'),
  ('CR-010','大型钣金件周转包装','4.物流与库存降本','包装轻量化与循环周转箱','物流部','Implemented',270000,144000,36000,'可折叠循环围板箱替代一次性木箱+EPE珍珠棉内衬'),
  ('CR-011','华东区域零担物流整合','4.物流与库存降本','VMI寄售与就近本地化寻源','物流部','Firm',432000,115200,0,'启用牛奶取货(Milk-Run)拼车路线替代供应商单独零担发货'),
  ('CR-012','研发与办公软件许可证','5.组织与运营降本','间接费用与能源精细化管控','IT与运营部','Implemented',480000,115000,0,'回收闲置浮动License并转为按需并发授权池管理')
on conflict (code) do nothing;

insert into public.materials (id, project_code, material_code, name, unit, annual_qty, baseline_price, target_price_input, actual_price) values
  ('CR-001-M1','CR-001','MAT-0001','6061铝合金CNC散热底座','件',25000,48,null,41.5),
  ('CR-002-M1','CR-002','MAT-0002','M4/M6不锈钢标准紧固件包','套',80000,6.5,5.4,5.4),
  ('CR-003-M1','CR-003','MAT-0003','伺服电机线束总成','条',18000,35,30.8,null),
  ('CR-004-M1','CR-004','MAT-0004','传感器安装支架','件',40000,22,9.5,9.5),
  ('CR-005-M1','CR-005','MAT-0005','设备防护罩壳体','件',12000,115,94,null),
  ('CR-006-M1','CR-006','MAT-0006','导轨滑块垫片','件',30000,14,6.8,null),
  ('CR-007-M1','CR-007','MAT-0007','精密轴套车削加工件','件',60000,12.5,10.2,10.2),
  ('CR-008-M1','CR-008','MAT-0008','注塑结构件表面喷涂','件',50000,18,16.4,null),
  ('CR-009-M1','CR-009','MAT-0009','热处理淬火工序','批次',240,1800,1420,1420),
  ('CR-010-M1','CR-010','MAT-0010','大型钣金件周转包装','次',6000,45,21,21),
  ('CR-011-M1','CR-011','MAT-0011','华东区域零担物流','车次',360,1200,880,null),
  ('CR-012-M1','CR-012','MAT-0012','研发与办公软件许可证','年',1,480000,365000,365000)
on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 8. 补建用户档案：如果建表之前已经有人注册过（当时没有 profiles 表），
--    这里把他们的档案补上；没有任何管理员时，最早注册的那个人成为 admin
-- ---------------------------------------------------------------------
insert into public.profiles (id, email, name, role)
select u.id,
       u.email,
       coalesce(u.raw_user_meta_data ->> 'name', split_part(u.email, '@', 1)),
       case
         when u.rn = 1 and not exists (select 1 from public.profiles where role = 'admin') then 'admin'
         else 'viewer'
       end
from (
  select id, email, raw_user_meta_data,
         row_number() over (order by created_at, id) as rn
  from auth.users
) u
where not exists (select 1 from public.profiles p where p.id = u.id)
order by u.rn
on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 9. 自检：Run 之后 Results 区应显示一行「建表完成」
-- ---------------------------------------------------------------------
select
  '建表完成'                                              as 结果,
  (select count(*) from pg_tables where schemaname = 'public'
     and tablename in ('profiles','cr_projects','materials','suppliers','material_suppliers','sc_items',
                       'milestones','savings_periods','milkrun_batches','vmi_agreements','dict_entries')) as 业务表,
  (select count(*) from pg_policies where schemaname = 'public')                               as 权限策略,
  (select count(*) from public.cr_projects)                                                    as 示例项目,
  (select count(*) from public.dict_entries)                                                   as 字典条目,
  (select count(*) from public.profiles where role = 'admin')                                   as 管理员数,
  (select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid
     join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'auth' and c.relname = 'users' and t.tgname = 'trg_on_auth_user_created') as 注册触发器;
