import { Hono } from 'hono'
import { adminClient } from '../lib/supabase'
import { requiredUuid } from '../lib/validate'
import { requireAuth, requireRole } from '../middleware/auth'
import {
  listBranches,
  listChecklistMaster,
  listPegawai,
  listServiceTypes,
} from '../services/lookups.service'
import type { AppEnv } from '../types'

const lookups = new Hono<AppEnv>()

// Publik: dipakai Petugas memilih cabang tepat setelah login.
lookups.get('/branches', async (c) => {
  return c.json({ data: await listBranches(adminClient(c.env)) })
})

lookups.get(
  '/service-types',
  requireAuth,
  requireRole('owner', 'pengawas', 'inspector'),
  async (c) => {
    return c.json({ data: await listServiceTypes(adminClient(c.env)) })
  },
)

lookups.get(
  '/pegawai',
  requireAuth,
  requireRole('owner', 'pengawas', 'inspector'),
  async (c) => {
    return c.json({ data: await listPegawai(adminClient(c.env)) })
  },
)

// Item checklist yang harus dicentang Pengawas, mis. saat mencatat bus susulan.
lookups.get(
  '/checklists',
  requireAuth,
  requireRole('owner', 'pengawas', 'inspector'),
  async (c) => {
    const serviceTypeId = requiredUuid(c.req.query('service_type_id'), 'Jenis layanan')
    return c.json({ data: await listChecklistMaster(adminClient(c.env), serviceTypeId) })
  },
)

export default lookups
