-- =====================================================================
-- 降本项目管理系统  Supabase 完整建表脚本  v2.0
-- 适用于全新项目。已有 v1.x 数据时请改用 CostReduction_Upgrade_v2.sql。
-- 用法：Supabase SQL Editor → New query → 粘贴全部内容 → Run。
-- 正式版不写入任何 CR / 物料 / 供应商 / Should Cost 示例业务数据。
-- 每个账号拥有独立的业务数据空间；CR、物料、供应商编号可在不同账号复用。
-- =====================================================================

begin;

-- 1. 用户档案与全局字典
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique,
  name text,
  role text not null default 'viewer' check (role in ('admin','editor','finance','viewer')),
  created_at timestamptz not null default now()
);

create table if not exists public.dict_entries (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  value text not null,
  label text,
  sort integer default 0,
  unique (category, value)
);

-- 2. 业务表：owner_id + 业务编号共同构成身份，关系也按 owner_id 隔离
create table if not exists public.cr_projects (
  owner_id uuid not null default auth.uid(),
  code text not null,
  name text not null,
  category text,
  strategy text,
  plant text,
  dept text,
  owner text,
  owner_email text,
  start_date date,
  due_date date,
  closed_date date,
  status text not null default 'Potential' check (status in ('Potential','Firm','Implemented','Closed','Dropped')),
  annual_spend numeric(18,2) default 0,
  target_saving numeric(18,2) default 0,
  invest numeric(18,2) default 0,
  description text,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, code)
);

create table if not exists public.suppliers (
  owner_id uuid not null default auth.uid(),
  code text not null,
  name text not null,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, code)
);

create table if not exists public.materials (
  owner_id uuid not null default auth.uid(),
  id text not null,
  project_code text not null,
  material_code text,
  name text not null,
  unit text,
  annual_qty numeric(18,2) default 0,
  baseline_price numeric(18,4),
  target_price_input numeric(18,4),
  actual_price numeric(18,4),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, id),
  constraint materials_project_fk foreign key (owner_id, project_code)
    references public.cr_projects(owner_id, code) on delete cascade
);

create table if not exists public.material_suppliers (
  owner_id uuid not null default auth.uid(),
  id text not null,
  material_id text not null,
  supplier_code text not null,
  role text default '一家' check (role in ('独家','一家','备选','候选')),
  share numeric(6,4) default 1 check (share between 0 and 1),
  ship_mode text default '普通到货' check (ship_mode in ('VMI寄售','VMI非寄售','Milkrun','普通到货')),
  contract_no text,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, id),
  constraint material_suppliers_material_fk foreign key (owner_id, material_id)
    references public.materials(owner_id, id) on delete cascade,
  constraint material_suppliers_supplier_fk foreign key (owner_id, supplier_code)
    references public.suppliers(owner_id, code)
);

create table if not exists public.sc_items (
  owner_id uuid not null default auth.uid(),
  id uuid primary key default gen_random_uuid(),
  link_id text not null,
  version integer not null default 1 check (version >= 1),
  item text not null,
  logic_before text,
  cost_before numeric(18,4) default 0,
  logic_after text,
  cost_after numeric(18,4) default 0,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint sc_items_link_fk foreign key (owner_id, link_id)
    references public.material_suppliers(owner_id, id) on delete cascade
);

create table if not exists public.milestones (
  owner_id uuid not null default auth.uid(),
  id uuid primary key default gen_random_uuid(),
  project_code text not null,
  seq integer not null default 1,
  name text not null,
  owner text,
  plan_date date,
  actual_date date,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint milestones_project_fk foreign key (owner_id, project_code)
    references public.cr_projects(owner_id, code) on delete cascade
);

create table if not exists public.savings_periods (
  owner_id uuid not null default auth.uid(),
  id uuid primary key default gen_random_uuid(),
  project_code text not null,
  year_quarter text not null,
  potential numeric(18,2) default 0,
  firm numeric(18,2) default 0,
  implemented numeric(18,2) default 0,
  confirmed_by text,
  confirmed_date date,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint savings_periods_project_fk foreign key (owner_id, project_code)
    references public.cr_projects(owner_id, code) on delete cascade,
  unique (owner_id, project_code, year_quarter)
);

