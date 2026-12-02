import { Hono } from 'hono'
import { notFound, tooLarge } from '../lib/errors'
import { requireUuid } from '../lib/http'
import { ATTENDANCE_MAX_DISTANCE_M, BRANCH_OFFICES } from '../lib/offices'
import { adminClient } from '../lib/supabase'
import { todayWib } from '../lib/time'
import {
  formNumber,
  optionalBranchId,
  optionalFormNumber,
  requiredBranchId,
  requiredIsoDate,
  ValidationError,
} from '../lib/validate'
import { requireAuth, requireRole } from '../middleware/auth'
import {
  getAttendancePhoto,
  listForDate,
  listForUser,
  listMine,
  listPeople,
  submitAttendance,
  type AttendanceType,
} from '../services/attendance.service'
import type { AppEnv } from '../types'

const attendance = new Hono<AppEnv>()
attendance.use('*', requireAuth)

const MAX_PHOTO_BYTES = 1024 * 1024
const PHOTO_TOO_LARGE = 'Ukuran foto maksimal 1 MB.'

// Grid riwayat per orang di aplikasi memakai 3 bulan (maks. 92 hari).
const MAX_RANGE_DAYS = 120
const DAY_MS = 86_400_000

function isJpeg(bytes: ArrayBuffer): boolean {
  if (bytes.byteLength < 3) return false
  const head = new Uint8Array(bytes, 0, 3)
  return head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff
}

function assertRange(from: string, to: string) {
  const days = (Date.parse(to) - Date.parse(from)) / DAY_MS
  if (days < 0) {
    throw new ValidationError('Tanggal awal tidak boleh setelah tanggal akhir.')
  }
  if (days > MAX_RANGE_DAYS) {
    throw new ValidationError(`Rentang tanggal maksimal ${MAX_RANGE_DAYS} hari.`)
  }
}

attendance.get('/me/today', requireRole('pegawai', 'pengawas'), async (c) => {
  const data = await listMine(adminClient(c.env), c.get('user').id)
  return c.json({ data })
})

// Riwayat absensi milik sendiri pada rentang tanggal (?from=YYYY-MM-DD&to=YYYY-MM-DD),
// semua cabang. Dipakai grid riwayat di beranda Petugas.
attendance.get('/me/range', requireRole('pegawai', 'pengawas'), async (c) => {
  const from = requiredIsoDate(c.req.query('from'), 'Tanggal awal')
  const to = requiredIsoDate(c.req.query('to'), 'Tanggal akhir')
  assertRange(from, to)

  const data = await listForUser(adminClient(c.env), c.get('user').id, from, to)
  return c.json({ data, from, to })
})

// Titik kantor tiap cabang + batas jarak absen. Dipakai aplikasi untuk cek jarak
// sebelum membuka kamera; keputusan akhir tetap di POST /attendance.
attendance.get('/offices', requireRole('pegawai', 'pengawas'), (c) => {
  return c.json({ data: BRANCH_OFFICES, max_distance_m: ATTENDANCE_MAX_DISTANCE_M })
})

// Owner & Inspector: absensi semua pegawai pada satu tanggal (?date=YYYY-MM-DD), opsional per cabang.
attendance.get('/day', requireRole('owner', 'inspector'), async (c) => {
  const date = requiredIsoDate(c.req.query('date'), 'Tanggal')
  const branchId = optionalBranchId(c.req.query('branch_id'))
  const data = await listForDate(adminClient(c.env), date, branchId)
  return c.json({ data, date })
})

// Owner & Inspector: daftar pegawai dan pengawas aktif untuk pemilih nama, opsional per cabang.
attendance.get('/people', requireRole('owner', 'inspector'), async (c) => {
  const branchId = optionalBranchId(c.req.query('branch_id'))
  const data = await listPeople(adminClient(c.env), branchId)
  return c.json({ data })
})

