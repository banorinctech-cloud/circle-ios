create or replace function public.relay_notify()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text := 'https://circle-ios-production.up.railway.app/webhook?secret=REPLACE_ME_WITH_REAL_SECRET';
begin
  begin
    perform net.http_post(
      url := v_url,
      headers := jsonb_build_object('Content-Type', 'application/json'),
      body := jsonb_build_object(
        'type', TG_OP, 'table', TG_TABLE_NAME, 'schema', TG_TABLE_SCHEMA,
        'record', row_to_json(NEW), 'old_record', null));
  exception when others then
    raise warning 'relay_notify failed: %', sqlerrm;   -- never block the write
  end;
  return NEW;
end;
$$;