create table if not exists public.milkrun_batches (
  owner_id uuid not null default auth.uid(),
  id text not null,
  route_id text,
  project_code text,
  carrier text,
  plan_arrival timestamptz,
  actual_arrival timestamptz,
  stops integer,
  target_cost numeric(18,2),
  actual_cost numeric(18,2),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, id),
  constraint milkrun_batches_project_fk foreign key (owner_id, project_code)
    references public.cr_projects(owner_id, code) on delete cascade
);

create table if not exists public.vmi_agreements (
  owner_id uuid not null default auth.uid(),
  id text not null,
  project_code text,
  supplier_code text,
  material_code text,
  stock_type text default '寄售K' check (stock_type in ('寄售K','自有')),
  sa_number text,
  stock_min numeric(18,2) default 0,
  stock_max numeric(18,2) default 0,
  target_days integer,
  current_stock numeric(18,2) default 0,
  expire_date date,
  owner text,
  note text,
  attachment_path text,
  attachment_name text,
  attachment_size bigint check (attachment_size is null or attachment_size >= 0),
  attachment_type text,
  attachment_uploaded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (owner_id, id),
  constraint vmi_agreements_project_fk foreign key (owner_id, project_code)
    references public.cr_projects(owner_id, code) on delete cascade,
  constraint vmi_agreements_supplier_fk foreign key (owner_id, supplier_code)
    references public.suppliers(owner_id, code)
);

create index if not exists idx_materials_owner_project on public.materials(owner_id, project_code);
create index if not exists idx_ms_owner_material on public.material_suppliers(owner_id, material_id);
create index if not exists idx_sc_owner_link on public.sc_items(owner_id, link_id, version);
create index if not exists idx_milestones_owner_project on public.milestones(owner_id, project_code, seq);
create index if not exists idx_savings_owner_project on public.savings_periods(owner_id, project_code, year_quarter);
create index if not exists idx_milkrun_owner_project on public.milkrun_batches(owner_id, project_code);
create index if not exists idx_vmi_owner_project on public.vmi_agreements(owner_id, project_code);

-- 3. 数据库函数
create or replace function public.fn_role()
returns text language sql stable security definer set search_path = ''
as $$
  select coalesce((select p.role from public.profiles p where p.id = auth.uid()), '');
$$;

create or replace function public.fn_touch_updated_at()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end $$;

create or replace function public.fn_handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, email, name, role)
  values (new.id, new.email,
    coalesce(new.raw_user_meta_data ->> 'name', split_part(new.email, '@', 1)),
    case when not exists (select 1 from public.profiles where role = 'admin') then 'admin' else 'viewer' end);
  return new;
end $$;

create or replace function public.fn_profiles_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner
    from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if new.id is distinct from old.id then raise exception '不允许修改用户 ID'; end if;
  if public.fn_role() <> 'admin' then
    if new.role is distinct from old.role then raise exception '只有管理员可以修改角色'; end if;
    if new.email is distinct from old.email then raise exception '只有管理员可以修改邮箱'; end if;
    if new.created_at is distinct from old.created_at then raise exception '不允许修改创建时间'; end if;
  end if;
  return new;
end $$;

-- 业务归属不可伪造、不可改挂到另一个账号。SQL Editor 的表所有者可维护数据。
create or replace function public.fn_owner_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner
    from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then
    if new.owner_id is null then raise exception 'owner_id 不能为空'; end if;
    return new;
  end if;
  if auth.uid() is null then raise exception '请先登录'; end if;
  if tg_op = 'INSERT' then
    new.owner_id = auth.uid();
  elsif new.owner_id is distinct from old.owner_id then
    raise exception '不允许修改数据所属账号';
  end if;
  return new;
end $$;

-- editor 即使绕过网页直接调 API，也不能修改财务专用字段。
create or replace function public.fn_savings_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner
    from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if public.fn_role() = 'editor' then
    if new.implemented is distinct from old.implemented
       or new.confirmed_by is distinct from old.confirmed_by
       or new.confirmed_date is distinct from old.confirmed_date then
      raise exception 'Implemented 与财务确认字段仅财务或管理员可修改';
    end if;
  end if;
  return new;
end $$;

create or replace function public.fn_vmi_attachment_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner
    from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if new.attachment_path is not null
     and split_part(new.attachment_path, '/', 1) <> new.owner_id::text then
    raise exception '附件路径与数据所属账号不一致';
  end if;
  return new;
end $$;

-- 4. 触发器
drop trigger if exists trg_on_auth_user_created on auth.users;
create trigger trg_on_auth_user_created after insert on auth.users
for each row execute function public.fn_handle_new_user();