// Owner & Inspector: riwayat absensi satu orang (?from=YYYY-MM-DD&to=YYYY-MM-DD), opsional per cabang.
attendance.get('/user/:id', requireRole('owner', 'inspector'), async (c) => {
  const userId = requireUuid(c.req.param('id'), () =>
    notFound('Pegawai tidak ditemukan.'),
  )
  const from = requiredIsoDate(c.req.query('from'), 'Tanggal awal')
  const to = requiredIsoDate(c.req.query('to'), 'Tanggal akhir')
  const branchId = optionalBranchId(c.req.query('branch_id'))
  assertRange(from, to)

  const data = await listForUser(adminClient(c.env), userId, from, to, branchId)
  return c.json({ data, from, to })
})

// Sama seperti /day untuk hari ini (dipertahankan agar aplikasi lama tetap jalan).
attendance.get('/today', requireRole('owner', 'inspector'), async (c) => {
  const branchId = optionalBranchId(c.req.query('branch_id'))
  const data = await listForDate(adminClient(c.env), todayWib(), branchId)
  return c.json({ data })
})

attendance.post('/', requireRole('pegawai', 'pengawas'), async (c) => {
  const user = c.get('user')

  const declaredLength = Number(c.req.header('content-length') ?? 0)
  if (declaredLength > MAX_PHOTO_BYTES + 64 * 1024) throw tooLarge(PHOTO_TOO_LARGE)

  const form = await c.req.parseBody()

  const type = form['type']
  if (type !== 'masuk' && type !== 'pulang' && type !== 'sakit') {
    throw new ValidationError('Jenis absensi harus masuk, pulang, atau sakit.')
  }

  const file = form['photo']
  if (!(file instanceof File) || file.size === 0) {
    throw new ValidationError(
      type === 'sakit'
        ? 'Foto surat dokter wajib diunggah.'
        : 'Foto absensi wajib diunggah.',
    )
  }
  if (file.size > MAX_PHOTO_BYTES) throw tooLarge(PHOTO_TOO_LARGE)
  if (file.type !== 'image/jpeg') {
    throw new ValidationError('Foto absensi harus berformat JPEG.')
  }

  const latitude = formNumber(form['latitude'], 'Koordinat latitude')
  const longitude = formNumber(form['longitude'], 'Koordinat longitude')
  if (latitude < -90 || latitude > 90) {
    throw new ValidationError('Koordinat latitude tidak valid.')
  }
  if (longitude < -180 || longitude > 180) {
    throw new ValidationError('Koordinat longitude tidak valid.')
  }
  const accuracyM = optionalFormNumber(form['accuracy_m'], 'Akurasi GPS')
  if (accuracyM !== null && accuracyM < 0) {
    throw new ValidationError('Akurasi GPS tidak valid.')
  }

  const photo = await file.arrayBuffer()
  if (!isJpeg(photo)) {
    throw new ValidationError('Foto absensi harus berformat JPEG.')
  }

  // Cabang absensi dipilih pengguna (Petugas maupun Pengawas boleh berpindah
  // cabang). Jarak ke kantor divalidasi di submitAttendance (maks. 100 m),
  // kecuali untuk izin sakit yang dilaporkan dari mana saja.
  const branchId = requiredBranchId(form['branch_id'])

  const record = await submitAttendance(adminClient(c.env), c.env.PHOTOS, user, {
    type: type as AttendanceType,
    branchId,
    latitude,
    longitude,
    accuracyM,
    photo,
  })

  return c.json(
    { message: `Absen ${type} berhasil dicatat.`, attendance: record },
    201,
  )
})

// Didaftarkan terakhir supaya tidak bentrok dengan /me/today, /me/range, /offices, /people, /user/:id dan /today.
attendance.get('/:id/photo', async (c) => {
  const id = requireUuid(c.req.param('id'), () =>
    notFound('Absensi tidak ditemukan.'),
  )
  const object = await getAttendancePhoto(
    adminClient(c.env),
    c.env.PHOTOS,
    c.get('user'),
    id,
  )

  const headers = new Headers()
  object.writeHttpMetadata(headers)
  headers.set('etag', object.httpEtag)
  headers.set('Cache-Control', 'private, max-age=3600')
  headers.set('X-Content-Type-Options', 'nosniff')

  return new Response(object.body, { headers })
})

export default attendance
