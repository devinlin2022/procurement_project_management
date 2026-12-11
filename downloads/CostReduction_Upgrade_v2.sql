-- =====================================================================
-- 降本项目管理系统  v1.x → v2.0 升级脚本
-- 只用于已经执行过 v1.x 建表脚本的项目；全新项目请用完整建表脚本。
--
-- 本脚本会：
--   1. 先把 9 张业务表现有内容备份到 public.v1_business_backup（仅首次执行时）。
--   2. 删除系统预置的 12 个示例项目 CR-001～CR-012、示例 VMI/Milkrun 与 SUP-001～005。
--      不会按名称模糊删除其他编号的数据。
--   3. 将保留的既有业务数据归属最早的管理员（无管理员时归属最早注册用户）。
--   4. 改为每个账号独立的数据空间，并建立私有 VMI 附件桶。
--
-- 备份表只供 SQL Editor / 数据库管理员恢复使用，网页账号无权读取。
-- 请整份执行。成功后 Results 显示「升级完成 v2.0」。
-- =====================================================================

begin;

-- 补建已有账号档案，确保迁移有明确的归属账号。
insert into public.profiles (id, email, name, role)
select u.id, u.email, coalesce(u.raw_user_meta_data ->> 'name', split_part(u.email, '@', 1)),
  case when u.rn = 1 and not exists (select 1 from public.profiles where role = 'admin') then 'admin' else 'viewer' end
from (select id, email, raw_user_meta_data, row_number() over (order by created_at, id) rn from auth.users) u
where not exists (select 1 from public.profiles p where p.id = u.id)
order by u.rn on conflict (id) do nothing;

-- 一次性完整备份原业务数据；重复执行不会重复插入。
create table if not exists public.v1_business_backup (
  id bigint generated always as identity primary key,
  table_name text not null,
  row_data jsonb not null,
  archived_at timestamptz not null default now()
);
alter table public.v1_business_backup enable row level security;
revoke all on public.v1_business_backup from anon, authenticated;
revoke all on sequence public.v1_business_backup_id_seq from anon, authenticated;
do $$
declare t text;
begin
  if not exists (select 1 from public.v1_business_backup) then
    foreach t in array array['cr_projects','materials','suppliers','material_suppliers','sc_items','milestones','savings_periods','milkrun_batches','vmi_agreements'] loop
      execute format('insert into public.v1_business_backup (table_name,row_data) select %L,row_to_json(x) from public.%I x', t, t);
    end loop;
  end if;
end $$;

-- 精确移除系统示例编号；其他编号保留。
delete from public.milkrun_batches where id in
  ('CR-011-R1-20261201-A','CR-011-R1-20261203-A','CR-011-R1-20261205-A','CR-011-R1-20261208-A',
   'CR-011-R1-20261210-A','CR-011-R1-20261212-A','CR-011-R1-20261215-A','CR-011-R1-20261217-A');
delete from public.vmi_agreements where id in ('VMI-001','VMI-002');
delete from public.cr_projects where code in
  ('CR-001','CR-002','CR-003','CR-004','CR-005','CR-006','CR-007','CR-008','CR-009','CR-010','CR-011','CR-012');
delete from public.suppliers where code in ('SUP-001','SUP-002','SUP-003','SUP-004','SUP-005');

-- 增加归属与 VMI 附件元数据字段。
alter table public.cr_projects add column if not exists owner_id uuid;
alter table public.suppliers add column if not exists owner_id uuid;
alter table public.materials add column if not exists owner_id uuid;
alter table public.material_suppliers add column if not exists owner_id uuid;
alter table public.sc_items add column if not exists owner_id uuid;
alter table public.milestones add column if not exists owner_id uuid;
alter table public.savings_periods add column if not exists owner_id uuid;
alter table public.milkrun_batches add column if not exists owner_id uuid;
alter table public.vmi_agreements add column if not exists owner_id uuid;
alter table public.vmi_agreements add column if not exists attachment_path text;
alter table public.vmi_agreements add column if not exists attachment_name text;
alter table public.vmi_agreements add column if not exists attachment_size bigint;
alter table public.vmi_agreements add column if not exists attachment_type text;
alter table public.vmi_agreements add column if not exists attachment_uploaded_at timestamptz;