drop trigger if exists trg_profiles_guard on public.profiles;
create trigger trg_profiles_guard before update on public.profiles
for each row execute function public.fn_profiles_guard();

drop trigger if exists trg_owner_cr_projects on public.cr_projects;
create trigger trg_owner_cr_projects before insert or update on public.cr_projects
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_suppliers on public.suppliers;
create trigger trg_owner_suppliers before insert or update on public.suppliers
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_materials on public.materials;
create trigger trg_owner_materials before insert or update on public.materials
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_material_suppliers on public.material_suppliers;
create trigger trg_owner_material_suppliers before insert or update on public.material_suppliers
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_sc_items on public.sc_items;
create trigger trg_owner_sc_items before insert or update on public.sc_items
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_milestones on public.milestones;
create trigger trg_owner_milestones before insert or update on public.milestones
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_savings_periods on public.savings_periods;
create trigger trg_owner_savings_periods before insert or update on public.savings_periods
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_milkrun_batches on public.milkrun_batches;
create trigger trg_owner_milkrun_batches before insert or update on public.milkrun_batches
for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_vmi_agreements on public.vmi_agreements;
create trigger trg_owner_vmi_agreements before insert or update on public.vmi_agreements
for each row execute function public.fn_owner_guard();

drop trigger if exists trg_touch_cr_projects on public.cr_projects;
create trigger trg_touch_cr_projects before update on public.cr_projects for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_suppliers on public.suppliers;
create trigger trg_touch_suppliers before update on public.suppliers for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_materials on public.materials;
create trigger trg_touch_materials before update on public.materials for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_material_suppliers on public.material_suppliers;
create trigger trg_touch_material_suppliers before update on public.material_suppliers for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_sc_items on public.sc_items;
create trigger trg_touch_sc_items before update on public.sc_items for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_milestones on public.milestones;
create trigger trg_touch_milestones before update on public.milestones for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_savings_periods on public.savings_periods;
create trigger trg_touch_savings_periods before update on public.savings_periods for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_milkrun_batches on public.milkrun_batches;
create trigger trg_touch_milkrun_batches before update on public.milkrun_batches for each row execute function public.fn_touch_updated_at();
drop trigger if exists trg_touch_vmi_agreements on public.vmi_agreements;
create trigger trg_touch_vmi_agreements before update on public.vmi_agreements for each row execute function public.fn_touch_updated_at();

drop trigger if exists trg_savings_guard on public.savings_periods;
create trigger trg_savings_guard before update on public.savings_periods
for each row execute function public.fn_savings_guard();
drop trigger if exists trg_vmi_attachment_guard on public.vmi_agreements;
create trigger trg_vmi_attachment_guard before insert or update on public.vmi_agreements
for each row execute function public.fn_vmi_attachment_guard();

-- 5. 表权限与 RLS
grant usage on schema public to authenticated;
revoke all on public.profiles, public.cr_projects, public.materials, public.suppliers,
  public.material_suppliers, public.sc_items, public.milestones, public.savings_periods,
  public.milkrun_batches, public.vmi_agreements, public.dict_entries from anon;
grant select, insert, update, delete on public.profiles, public.cr_projects, public.materials, public.suppliers,
  public.material_suppliers, public.sc_items, public.milestones, public.savings_periods,
  public.milkrun_batches, public.vmi_agreements, public.dict_entries to authenticated;
grant execute on function public.fn_role() to authenticated;

alter table public.profiles enable row level security;
alter table public.cr_projects enable row level security;
alter table public.materials enable row level security;
alter table public.suppliers enable row level security;
alter table public.material_suppliers enable row level security;
alter table public.sc_items enable row level security;
alter table public.milestones enable row level security;
alter table public.savings_periods enable row level security;
alter table public.milkrun_batches enable row level security;
alter table public.vmi_agreements enable row level security;
alter table public.dict_entries enable row level security;

