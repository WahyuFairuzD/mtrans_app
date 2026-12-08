-- 009_backdated_jobs.sql
-- Fitur "Input Bus yang Terlewat": Pengawas mencatat bus yang lupa diinput
-- pada tanggal lampau, langsung sebagai pekerjaan yang sudah keluar, supaya
-- ikut tertagih di invoice periode tersebut.
--
-- Kenapa perlu fungsi khusus:
--   1. Trigger insert pada wash_jobs selalu memaksa status 'terdaftar'.
--   2. Trigger transisi status menolak lompatan terdaftar -> unit_keluar
--      ("Transisi status tidak valid").
--   3. Alur normal butuh checklist wajib + pemeriksaan, yang tidak mungkin
--      dipalsukan untuk bus yang sudah terjadi kemarin.
-- Jadi baris ditulis normal (job_code tetap dibuat trigger), lalu status dan
-- waktunya dipaksa dalam transaksi yang sama dengan trigger dimatikan
-- sementara lewat session_replication_role.
--
-- Jalankan di Supabase SQL Editor. Aman diulang (create or replace).

create or replace function public.create_backdated_job(
  p_unit_id uuid,
  p_branch_id integer,
  p_service_type_id uuid,
  p_entered_at timestamptz,
  p_exited_at timestamptz,
  p_notes text,
  p_user_id uuid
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

  set local session_replication_role = 'origin';

  return v_id;
end;
$$;

-- Hanya backend (service role) yang boleh memanggil.
revoke all on function public.create_backdated_job(
  uuid, integer, uuid, timestamptz, timestamptz, text, uuid
) from public, anon, authenticated;

grant execute on function public.create_backdated_job(
  uuid, integer, uuid, timestamptz, timestamptz, text, uuid
) to service_role;
