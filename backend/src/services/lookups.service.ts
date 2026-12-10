import { internal } from '../lib/errors'
import type { Db } from '../lib/supabase'

export async function listBranches(db: Db) {
  const { data, error } = await db.from('branches').select('id, name').order('name')
  if (error) throw internal(error, 'Gagal mengambil daftar cabang.')
  return data ?? []
}

export async function listServiceTypes(db: Db) {
  const { data, error } = await db
    .from('service_types')
    .select('id, name, description')
    .eq('is_active', true)
    .order('name')
  if (error) throw internal(error, 'Gagal mengambil jenis layanan.')
  return data ?? []
}

export async function listPegawai(db: Db) {
  const { data, error } = await db
    .from('profiles')
    .select('id, full_name')
    .eq('role', 'pegawai')
    .eq('is_active', true)
    .order('full_name')
  if (error) throw internal(error, 'Gagal mengambil daftar petugas.')
  return data ?? []
}

/**
 * Item checklist master untuk satu jenis layanan: item global (service_type_id
 * null) ditambah item khusus layanan itu. Aturan ini sama dengan yang dipakai
 * trigger penyalinan checklist pada alur cuci normal.
 */
export async function listChecklistMaster(db: Db, serviceTypeId: string) {
  const { data, error } = await db
    .from('checklist_master_items')
    .select('id, label, is_required, sort_order')
    .eq('is_active', true)
    .or(`service_type_id.is.null,service_type_id.eq.${serviceTypeId}`)
    .order('sort_order')
    .order('label')
  if (error) throw internal(error, 'Gagal mengambil daftar checklist.')
  return data ?? []
}