do $$
declare v_owner uuid;
begin
  select p.id into v_owner from public.profiles p
    order by case when p.role = 'admin' then 0 else 1 end, p.created_at, p.id limit 1;
  if v_owner is null then raise exception '没有可归属的注册用户，请先注册一个账号再执行升级'; end if;
  update public.cr_projects set owner_id = coalesce(owner_id, v_owner);
  update public.suppliers set owner_id = coalesce(owner_id, v_owner);
  update public.materials set owner_id = coalesce(owner_id, v_owner);
  update public.material_suppliers set owner_id = coalesce(owner_id, v_owner);
  update public.sc_items set owner_id = coalesce(owner_id, v_owner);
  update public.milestones set owner_id = coalesce(owner_id, v_owner);
  update public.savings_periods set owner_id = coalesce(owner_id, v_owner);
  update public.milkrun_batches set owner_id = coalesce(owner_id, v_owner);
  update public.vmi_agreements set owner_id = coalesce(owner_id, v_owner);
end $$;

alter table public.cr_projects alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.suppliers alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.materials alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.material_suppliers alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.sc_items alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.milestones alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.savings_periods alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.milkrun_batches alter column owner_id set default auth.uid(), alter column owner_id set not null;
alter table public.vmi_agreements alter column owner_id set default auth.uid(), alter column owner_id set not null;

-- 先移除外键，再把单字段主键改为 owner_id + 编号。
alter table public.materials drop constraint if exists materials_project_code_fkey;
alter table public.materials drop constraint if exists materials_project_fk;
alter table public.material_suppliers drop constraint if exists material_suppliers_material_id_fkey;
alter table public.material_suppliers drop constraint if exists material_suppliers_material_fk;
alter table public.material_suppliers drop constraint if exists material_suppliers_supplier_code_fkey;
alter table public.material_suppliers drop constraint if exists material_suppliers_supplier_fk;
alter table public.sc_items drop constraint if exists sc_items_link_id_fkey;
alter table public.sc_items drop constraint if exists sc_items_link_fk;
alter table public.milestones drop constraint if exists milestones_project_code_fkey;
alter table public.milestones drop constraint if exists milestones_project_fk;
alter table public.savings_periods drop constraint if exists savings_periods_project_code_fkey;
alter table public.savings_periods drop constraint if exists savings_periods_project_fk;
alter table public.milkrun_batches drop constraint if exists milkrun_batches_project_code_fkey;
alter table public.milkrun_batches drop constraint if exists milkrun_batches_project_fk;
alter table public.vmi_agreements drop constraint if exists vmi_agreements_project_code_fkey;
alter table public.vmi_agreements drop constraint if exists vmi_agreements_project_fk;
alter table public.vmi_agreements drop constraint if exists vmi_agreements_supplier_code_fkey;
alter table public.vmi_agreements drop constraint if exists vmi_agreements_supplier_fk;

alter table public.cr_projects drop constraint if exists cr_projects_pkey;
alter table public.suppliers drop constraint if exists suppliers_pkey;
alter table public.materials drop constraint if exists materials_pkey;
alter table public.material_suppliers drop constraint if exists material_suppliers_pkey;
alter table public.milkrun_batches drop constraint if exists milkrun_batches_pkey;
alter table public.vmi_agreements drop constraint if exists vmi_agreements_pkey;
alter table public.savings_periods drop constraint if exists savings_periods_project_code_year_quarter_key;

alter table public.cr_projects add primary key (owner_id, code);
alter table public.suppliers add primary key (owner_id, code);
alter table public.materials add primary key (owner_id, id);
alter table public.material_suppliers add primary key (owner_id, id);
alter table public.milkrun_batches add primary key (owner_id, id);
alter table public.vmi_agreements add primary key (owner_id, id);
alter table public.savings_periods add constraint savings_periods_project_code_year_quarter_key unique (owner_id, project_code, year_quarter);

alter table public.materials add constraint materials_project_fk foreign key (owner_id, project_code)
  references public.cr_projects(owner_id, code) on delete cascade;
alter table public.material_suppliers add constraint material_suppliers_material_fk foreign key (owner_id, material_id)
  references public.materials(owner_id, id) on delete cascade;
alter table public.material_suppliers add constraint material_suppliers_supplier_fk foreign key (owner_id, supplier_code)
  references public.suppliers(owner_id, code);
alter table public.sc_items add constraint sc_items_link_fk foreign key (owner_id, link_id)
  references public.material_suppliers(owner_id, id) on delete cascade;
alter table public.milestones add constraint milestones_project_fk foreign key (owner_id, project_code)
  references public.cr_projects(owner_id, code) on delete cascade;
alter table public.savings_periods add constraint savings_periods_project_fk foreign key (owner_id, project_code)
  references public.cr_projects(owner_id, code) on delete cascade;
alter table public.milkrun_batches add constraint milkrun_batches_project_fk foreign key (owner_id, project_code)
  references public.cr_projects(owner_id, code) on delete cascade;
