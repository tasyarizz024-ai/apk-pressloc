-- Apply after the existing PRESLOC access RPCs have been installed.
-- Check-ins require a one-use QR token and an in-radius location update
-- created by the server within the previous 60 seconds.

begin;

create table if not exists public.presloc_qr_tokens (
  token uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.users(id) on delete cascade,
  issued_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  consumed_at timestamptz
);

create index if not exists presloc_qr_tokens_student_id_idx
  on public.presloc_qr_tokens (student_id);

alter table public.presloc_qr_tokens enable row level security;
revoke all on table public.presloc_qr_tokens from public, anon, authenticated;

create or replace function public.presloc_distance_meters(
  p_latitude_a double precision,
  p_longitude_a double precision,
  p_latitude_b double precision,
  p_longitude_b double precision
)
returns double precision
language sql
immutable
strict
set search_path = pg_catalog
as $$
  select 6371000.0 * 2.0 * asin(sqrt(least(1.0, greatest(0.0,
    power(sin(radians(p_latitude_b - p_latitude_a) / 2.0), 2.0)
    + cos(radians(p_latitude_a)) * cos(radians(p_latitude_b))
    * power(sin(radians(p_longitude_b - p_longitude_a) / 2.0), 2.0)
  ))))
$$;

revoke all on function public.presloc_distance_meters(
  double precision, double precision, double precision, double precision
) from public, anon, authenticated;

