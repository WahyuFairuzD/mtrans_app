-- 008_inspector_multibranch_sick.sql
-- Perubahan absensi & peran baru Inspector.
--
-- 1. Peran baru 'inspector': hanya melihat seluruh absensi dan riwayat cuci
--    dari semua cabang. Tidak bisa absen dan tidak bisa mengubah data.
-- 2. Absensi boleh dicatat di cabang mana pun, termasuk oleh Pengawas
--    (petugas sering berpindah cabang). Absen masuk dan pulang masing-masing
--    memilih cabangnya sendiri, jadi bisa pagi di Suhat dan sore di Arjosari;
--    yang diwajibkan hanya absen masuk sudah ada sebelum absen pulang.
-- 3. Jenis absensi baru 'sakit' dengan surat dokter sebagai foto. Boleh
--    dicatat kapan saja pada hari itu (sebelum masuk maupun setelah masuk)
--    dan tidak diwajibkan absen pulang.
--
-- Jalankan di Supabase SQL Editor. Nilai enum baru tidak boleh dipakai pada
-- transaksi yang sama dengan ALTER TYPE, jadi berkas ini dibagi beberapa blok.

-- ---------------------------------------------------------------------
-- 1. Nilai enum peran
-- ---------------------------------------------------------------------
begin;
alter type public.user_role add value if not exists 'inspector';
commit;

-- ---------------------------------------------------------------------
-- 2. Jenis absensi 'sakit'
-- ---------------------------------------------------------------------
begin;

alter table public.attendance
  drop constraint if exists attendance_type_check;

alter table public.attendance
  add constraint attendance_type_check
  check (type in ('masuk', 'pulang', 'sakit'));

commit;

-- ---------------------------------------------------------------------
-- 3. Aturan absensi: cabang bebas dipilih, sakit tanpa syarat masuk
-- ---------------------------------------------------------------------
begin;

create or replace function public.attendance_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  profile_role text;
  checkin_branch smallint;
begin
  new.attended_at := now();
  new.work_date := (now() at time zone 'Asia/Jakarta')::date;

  select p.role into profile_role
  from public.profiles p
  where p.id = new.user_id and p.is_active = true;

  if profile_role is null or profile_role = 'owner' then
    raise exception 'Akun ini tidak dapat melakukan absensi' using errcode = 'P0001';
  end if;
  if profile_role not in ('pegawai', 'pengawas') then
    raise exception 'Role akun tidak diizinkan untuk absensi' using errcode = 'P0001';
  end if;

  if not exists (select 1 from public.branches b where b.id = new.branch_id) then
    raise exception 'Cabang tidak ditemukan' using errcode = 'P0001';
  end if;

  -- Sakit tidak butuh absen masuk dan tidak terikat cabang absen masuk.
  -- Absen pulang boleh di cabang berbeda: petugas bisa pagi di Suhat dan
  -- sore di Arjosari. Yang diwajibkan hanya absen masuk sudah ada.
  if new.type = 'pulang' then
    select a.branch_id into checkin_branch
    from public.attendance a
    where a.user_id = new.user_id
      and a.work_date = new.work_date
      and a.type = 'masuk';
    if checkin_branch is null then
      raise exception 'Absen masuk dulu sebelum absen pulang' using errcode = 'P0001';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists attendance_before_insert_trg on public.attendance;
create trigger attendance_before_insert_trg
before insert on public.attendance
for each row execute function public.attendance_before_insert();

commit;

-- ---------------------------------------------------------------------
-- 4. Akses baca Inspector
-- ---------------------------------------------------------------------
begin;

create or replace function public.attendance_is_inspector()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'inspector' and p.is_active = true
  );
$$;

-- Absensi: Inspector melihat semua cabang.
drop policy if exists attendance_select_inspector on public.attendance;
create policy attendance_select_inspector on public.attendance
  for select to authenticated
  using (public.attendance_is_inspector());

-- Riwayat cuci beserta turunannya: Inspector melihat semua cabang.
drop policy if exists wash_jobs_select on public.wash_jobs;
create policy wash_jobs_select on public.wash_jobs
  for select to authenticated
  using (
    current_user_role() = any (array['owner'::user_role, 'pengawas'::user_role, 'inspector'::user_role])
    or exists (
      select 1 from public.job_assignees ja
      where ja.job_id = wash_jobs.id and ja.pegawai_id = auth.uid()
    )
  );

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or current_user_role() = any (array['owner'::user_role, 'pengawas'::user_role, 'inspector'::user_role])
  );

drop policy if exists job_assignees_select on public.job_assignees;
create policy job_assignees_select on public.job_assignees
  for select to authenticated
  using (
    current_user_role() = any (array['owner'::user_role, 'pengawas'::user_role, 'inspector'::user_role])
    or pegawai_id = auth.uid()
  );

commit;