alter table public.vmi_agreements add constraint vmi_agreements_project_fk foreign key (owner_id, project_code)
  references public.cr_projects(owner_id, code) on delete cascade;
alter table public.vmi_agreements add constraint vmi_agreements_supplier_fk foreign key (owner_id, supplier_code)
  references public.suppliers(owner_id, code);

create index if not exists idx_materials_owner_project on public.materials(owner_id, project_code);
create index if not exists idx_ms_owner_material on public.material_suppliers(owner_id, material_id);
create index if not exists idx_sc_owner_link on public.sc_items(owner_id, link_id, version);
create index if not exists idx_milestones_owner_project on public.milestones(owner_id, project_code, seq);
create index if not exists idx_savings_owner_project on public.savings_periods(owner_id, project_code, year_quarter);
create index if not exists idx_milkrun_owner_project on public.milkrun_batches(owner_id, project_code);
create index if not exists idx_vmi_owner_project on public.vmi_agreements(owner_id, project_code);

-- 函数与触发器（与完整 v2 建表脚本一致）
create or replace function public.fn_role()
returns text language sql stable security definer set search_path = ''
as $$ select coalesce((select p.role from public.profiles p where p.id = auth.uid()), ''); $$;

create or replace function public.fn_touch_updated_at()
returns trigger language plpgsql set search_path = ''
as $$ begin new.updated_at = now(); return new; end $$;

create or replace function public.fn_handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, email, name, role)
  values (new.id, new.email, coalesce(new.raw_user_meta_data ->> 'name', split_part(new.email, '@', 1)),
    case when not exists (select 1 from public.profiles where role = 'admin') then 'admin' else 'viewer' end);
  return new;
end $$;

create or replace function public.fn_profiles_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if new.id is distinct from old.id then raise exception '不允许修改用户 ID'; end if;
  if public.fn_role() <> 'admin' then
    if new.role is distinct from old.role then raise exception '只有管理员可以修改角色'; end if;
    if new.email is distinct from old.email then raise exception '只有管理员可以修改邮箱'; end if;
    if new.created_at is distinct from old.created_at then raise exception '不允许修改创建时间'; end if;
  end if;
  return new;
end $$;

create or replace function public.fn_owner_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then
    if new.owner_id is null then raise exception 'owner_id 不能为空'; end if;
    return new;
  end if;
  if auth.uid() is null then raise exception '请先登录'; end if;
  if tg_op = 'INSERT' then new.owner_id = auth.uid();
  elsif new.owner_id is distinct from old.owner_id then raise exception '不允许修改数据所属账号'; end if;
  return new;
end $$;

create or replace function public.fn_savings_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if public.fn_role() = 'editor' and (new.implemented is distinct from old.implemented
     or new.confirmed_by is distinct from old.confirmed_by or new.confirmed_date is distinct from old.confirmed_date) then
    raise exception 'Implemented 与财务确认字段仅财务或管理员可修改';
  end if;
  return new;
end $$;

create or replace function public.fn_vmi_attachment_guard()
returns trigger language plpgsql set search_path = ''
as $$
declare is_owner boolean;
begin
  select pg_catalog.pg_has_role(current_user, c.relowner, 'USAGE') into is_owner from pg_catalog.pg_class c where c.oid = tg_relid;
  if coalesce(is_owner, false) then return new; end if;
  if new.attachment_path is not null and split_part(new.attachment_path, '/', 1) <> new.owner_id::text then
    raise exception '附件路径与数据所属账号不一致';
  end if;
  return new;
end $$;

drop trigger if exists trg_on_auth_user_created on auth.users;
create trigger trg_on_auth_user_created after insert on auth.users for each row execute function public.fn_handle_new_user();
drop trigger if exists trg_profiles_guard on public.profiles;
create trigger trg_profiles_guard before update on public.profiles for each row execute function public.fn_profiles_guard();

drop trigger if exists trg_owner_cr_projects on public.cr_projects;
create trigger trg_owner_cr_projects before insert or update on public.cr_projects for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_suppliers on public.suppliers;
create trigger trg_owner_suppliers before insert or update on public.suppliers for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_materials on public.materials;
create trigger trg_owner_materials before insert or update on public.materials for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_material_suppliers on public.material_suppliers;
create trigger trg_owner_material_suppliers before insert or update on public.material_suppliers for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_sc_items on public.sc_items;
create trigger trg_owner_sc_items before insert or update on public.sc_items for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_milestones on public.milestones;
create trigger trg_owner_milestones before insert or update on public.milestones for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_savings_periods on public.savings_periods;
create trigger trg_owner_savings_periods before insert or update on public.savings_periods for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_milkrun_batches on public.milkrun_batches;
create trigger trg_owner_milkrun_batches before insert or update on public.milkrun_batches for each row execute function public.fn_owner_guard();
drop trigger if exists trg_owner_vmi_agreements on public.vmi_agreements;
create trigger trg_owner_vmi_agreements before insert or update on public.vmi_agreements for each row execute function public.fn_owner_guard();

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
create trigger trg_savings_guard before update on public.savings_periods for each row execute function public.fn_savings_guard();
drop trigger if exists trg_vmi_attachment_guard on public.vmi_agreements;
create trigger trg_vmi_attachment_guard before insert or update on public.vmi_agreements for each row execute function public.fn_vmi_attachment_guard();