drop policy if exists rls_read_cr_projects on public.cr_projects;
drop policy if exists rls_insert_cr_projects on public.cr_projects;
drop policy if exists rls_update_cr_projects on public.cr_projects;
drop policy if exists rls_delete_cr_projects on public.cr_projects;
drop policy if exists rls_read_materials on public.materials;
drop policy if exists rls_insert_materials on public.materials;
drop policy if exists rls_update_materials on public.materials;
drop policy if exists rls_delete_materials on public.materials;
drop policy if exists rls_read_suppliers on public.suppliers;
drop policy if exists rls_insert_suppliers on public.suppliers;
drop policy if exists rls_update_suppliers on public.suppliers;
drop policy if exists rls_delete_suppliers on public.suppliers;
drop policy if exists rls_read_material_suppliers on public.material_suppliers;
drop policy if exists rls_insert_material_suppliers on public.material_suppliers;
drop policy if exists rls_update_material_suppliers on public.material_suppliers;
drop policy if exists rls_delete_material_suppliers on public.material_suppliers;
drop policy if exists rls_read_sc_items on public.sc_items;
drop policy if exists rls_insert_sc_items on public.sc_items;
drop policy if exists rls_update_sc_items on public.sc_items;
drop policy if exists rls_delete_sc_items on public.sc_items;
drop policy if exists rls_read_milestones on public.milestones;
drop policy if exists rls_insert_milestones on public.milestones;
drop policy if exists rls_update_milestones on public.milestones;
drop policy if exists rls_delete_milestones on public.milestones;
drop policy if exists rls_read_savings_periods on public.savings_periods;
drop policy if exists rls_insert_savings_periods on public.savings_periods;
drop policy if exists rls_update_savings_periods on public.savings_periods;
drop policy if exists rls_finance_update_savings_periods on public.savings_periods;
drop policy if exists rls_delete_savings_periods on public.savings_periods;
drop policy if exists rls_read_milkrun_batches on public.milkrun_batches;
drop policy if exists rls_insert_milkrun_batches on public.milkrun_batches;
drop policy if exists rls_update_milkrun_batches on public.milkrun_batches;
drop policy if exists rls_delete_milkrun_batches on public.milkrun_batches;
drop policy if exists rls_read_vmi_agreements on public.vmi_agreements;
drop policy if exists rls_insert_vmi_agreements on public.vmi_agreements;
drop policy if exists rls_update_vmi_agreements on public.vmi_agreements;
drop policy if exists rls_delete_vmi_agreements on public.vmi_agreements;
drop policy if exists rls_read_dict_entries on public.dict_entries;
drop policy if exists rls_insert_dict_entries on public.dict_entries;
drop policy if exists rls_update_dict_entries on public.dict_entries;
drop policy if exists rls_delete_dict_entries on public.dict_entries;
drop policy if exists rls_read_profiles on public.profiles;
drop policy if exists rls_update_profiles on public.profiles;
drop policy if exists rls_self_update_profiles on public.profiles;

create policy rls_read_cr_projects on public.cr_projects for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_cr_projects on public.cr_projects for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_cr_projects on public.cr_projects for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_cr_projects on public.cr_projects for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_materials on public.materials for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_materials on public.materials for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_materials on public.materials for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_materials on public.materials for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_suppliers on public.suppliers for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_suppliers on public.suppliers for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_suppliers on public.suppliers for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_suppliers on public.suppliers for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_material_suppliers on public.material_suppliers for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_material_suppliers on public.material_suppliers for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_material_suppliers on public.material_suppliers for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_material_suppliers on public.material_suppliers for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_sc_items on public.sc_items for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_sc_items on public.sc_items for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_sc_items on public.sc_items for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_sc_items on public.sc_items for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_milestones on public.milestones for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_milestones on public.milestones for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_milestones on public.milestones for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_milestones on public.milestones for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_savings_periods on public.savings_periods for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_savings_periods on public.savings_periods for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_savings_periods on public.savings_periods for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_finance_update_savings_periods on public.savings_periods for update to authenticated using (owner_id = auth.uid() and public.fn_role() = 'finance') with check (owner_id = auth.uid() and public.fn_role() = 'finance');
create policy rls_delete_savings_periods on public.savings_periods for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_milkrun_batches on public.milkrun_batches for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_milkrun_batches on public.milkrun_batches for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_milkrun_batches on public.milkrun_batches for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_milkrun_batches on public.milkrun_batches for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_vmi_agreements on public.vmi_agreements for select to authenticated using (owner_id = auth.uid());
create policy rls_insert_vmi_agreements on public.vmi_agreements for insert to authenticated with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_update_vmi_agreements on public.vmi_agreements for update to authenticated using (owner_id = auth.uid() and public.fn_role() in ('admin','editor')) with check (owner_id = auth.uid() and public.fn_role() in ('admin','editor'));
create policy rls_delete_vmi_agreements on public.vmi_agreements for delete to authenticated using (owner_id = auth.uid() and public.fn_role() = 'admin');

