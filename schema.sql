-- SMART VILLAGE Desa Plawangan: skema database Supabase
-- Cara pakai: Supabase > SQL Editor > New query > tempel seluruh isi file ini > Run.

-- ========== TABEL ==========
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nama text not null default '',
  nik text unique,
  role text not null default 'warga' check (role in ('warga','petugas','admin')),
  aktif boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.pengajuan (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  jenis text not null,
  keperluan text not null,
  status text not null default 'baru' check (status in ('baru','diproses','selesai','ditolak')),
  catatan text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.pengaduan (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kategori text not null,
  isi text not null,
  status text not null default 'baru' check (status in ('baru','diproses','selesai','ditolak')),
  tanggapan text,
  created_at timestamptz not null default now()
);

create table public.program (
  id bigint generated always as identity primary key,
  nama text not null,
  persen int not null default 0 check (persen between 0 and 100),
  tahun int not null default extract(year from now())::int
);

create table public.bantuan (
  id bigint generated always as identity primary key,
  nama text not null,
  nik4 text not null check (nik4 ~ '^[0-9]{4}$'),
  jenis text not null,
  diambil boolean not null default false
);

create table public.pengumuman (
  id bigint generated always as identity primary key,
  judul text not null,
  isi text not null,
  created_at timestamptz not null default now()
);

-- ========== FUNGSI PERAN ==========
create or replace function public.is_staff() returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and aktif and role in ('petugas','admin'));
$$;

create or replace function public.is_admin() returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and aktif and role = 'admin');
$$;

-- ========== PROFIL OTOMATIS SAAT DAFTAR (selalu berperan warga) ==========
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, nama, nik)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'nama', ''),
          nullif(new.raw_user_meta_data->>'nik', ''));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ========== PENGAMAN: hanya admin yang boleh ubah peran, status aktif, dan NIK ==========
create or replace function public.guard_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin()
     and (new.role <> old.role or new.aktif <> old.aktif or new.nik is distinct from old.nik) then
    raise exception 'Tidak diizinkan mengubah peran, status, atau NIK';
  end if;
  return new;
end $$;

create trigger guard_profile
  before update on public.profiles
  for each row execute function public.guard_profile();

-- ========== KEAMANAN BARIS (RLS) ==========
alter table public.profiles   enable row level security;
alter table public.pengajuan  enable row level security;
alter table public.pengaduan  enable row level security;
alter table public.program    enable row level security;
alter table public.bantuan    enable row level security;
alter table public.pengumuman enable row level security;

-- profiles
create policy "profil: lihat sendiri atau staf" on public.profiles
  for select using (id = auth.uid() or public.is_staff());
create policy "profil: ubah sendiri" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());
create policy "profil: admin ubah semua" on public.profiles
  for update using (public.is_admin()) with check (public.is_admin());

-- pengajuan
create policy "pengajuan: lihat milik sendiri atau staf" on public.pengajuan
  for select using (user_id = auth.uid() or public.is_staff());
create policy "pengajuan: warga membuat miliknya" on public.pengajuan
  for insert with check (user_id = auth.uid());
create policy "pengajuan: staf memproses" on public.pengajuan
  for update using (public.is_staff()) with check (public.is_staff());

-- pengaduan
create policy "pengaduan: lihat milik sendiri atau staf" on public.pengaduan
  for select using (user_id = auth.uid() or public.is_staff());
create policy "pengaduan: warga membuat miliknya" on public.pengaduan
  for insert with check (user_id = auth.uid());
create policy "pengaduan: staf menanggapi" on public.pengaduan
  for update using (public.is_staff()) with check (public.is_staff());

-- data publik (dapat dibaca siapa saja, termasuk pengunjung)
create policy "program: publik baca" on public.program for select using (true);
create policy "bantuan: publik baca" on public.bantuan for select using (true);
create policy "pengumuman: publik baca" on public.pengumuman for select using (true);

-- program dan pengumuman: hanya admin yang mengubah
create policy "program: admin tulis" on public.program
  for all using (public.is_admin()) with check (public.is_admin());
create policy "pengumuman: admin tulis" on public.pengumuman
  for all using (public.is_admin()) with check (public.is_admin());

-- bantuan: admin tambah dan hapus, staf menandai sudah diambil
create policy "bantuan: admin tambah" on public.bantuan
  for insert with check (public.is_admin());
create policy "bantuan: admin hapus" on public.bantuan
  for delete using (public.is_admin());
create policy "bantuan: staf ubah status" on public.bantuan
  for update using (public.is_staff()) with check (public.is_staff());

-- ========== ADMINISTRATOR PERTAMA ==========
-- Langkah: daftar dulu lewat app.html, lalu jalankan perintah di bawah
-- (ganti emailnya, hilangkan tanda -- di depan baris), lalu klik Run.
-- Jika kamu mendaftar dengan NIK, emailnya berbentuk: 16angkaNIK@nik.plawangan.id
--
-- update public.profiles set role = 'admin'
-- where id = (select id from auth.users where email = 'emailkamu@contoh.com');
