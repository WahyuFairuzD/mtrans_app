import { requireBranch } from '../lib/access'
import { AppError, conflict, internal, notFound } from '../lib/errors'
import {
  ATTENDANCE_MAX_DISTANCE_M,
  distanceMeters,
  distanceToOffice,
  findBranchOffice,
  formatDistance,
} from '../lib/offices'
import type { Db } from '../lib/supabase'
import { todayWib } from '../lib/time'
import { ValidationError } from '../lib/validate'
import type { AuthUser } from '../types'

export type AttendanceType = 'masuk' | 'pulang' | 'sakit'

export type AttendanceInput = {
  type: AttendanceType
  /** Cabang tempat absen dicatat. Petugas dan Pengawas boleh memilih. */
  branchId?: number
  latitude: number
  longitude: number
  accuracyM: number | null
  photo: ArrayBuffer
}

export type AttendancePerson = {
  id: string
  full_name: string
  role: string
}

type AttendanceRow = {
  id: string
  user_id: string
  branch_id: number
  type: AttendanceType
  attended_at: string
  work_date: string
  latitude: number
  longitude: number
  accuracy_m: number | null
  photo_path: string
  profiles: { full_name: string; role: string } | null
  branches: { name: string } | null
}

const COLUMNS = `id, user_id, branch_id, type, attended_at, work_date, latitude, longitude, accuracy_m, photo_path,
  profiles!attendance_user_id_fkey(full_name, role), branches!attendance_branch_id_fkey(name)`

/**
 * photo_path (key R2) tidak dikirim ke klien. Foto diambil lewat GET /attendance/:id/photo.
 * distance_m = jarak titik absen ke kantor cabang (meter, dibulatkan), dihitung ulang
 * dari koordinat tersimpan sehingga data lama ikut mendapat nilainya.
 */
function toDto(row: AttendanceRow) {
  const { photo_path: _photoPath, profiles, branches, ...rest } = row
  const distance = distanceToOffice(rest.branch_id, rest.latitude, rest.longitude)
  return {
    ...rest,
    full_name: profiles?.full_name ?? '',
    role: profiles?.role ?? '',
    branch_name: branches?.name ?? '',
    distance_m: distance === null ? null : Math.round(distance),
    photo_url: `/attendance/${row.id}/photo`,
  }
}

export async function listMine(db: Db, userId: string) {
  const { data, error } = await db
    .from('attendance')
    .select(COLUMNS)
    .eq('user_id', userId)
    .eq('work_date', todayWib())
    .order('attended_at', { ascending: true })

  if (error) throw internal(error, 'Gagal mengambil absensi hari ini.')
  return ((data ?? []) as unknown as AttendanceRow[]).map(toDto)
}

/** Absensi semua pegawai pada satu tanggal kerja (WIB), opsional per cabang. */
export async function listForDate(db: Db, date: string, branchId?: number) {
  let query = db
    .from('attendance')
    .select(COLUMNS)
    .eq('work_date', date)
    .order('attended_at', { ascending: true })
  if (branchId !== undefined) query = query.eq('branch_id', branchId)

  const { data, error } = await query
  if (error) throw internal(error, 'Gagal mengambil absensi hari ini.')
  return ((data ?? []) as unknown as AttendanceRow[]).map(toDto)
}

/**
 * Daftar pegawai dan pengawas aktif untuk pemilih di aplikasi Owner.
 * Tanpa cabang: semua. Dengan cabang: pengawas cabang itu dan siapa pun
 * yang pernah absen di cabang itu (lihat fungsi SQL attendance_people).
 */
export async function listPeople(db: Db, branchId?: number) {
  const { data, error } = await db.rpc('attendance_people', {
    p_branch_id: branchId ?? null,
  })
  if (error) throw internal(error, 'Gagal mengambil daftar pegawai.')
  return (data ?? []) as AttendancePerson[]
}

/** Riwayat absensi satu orang pada rentang tanggal kerja (WIB), opsional per cabang. */
export async function listForUser(
  db: Db,
  userId: string,
  from: string,
  to: string,
  branchId?: number,
) {
  let query = db
    .from('attendance')
    .select(COLUMNS)
    .eq('user_id', userId)
    .gte('work_date', from)
    .lte('work_date', to)
    .order('attended_at', { ascending: true })
  if (branchId !== undefined) query = query.eq('branch_id', branchId)

  const { data, error } = await query
  if (error) throw internal(error, 'Gagal mengambil riwayat absensi.')
  return ((data ?? []) as unknown as AttendanceRow[]).map(toDto)
}