-- 权限与 RLS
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

-- 私有附件桶与文件级隔离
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

-- 字典配置
insert into public.dict_entries (category, value, label, sort) values
  ('category','1.采购与商务降本','1.采购与商务降本',1), ('category','2.设计与工程降本(VA/VE)','2.设计与工程降本(VA/VE)',2),
  ('category','3.制造与工艺降本','3.制造与工艺降本',3), ('category','4.物流与库存降本','4.物流与库存降本',4), ('category','5.组织与运营降本','5.组织与运营降本',5),
  ('strategy','竞争性招标与份额重构','竞争性招标与份额重构',1), ('strategy','核价拆解与原材料联动','核价拆解与原材料联动',2),
  ('strategy','集中采购与年度阶梯返利','集中采购与年度阶梯返利',3), ('strategy','公差优化与工艺性改进(DFM)','公差优化与工艺性改进(DFM)',4),
  ('strategy','材料替代与结构一体化','材料替代与结构一体化',5), ('strategy','零部件标准化与平台通用化','零部件标准化与平台通用化',6),
  ('strategy','加工节拍与夹具效率提升','加工节拍与夹具效率提升',7), ('strategy','良率提升与废品/返工削减','良率提升与废品/返工削减',8),
  ('strategy','包装轻量化与循环周转箱','包装轻量化与循环周转箱',9), ('strategy','VMI寄售与就近本地化寻源','VMI寄售与就近本地化寻源',10),
  ('strategy','间接费用与能源精细化管控','间接费用与能源精细化管控',11),
  ('status','Potential','Potential 机会',1), ('status','Firm','Firm 已确认',2), ('status','Implemented','Implemented 已实现',3), ('status','Closed','Closed 关闭',4), ('status','Dropped','Dropped 放弃',5),
  ('role','admin','admin 系统管理员',1), ('role','editor','editor 下属填报',2), ('role','finance','finance 财务确认',3), ('role','viewer','viewer 上级只读',4),
  ('quarter','2026 Q1','2026 Q1',1), ('quarter','2026 Q2','2026 Q2',2), ('quarter','2026 Q3','2026 Q3',3), ('quarter','2026 Q4','2026 Q4',4),
  ('quarter','2027 Q1','2027 Q1',5), ('quarter','2027 Q2','2027 Q2',6), ('quarter','2027 Q3','2027 Q3',7), ('quarter','2027 Q4','2027 Q4',8),
  ('sc_item','原材料成本','原材料成本',1), ('sc_item','加工工时费','加工工时费',2), ('sc_item','表面处理费','表面处理费',3),
  ('sc_item','包装与物流配送费','包装与物流配送费',4), ('sc_item','供应商管理费与合理利润','供应商管理费与合理利润',5), ('sc_item','其他/模具工装摊销','其他/模具工装摊销',6),
  ('ms_role','独家','独家',1), ('ms_role','一家','一家',2), ('ms_role','备选','备选',3), ('ms_role','候选','候选',4),
  ('ship_mode','VMI寄售','VMI寄售',1), ('ship_mode','VMI非寄售','VMI非寄售',2), ('ship_mode','Milkrun','Milkrun',3), ('ship_mode','普通到货','普通到货',4),
  ('stock_type','寄售K','寄售K',1), ('stock_type','自有','自有',2)
on conflict (category, value) do update set label = excluded.label, sort = excluded.sort;

select '升级完成 v2.0' as 结果,
  (select count(*) from public.v1_business_backup) as 已备份旧行数,
  (select count(*) from public.cr_projects) as 保留项目数,
  (select count(*) from public.dict_entries) as 字典条目,
  (select count(*) from pg_policies where schemaname = 'public' and tablename <> 'v1_business_backup') as 数据权限策略,
  (select count(*) from pg_policies where schemaname = 'storage' and policyname like 'vmi_%_own') as 附件权限策略,
  (select count(*) from storage.buckets where id = 'vmi-agreements' and public = false) as 私有附件桶;

commit;