create policy rls_read_dict_entries on public.dict_entries for select to authenticated using (true);
create policy rls_insert_dict_entries on public.dict_entries for insert to authenticated with check (public.fn_role() = 'admin');
create policy rls_update_dict_entries on public.dict_entries for update to authenticated using (public.fn_role() = 'admin') with check (public.fn_role() = 'admin');
create policy rls_delete_dict_entries on public.dict_entries for delete to authenticated using (public.fn_role() = 'admin');

create policy rls_read_profiles on public.profiles for select to authenticated using (id = auth.uid() or public.fn_role() = 'admin');
create policy rls_update_profiles on public.profiles for update to authenticated using (public.fn_role() = 'admin') with check (public.fn_role() = 'admin');
create policy rls_self_update_profiles on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- 6. 私有 VMI 附件桶。文件路径首段必须是账号 UUID。
insert into storage.buckets (id, name, public) values ('vmi-agreements', 'vmi-agreements', false)
on conflict (id) do update set public = false;
drop policy if exists vmi_read_own on storage.objects;
drop policy if exists vmi_insert_own on storage.objects;
drop policy if exists vmi_update_own on storage.objects;
drop policy if exists vmi_delete_own on storage.objects;
create policy vmi_read_own on storage.objects for select to authenticated
using (bucket_id = 'vmi-agreements' and split_part(name, '/', 1) = auth.uid()::text);
create policy vmi_insert_own on storage.objects for insert to authenticated
with check (bucket_id = 'vmi-agreements' and split_part(name, '/', 1) = auth.uid()::text and public.fn_role() in ('admin','editor'));
create policy vmi_update_own on storage.objects for update to authenticated
using (bucket_id = 'vmi-agreements' and split_part(name, '/', 1) = auth.uid()::text and public.fn_role() in ('admin','editor'))
with check (bucket_id = 'vmi-agreements' and split_part(name, '/', 1) = auth.uid()::text and public.fn_role() in ('admin','editor'));
create policy vmi_delete_own on storage.objects for delete to authenticated
using (bucket_id = 'vmi-agreements' and split_part(name, '/', 1) = auth.uid()::text and public.fn_role() in ('admin','editor'));

-- 7. 全局字典（这是配置，不是示例业务数据）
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
  ('sc_item','其他/模具工装摊销','其他/模具工装摊销',6),
  ('ms_role','独家','独家',1), ('ms_role','一家','一家',2), ('ms_role','备选','备选',3), ('ms_role','候选','候选',4),
  ('ship_mode','VMI寄售','VMI寄售',1), ('ship_mode','VMI非寄售','VMI非寄售',2), ('ship_mode','Milkrun','Milkrun',3), ('ship_mode','普通到货','普通到货',4),
  ('stock_type','寄售K','寄售K',1), ('stock_type','自有','自有',2)
on conflict (category, value) do update set label = excluded.label, sort = excluded.sort;

-- 8. 已注册用户补建档案；首个账号成为 admin，其余默认 viewer。
insert into public.profiles (id, email, name, role)
select u.id, u.email, coalesce(u.raw_user_meta_data ->> 'name', split_part(u.email, '@', 1)),
  case when u.rn = 1 and not exists (select 1 from public.profiles where role = 'admin') then 'admin' else 'viewer' end
from (select id, email, raw_user_meta_data, row_number() over (order by created_at, id) rn from auth.users) u
where not exists (select 1 from public.profiles p where p.id = u.id)
order by u.rn on conflict (id) do nothing;

-- 9. 自检：正式业务数据必须为 0，字典与附件桶可用。
select '建表完成 v2.0' as 结果,
  (select count(*) from pg_tables where schemaname = 'public' and tablename in
    ('profiles','cr_projects','materials','suppliers','material_suppliers','sc_items','milestones','savings_periods','milkrun_batches','vmi_agreements','dict_entries')) as 业务表,
  (select count(*) from public.cr_projects) as 正式项目数_应为0,
  (select count(*) from public.dict_entries) as 字典条目,
  (select count(*) from pg_policies where schemaname = 'public') as 数据权限策略,
  (select count(*) from pg_policies where schemaname = 'storage' and policyname like 'vmi_%_own') as 附件权限策略,
  (select count(*) from storage.buckets where id = 'vmi-agreements' and public = false) as 私有附件桶;

commit;