async function removeQuietly(bucket: R2Bucket, key: string) {
  try {
    await bucket.delete(key)
  } catch (cleanupError) {
    console.error('Gagal membersihkan foto absensi:', cleanupError)
  }
}

function assertWithinOffice(branchId: number, latitude: number, longitude: number) {
  const office = findBranchOffice(branchId)
  if (!office) {
    throw new AppError(
      500,
      'OFFICE_NOT_CONFIGURED',
      'Titik lokasi kantor cabang ini belum diatur. Hubungi administrator.',
    )
  }

  const distance = distanceMeters(latitude, longitude, office.latitude, office.longitude)
  if (distance > ATTENDANCE_MAX_DISTANCE_M) {
    throw new AppError(
      422,
      'OUT_OF_RANGE',
      `Kamu berada sekitar ${formatDistance(distance)} dari kantor ${office.name}. ` +
        `Absen dan foto harus dilakukan di kantor (maksimal ${ATTENDANCE_MAX_DISTANCE_M} m).`,
    )
  }
}

export async function submitAttendance(
  db: Db,
  bucket: R2Bucket,
  user: AuthUser,
  input: AttendanceInput,
) {
  const branchId = requireBranch(user, input.branchId)

  const { data: branch, error: branchError } = await db
    .from('branches')
    .select('id')
    .eq('id', branchId)
    .maybeSingle()
  if (branchError) throw internal(branchError, 'Gagal memvalidasi cabang.')
  if (!branch) throw new ValidationError('Cabang tidak ditemukan.')

  // Izin sakit dilaporkan dari mana saja (mis. rumah); cukup surat dokter.
  if (input.type !== 'sakit') {
    assertWithinOffice(branchId, input.latitude, input.longitude)
  }

  const key = `attendance/${user.id}/${todayWib()}/${input.type}-${crypto.randomUUID()}.jpg`

  try {
    await bucket.put(key, input.photo, {
      httpMetadata: { contentType: 'image/jpeg' },
    })
  } catch (uploadError) {
    throw internal(uploadError, 'Gagal mengunggah foto absensi.')
  }

  const { data: row, error } = await db
    .from('attendance')
    .insert({
      user_id: user.id,
      branch_id: branchId,
      type: input.type,
      latitude: input.latitude,
      longitude: input.longitude,
      accuracy_m: input.accuracyM,
      photo_path: key,
    })
    .select(COLUMNS)
    .single()

  if (error) {
    await removeQuietly(bucket, key)
    if (error.code === '23505') {
      throw conflict(`Absen ${input.type} hari ini sudah tercatat.`, 'ATTENDANCE_EXISTS')
    }
    if (error.code === 'P0001') {
      throw conflict(error.message, 'ATTENDANCE_CONFLICT')
    }
    throw internal(error, 'Gagal menyimpan absensi.')
  }

  return toDto(row as unknown as AttendanceRow)
}

/**
 * Ambil objek foto dari R2. Pemilik absensi, Owner, dan Inspector boleh melihat.
 * Akses yang ditolak dibalas "tidak ditemukan" supaya keberadaan data tidak bocor.
 */
export async function getAttendancePhoto(
  db: Db,
  bucket: R2Bucket,
  user: AuthUser,
  id: string,
) {
  const { data, error } = await db
    .from('attendance')
    .select('user_id, photo_path')
    .eq('id', id)
    .maybeSingle()

  if (error) throw internal(error, 'Gagal mengambil foto absensi.')
  if (!data) throw notFound('Absensi tidak ditemukan.')
  const canViewAll = user.role === 'owner' || user.role === 'inspector'
  if (!canViewAll && data.user_id !== user.id) {
    throw notFound('Absensi tidak ditemukan.')
  }

  const object = await bucket.get(data.photo_path as string)
  // Foto di R2 dihapus otomatis setelah 28 hari (aturan lifecycle bucket).
  if (!object) {
    throw new AppError(
      410,
      'PHOTO_EXPIRED',
      'Foto sudah dihapus karena lebih dari 28 hari.',
    )
  }
  return object
}
