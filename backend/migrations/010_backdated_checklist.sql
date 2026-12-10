-- 010_backdated_checklist.sql
-- Melengkapi fitur "Input Bus yang Terlewat" (migrasi 009):
--   1. Checklist item disalin dari master sesuai jenis layanan, dengan status
--      centang dari Pengawas yang mencatat susulan. Di migrasi 009 trigger
--      penyalinan checklist dimatikan (session_replication_role = 'replica')
--      sehingga job susulan tidak punya checklist sama sekali.
--   2. Duplikat kini dicek per cabang di backend; fungsi ini tidak berubah
--      soal itu.
--
-- Jalankan di Supabase SQL Editor. Aman diulang.

-- Versi lama (tanpa checklist) dibuang supaya tidak jadi overload.
drop function if exists public.create_backdated_job(
  uuid, integer, uuid, timestamptz, timestamptz, text, uuid
);

create or replace function public.create_backdated_job(
  p_unit_id uuid,
  p_branch_id integer,
  p_service_type_id uuid,
  p_entered_at timestamptz,
  p_exited_at timestamptz,
  p_notes text,
  p_user_id uuid,
  p_checklist_item_ids uuid[]
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if p_entered_at >= p_exited_at then
    raise exception 'Waktu keluar harus setelah waktu masuk.'
      using errcode = 'P0001';
  end if;

  -- Insert normal: job_code dibuat oleh trigger, status default 'terdaftar'.
  insert into public.wash_jobs (
    unit_id,
    branch_id,
    service_type_id,
    entered_at,
    initial_condition_notes,
    created_by
  )
  values (
    p_unit_id,
    p_branch_id,
    p_service_type_id,
    p_entered_at,
    p_notes,
    p_user_id
  )
  returning id into v_id;

  -- Matikan trigger (validasi transisi, log status, salin checklist) hanya
  -- untuk transaksi ini, lalu tulis status akhirnya.
  set local session_replication_role = 'replica';

  update public.wash_jobs
     set status = 'unit_keluar',
         entered_at = p_entered_at,
         exited_at = p_exited_at,
         exit_recorded_by = p_user_id,
         updated_by = p_user_id
   where id = v_id;

  -- Salin checklist seperti trigger alur normal: item global (service_type_id
  -- null) + item khusus jenis layanan ini, hanya yang aktif.
  insert into public.job_checklist_items (
    job_id,
    master_item_id,
    label,
    is_required,
    sort_order,
    is_done,
    checked_by,
    checked_at
  )
  select
    v_id,
    m.id,
    m.label,
    m.is_required,
    m.sort_order,
    m.id = any (coalesce(p_checklist_item_ids, '{}'::uuid[])),
    case when m.id = any (coalesce(p_checklist_item_ids, '{}'::uuid[]))
         then p_user_id end,
    case when m.id = any (coalesce(p_checklist_item_ids, '{}'::uuid[]))
         then now() end
  from public.checklist_master_items m
  where m.is_active
    and (m.service_type_id is null or m.service_type_id = p_service_type_id)
  order by m.sort_order, m.label;

  set local session_replication_role = 'origin';

  return v_id;
end;
$$;

-- Hanya backend (service role) yang boleh memanggil.
revoke all on function public.create_backdated_job(
  uuid, integer, uuid, timestamptz, timestamptz, text, uuid, uuid[]
) from public, anon, authenticated;

grant execute on function public.create_backdated_job(
  uuid, integer, uuid, timestamptz, timestamptz, text, uuid, uuid[]
) to service_role;
