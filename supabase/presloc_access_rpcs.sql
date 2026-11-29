create or replace function public.presloc_require_guru(
  p_identity text,
  p_password text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if not exists (
    select 1
    from public.users as u
    where lower(btrim(u.nis_or_email)) = lower(btrim(p_identity))
      and u.password = p_password
      and u.role = 'Guru BK'
  ) then
    raise exception 'Akun Guru BK tidak valid';
  end if;
end;
$$;

revoke all on function public.presloc_require_guru(text, text) from public;

create or replace function public.presloc_require_student(
  p_identity text,
  p_password text
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  student_id text;
begin
  select u.id::text
  into student_id
  from public.users as u
  where lower(btrim(u.nis_or_email)) = lower(btrim(p_identity))
    and u.password = p_password
    and u.role = 'Siswa'
  limit 1;

  if student_id is null then
    raise exception 'Akun siswa tidak valid';
  end if;

  return student_id;
end;
$$;

revoke all on function public.presloc_require_student(text, text) from public;

create or replace function public.presloc_guru_data(
  p_identity text,
  p_password text,
  p_kind text,
  p_start_date date default null,
  p_end_date date default null,
  p_student_nis text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  student_rows jsonb;
  attendance_rows jsonb;
  location_rows jsonb;
  result jsonb;
begin
  perform public.presloc_require_guru(p_identity, p_password);

  if p_kind = 'locations' or p_kind = 'warnings' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', l.student_id,
      'latitude', l.latitude,
      'longitude', l.longitude,
      'jarak_meter', l.jarak_meter,
      'status', l.status,
      'updated_at', l.updated_at,
      'nama', u.nama,
      'nis_or_email', u.nis_or_email,
      'kelas', u.kelas
    ) order by u.nama), '[]'::jsonb)
    into location_rows
    from public.locations as l
    join public.users as u on u.id::text = l.student_id::text
    where u.role = 'Siswa';
    return location_rows;
  end if;

  if p_kind = 'scan_student' then
    select jsonb_build_object(
      'id', u.id,
      'nama', u.nama,
      'kelas', u.kelas,
      'nis_or_email', u.nis_or_email
    )
    into result
    from public.users as u
    where lower(btrim(u.nis_or_email)) = lower(btrim(p_student_nis))
      and u.role = 'Siswa'
    limit 1;
    return result;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', u.id,
    'nama', u.nama,
    'nis_or_email', u.nis_or_email,
    'kelas', u.kelas
  ) order by u.nama), '[]'::jsonb)
  into student_rows
  from public.users as u
  where u.role = 'Siswa';

  if p_kind = 'students' then
    return student_rows;
  end if;

  if p_kind = 'report' then
    if p_start_date is null or p_end_date is null or p_start_date > p_end_date then
      raise exception 'Rentang tanggal rekap tidak valid';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', a.student_id,
      'tanggal', a.tanggal,
      'jam_masuk', a.jam_masuk,
      'jam_pulang', a.jam_pulang,
      'is_tracking_active', a.is_tracking_active
    ) order by a.tanggal), '[]'::jsonb)
    into attendance_rows
    from public.attendance as a
    where a.tanggal between p_start_date and p_end_date;
    return jsonb_build_object(
      'students', student_rows,
      'attendance', attendance_rows
    );
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'student_id', a.student_id,
    'tanggal', a.tanggal,
    'jam_masuk', a.jam_masuk,
    'jam_pulang', a.jam_pulang,
    'is_tracking_active', a.is_tracking_active
  ) order by a.tanggal desc), '[]'::jsonb)
  into attendance_rows
  from public.attendance as a
  where (p_kind = 'dashboard' or p_kind = 'attendance_today')
    and a.tanggal = coalesce(p_start_date, current_date);

  select coalesce(jsonb_agg(jsonb_build_object(
    'student_id', l.student_id,
    'latitude', l.latitude,
    'longitude', l.longitude,
    'jarak_meter', l.jarak_meter,
    'status', l.status,
    'updated_at', l.updated_at,
    'nama', u.nama,
    'nis_or_email', u.nis_or_email,
    'kelas', u.kelas
  ) order by u.nama), '[]'::jsonb)
  into location_rows
  from public.locations as l
  join public.users as u on u.id::text = l.student_id::text
  where u.role = 'Siswa';

  if p_kind = 'dashboard' or p_kind = 'attendance_today' then
    return jsonb_build_object(
      'students', student_rows,
      'attendance', attendance_rows,
      'locations', location_rows
    );
  end if;

  raise exception 'Jenis data Guru BK tidak dikenal';
end;
$$;

revoke all on function public.presloc_guru_data(text, text, text, date, date, text) from public;
grant execute on function public.presloc_guru_data(text, text, text, date, date, text) to anon, authenticated;

