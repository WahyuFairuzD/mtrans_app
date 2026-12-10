To install dependencies:
```sh
bun install
```

To run:
```sh
bun run dev
```

open http://localhost:3000

## Migrasi database

File di `migrations/` dijalankan manual di Supabase SQL Editor (tidak otomatis
saat deploy). Jalankan berurutan, setiap file aman diulang.

| File | Isi |
| --- | --- |
| `009_backdated_jobs.sql` | Fungsi `create_backdated_job` untuk fitur "Input Bus yang Terlewat". Tanpa fungsi ini endpoint `POST /jobs/backdated` membalas 500 `MIGRATION_REQUIRED`. |
| `010_backdated_checklist.sql` | Mengganti fungsi yang sama agar ikut menyalin checklist master dengan status centang dari Pengawas. Jalankan setelah 009. |