create or replace function public.presloc_issue_student_qr(
  p_identity text,
  p_password text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_student_id uuid;
  v_token uuid;
  v_expires_at timestamptz;
begin
  v_student_id := public.presloc_require_student(p_identity, p_password)::uuid;

  perform 1
  from public.users as u
  where u.id = v_student_id
  for update;

  delete from public.presloc_qr_tokens
  where student_id = v_student_id;

  v_token := gen_random_uuid();
  v_expires_at := clock_timestamp() + interval '3 minutes';

  insert into public.presloc_qr_tokens (
    token, student_id, expires_at
  )
  values (v_token, v_student_id, v_expires_at);

  return jsonb_build_object(
    'token', v_token,
    'expires_at', v_expires_at
  );
end;
$$;

revoke all on function public.presloc_issue_student_qr(text, text) from public;
grant execute on function public.presloc_issue_student_qr(text, text)
  to anon, authenticated;

create or replace function public.presloc_scan_qr(
  p_identity text,
  p_password text,
  p_qr_token text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  result jsonb;
begin
  perform public.presloc_require_guru(p_identity, p_password);

  select jsonb_build_object(
    'id', u.id,
    'nama', u.nama,
    'kelas', u.kelas,
    'nis_or_email', u.nis_or_email
  )
  into result
  from public.presloc_qr_tokens as q
  join public.users as u on u.id = q.student_id
  where q.token::text = btrim(p_qr_token)
    and q.expires_at > clock_timestamp()
    and q.consumed_at is null
    and u.role = 'Siswa';

  return result;
end;
$$;

revoke all on function public.presloc_scan_qr(text, text, text) from public;
grant execute on function public.presloc_scan_qr(text, text, text)
  to anon, authenticated;

create or replace function public.presloc_student_location(
  p_identity text,
  p_password text,
  p_latitude double precision,
  p_longitude double precision,
  p_distance_meters integer,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_student_id uuid;
  v_attendance_id uuid;
  v_school_latitude double precision;
  v_school_longitude double precision;
  v_school_radius integer;
  v_distance double precision;
  v_today date := (clock_timestamp() at time zone 'Asia/Jakarta')::date;
begin
  v_student_id := public.presloc_require_student(p_identity, p_password)::uuid;

  if p_latitude is null or p_longitude is null
     or p_latitude not between -90 and 90
     or p_longitude not between -180 and 180 then
    raise exception 'Koordinat lokasi tidak valid';
  end if;

  select a.id
  into v_attendance_id
  from public.attendance as a
  where a.student_id = v_student_id
    and a.tanggal = v_today
    and a.is_tracking_active
    and nullif(btrim(a.jam_pulang), '') is null
  order by a.updated_at desc nulls last, a.id desc
  limit 1
  for update;

  if v_attendance_id is null then
    if exists (
      select 1
      from public.attendance as a
      where a.student_id = v_student_id
        and a.tanggal = v_today
        and nullif(btrim(a.jam_pulang), '') is not null
    ) then
      raise exception 'Pelacakan lokasi sudah ditutup setelah presensi Pulang';
    end if;

    if not exists (
      select 1
      from public.presloc_qr_tokens as q
      where q.student_id = v_student_id
        and q.expires_at > clock_timestamp()
        and q.consumed_at is null
    ) then
      raise exception 'Terbitkan QR baru sebelum mengirim lokasi awal';
    end if;
  end if;

  select s.latitude, s.longitude, s.radius_meters
  into v_school_latitude, v_school_longitude, v_school_radius
  from public.school_settings as s
  where s.id = 1;

  if not found then
    raise exception 'Pengaturan lokasi sekolah belum tersedia';
  end if;

  v_distance := public.presloc_distance_meters(
    p_latitude,
    p_longitude,
    v_school_latitude,
    v_school_longitude
  );

  insert into public.locations (
    student_id, latitude, longitude, jarak_meter, status, updated_at
  )
  values (
    v_student_id,
    p_latitude,
    p_longitude,
    round(v_distance)::integer,
    case when v_distance <= v_school_radius then 'Aman' else 'Di Luar Area' end,
    clock_timestamp()
  )
  on conflict (student_id) do update
  set latitude = excluded.latitude,
      longitude = excluded.longitude,
      jarak_meter = excluded.jarak_meter,
      status = excluded.status,
      updated_at = excluded.updated_at;

  return jsonb_build_object(
    'ok', true,
    'jarak_meter', round(v_distance)::integer,
    'status', case when v_distance <= v_school_radius then 'Aman' else 'Di Luar Area' end
  );
end;
$$;

revoke all on function public.presloc_student_location(
  text, text, double precision, double precision, integer, text
) from public;
grant execute on function public.presloc_student_location(
  text, text, double precision, double precision, integer, text
) to anon, authenticated;

drop function if exists public.presloc_guru_action(
  text, text, text, text, text, text, text, text, text, date, jsonb, text
);
drop function if exists public.presloc_guru_action(
  text, text, text, text, text, text, text, text, text, date, jsonb
);

create function public.presloc_guru_action(
  p_identity text,
  p_password text,
  p_action text,
  p_student_id text default null,
  p_nama text default null,
  p_nis text default null,
  p_kelas text default null,
  p_mode text default null,
  p_attendance_time text default null,
  p_attendance_date date default null,
  p_rows jsonb default null,
  p_qr_token text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  row_item jsonb;
  imported_count integer := 0;
  v_student_id uuid;
  v_qr_token uuid;
  v_attendance_id uuid;
  v_attendance_date date;
  v_jam_masuk text;
  v_jam_pulang text;
  v_location_latitude double precision;
  v_location_longitude double precision;
  v_location_updated_at timestamptz;
  v_school_latitude double precision;
  v_school_longitude double precision;
  v_school_radius integer;
  v_distance double precision;
  v_attendance_time text;
begin
  perform public.presloc_require_guru(p_identity, p_password);

  if p_action = 'attendance' then
    if p_mode not in ('Masuk', 'Pulang') then
      raise exception 'Mode presensi tidak valid';
    end if;

    select u.id
    into v_student_id
    from public.users as u
    where u.id::text = p_student_id
      and u.role = 'Siswa'
    for update;

    if v_student_id is null then
      raise exception 'Siswa tidak ditemukan';
    end if;

    select q.token
    into v_qr_token
    from public.presloc_qr_tokens as q
    where q.token::text = btrim(p_qr_token)
      and q.student_id = v_student_id
      and q.expires_at > clock_timestamp()
      and q.consumed_at is null
    for update;

    if v_qr_token is null then
      raise exception 'QR kedaluwarsa, tidak valid, atau sudah digunakan';
    end if;

    v_attendance_date :=
      coalesce(p_attendance_date, (clock_timestamp() at time zone 'Asia/Jakarta')::date);
    if v_attendance_date <> (clock_timestamp() at time zone 'Asia/Jakarta')::date then
      raise exception 'Presensi hanya dapat dicatat untuk tanggal hari ini';
    end if;

    select a.id, a.jam_masuk, a.jam_pulang
    into v_attendance_id, v_jam_masuk, v_jam_pulang
    from public.attendance as a
    where a.student_id = v_student_id
      and a.tanggal = v_attendance_date
    order by a.updated_at desc nulls last, a.id desc
    limit 1
    for update;

    v_attendance_time :=
      to_char(clock_timestamp() at time zone 'Asia/Jakarta', 'HH24:MI');

    if p_mode = 'Masuk' then
      if coalesce(v_jam_masuk, '') <> '' then
        raise exception 'Siswa sudah tercatat presensi masuk hari ini';
      end if;
      if coalesce(v_jam_pulang, '') <> '' then
        raise exception 'Presensi pulang sudah tercatat hari ini';
      end if;

      select
        l.latitude,
        l.longitude,
        l.updated_at,
        s.latitude,
        s.longitude,
        s.radius_meters
      into
        v_location_latitude,
        v_location_longitude,
        v_location_updated_at,
        v_school_latitude,
        v_school_longitude,
        v_school_radius
      from public.locations as l
      cross join public.school_settings as s
      where l.student_id = v_student_id
        and s.id = 1;

      if not found then
        raise exception 'Lokasi siswa belum tersedia; pastikan GPS aktif dan coba lagi';
      end if;
      if v_location_updated_at < clock_timestamp() - interval '60 seconds'
         or v_location_updated_at > clock_timestamp() + interval '10 seconds' then
        raise exception 'Lokasi siswa kedaluwarsa; minta siswa memperbarui GPS lalu coba lagi';
      end if;

      v_distance := public.presloc_distance_meters(
        v_location_latitude,
        v_location_longitude,
        v_school_latitude,
        v_school_longitude
      );
      if v_distance > v_school_radius then
        raise exception 'Presensi Masuk ditolak: siswa berada di luar radius sekolah';
      end if;

      if v_attendance_id is null then
        insert into public.attendance (
          student_id, tanggal, jam_masuk, jam_pulang,
          is_tracking_active, updated_at
        )
        values (
          v_student_id, v_attendance_date, v_attendance_time, null,
          true, clock_timestamp()
        );
      else
        update public.attendance
        set jam_masuk = v_attendance_time,
            is_tracking_active = true,
            updated_at = clock_timestamp()
        where id = v_attendance_id;
      end if;
    else
      if v_attendance_id is null or coalesce(v_jam_masuk, '') = '' then
        raise exception 'Presensi Masuk belum tercatat untuk hari ini';
      end if;
      if coalesce(v_jam_pulang, '') <> '' then
        raise exception 'Presensi Pulang sudah tercatat hari ini';
      end if;

      update public.attendance
      set jam_pulang = v_attendance_time,
          is_tracking_active = false,
          updated_at = clock_timestamp()
      where id = v_attendance_id;

      delete from public.locations
      where student_id = v_student_id;
    end if;

    update public.presloc_qr_tokens
    set consumed_at = clock_timestamp()
    where token = v_qr_token;

    return jsonb_build_object(
      'ok', true,
      'tanggal', v_attendance_date,
      'waktu', v_attendance_time
    );
  elsif p_action = 'student_create' then
    insert into public.users (nama, nis_or_email, password, role, kelas)
    values (btrim(p_nama), btrim(p_nis), '123456', 'Siswa',
            coalesce(nullif(btrim(p_kelas), ''), 'Umum'));
    return jsonb_build_object('ok', true);
  elsif p_action = 'student_update' then
    update public.users
    set nama = btrim(p_nama),
        nis_or_email = btrim(p_nis),
        kelas = coalesce(nullif(btrim(p_kelas), ''), 'Umum')
    where id::text = p_student_id and role = 'Siswa';
    if not found then
      raise exception 'Siswa tidak ditemukan';
    end if;
    return jsonb_build_object('ok', true);
  elsif p_action = 'student_delete' then
    delete from public.users where id::text = p_student_id and role = 'Siswa';
    if not found then
      raise exception 'Siswa tidak ditemukan';
    end if;
    return jsonb_build_object('ok', true);
  elsif p_action = 'student_import' then
    if jsonb_typeof(p_rows) <> 'array' then
      raise exception 'Format data import tidak valid';
    end if;
    for row_item in select value from jsonb_array_elements(p_rows)
    loop
      if nullif(btrim(row_item->>'nama'), '') is not null
        and nullif(btrim(row_item->>'nis'), '') is not null then
        insert into public.users (nama, nis_or_email, password, role, kelas)
        values (
          btrim(row_item->>'nama'),
          btrim(row_item->>'nis'),
          '123456',
          'Siswa',
          coalesce(nullif(btrim(row_item->>'kelas'), ''), 'Umum')
        )
        on conflict (nis_or_email) do update
        set nama = excluded.nama, kelas = excluded.kelas
        where public.users.role = 'Siswa';
        imported_count := imported_count + 1;
      end if;
    end loop;
    return jsonb_build_object('ok', true, 'imported', imported_count);
  end if;

  raise exception 'Aksi Guru BK tidak dikenal';
end;
$$;

revoke all on function public.presloc_guru_action(
  text, text, text, text, text, text, text, text, text, date, jsonb, text
) from public;
grant execute on function public.presloc_guru_action(
  text, text, text, text, text, text, text, text, text, date, jsonb, text
) to anon, authenticated;

notify pgrst, 'reload schema';

commit;