create or replace function public.presloc_guru_action(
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
  p_rows jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  row_item jsonb;
  imported_count integer := 0;
begin
  perform public.presloc_require_guru(p_identity, p_password);

  if p_action = 'attendance' then
    if p_mode not in ('Masuk', 'Pulang') then
      raise exception 'Mode presensi tidak valid';
    end if;
    insert into public.attendance (
      student_id, tanggal, jam_masuk, jam_pulang, is_tracking_active, updated_at
    )
    select u.id, coalesce(p_attendance_date, current_date),
      case when p_mode = 'Masuk' then p_attendance_time else null end,
      case when p_mode = 'Pulang' then p_attendance_time else null end,
      p_mode = 'Masuk', now()
    from public.users as u
    where u.id::text = p_student_id and u.role = 'Siswa'
    on conflict (student_id, tanggal) do update
    set jam_masuk = coalesce(excluded.jam_masuk, attendance.jam_masuk),
    jam_pulang = coalesce(excluded.jam_pulang, attendance.jam_pulang),
        is_tracking_active = excluded.is_tracking_active,
        updated_at = excluded.updated_at;
    if not found then
      raise exception 'Siswa tidak ditemukan';
    end if;
    return jsonb_build_object('ok', true);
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

revoke all on function public.presloc_guru_action(text, text, text, text, text, text, text, text, text, date, jsonb) from public;
grant execute on function public.presloc_guru_action(text, text, text, text, text, text, text, text, text, date, jsonb) to anon, authenticated;

create or replace function public.presloc_student_data(
  p_identity text,
  p_password text,
  p_kind text,
  p_attendance_date date default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_student_id text;
  result jsonb;
begin
  v_student_id := public.presloc_require_student(p_identity, p_password);
  if p_kind = 'history' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'tanggal', a.tanggal,
      'jam_masuk', a.jam_masuk,
      'jam_pulang', a.jam_pulang,
      'is_tracking_active', a.is_tracking_active
    ) order by a.tanggal desc), '[]'::jsonb)
    into result
    from (
      select a.tanggal, a.jam_masuk, a.jam_pulang, a.is_tracking_active
      from public.attendance as a
      where a.student_id::text = v_student_id
      order by a.tanggal desc
      limit 30
    ) as a;
    return result;
  elsif p_kind = 'today' then
    select jsonb_build_object(
      'tanggal', a.tanggal,
      'jam_masuk', a.jam_masuk,
      'jam_pulang', a.jam_pulang,
      'is_tracking_active', a.is_tracking_active
    )
    into result
    from public.attendance as a
    where a.student_id::text = v_student_id
      and a.tanggal = coalesce(p_attendance_date, current_date)
    limit 1;
    return result;
  end if;
  raise exception 'Jenis data siswa tidak dikenal';
end;
$$;

revoke all on function public.presloc_student_data(text, text, text, date) from public;
grant execute on function public.presloc_student_data(text, text, text, date) to anon, authenticated;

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
  v_student_id text;
begin
  v_student_id := public.presloc_require_student(p_identity, p_password);
  if p_latitude not between -90 and 90 or p_longitude not between -180 and 180
     or p_distance_meters < 0 or p_status not in ('Aman', 'Di Luar Area') then
    raise exception 'Koordinat lokasi tidak valid';
  end if;
  insert into public.locations (
    student_id, latitude, longitude, jarak_meter, status, updated_at
  )
  select u.id, p_latitude, p_longitude, p_distance_meters, p_status, now()
  from public.users as u
  where u.id::text = v_student_id
  on conflict (student_id) do update
  set latitude = excluded.latitude,
      longitude = excluded.longitude,
      jarak_meter = excluded.jarak_meter,
      status = excluded.status,
      updated_at = excluded.updated_at;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.presloc_student_location(text, text, double precision, double precision, integer, text) from public;
grant execute on function public.presloc_student_location(text, text, double precision, double precision, integer, text) to anon, authenticated;

create or replace function public.update_guru_display_name(
  p_identity text,
  p_current_password text,
  p_new_name text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  updated_name text;
begin
  if nullif(btrim(p_new_name), '') is null then
    raise exception 'Nama tidak boleh kosong';
  end if;
  if length(btrim(p_new_name)) > 100 then
    raise exception 'Nama maksimal 100 karakter';
  end if;

  update public.users
  set nama = btrim(p_new_name)
  where lower(btrim(nis_or_email)) = lower(btrim(p_identity))
    and password = p_current_password
    and role = 'Guru BK'
  returning nama into updated_name;

  if updated_name is null then
    raise exception 'Kata sandi atau akun Guru BK tidak valid';
  end if;

  return jsonb_build_object('nama', updated_name);
end;
$$;

revoke all on function public.update_guru_display_name(text, text, text) from public;
grant execute on function public.update_guru_display_name(text, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
