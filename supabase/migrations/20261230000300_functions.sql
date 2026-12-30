-- Every state change in Exchange. Each function checks who is asking, then does the whole step in one transaction.

-- ---------- internal helpers ----------
create function exchange_app.fail(p_message text, p_hint text default 'invalid') returns void language plpgsql set search_path = '' as $$
begin raise exception '%', p_message using errcode = 'P0001', hint = p_hint; end $$;
create function exchange_app.need_active() returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Please sign in.' using errcode = 'P0001', hint = 'auth'; end if;
  if not exchange_app.is_active() then raise exception 'This account is suspended. Contact LaunchPad for help.' using errcode = 'P0001', hint = 'suspended'; end if;
  return auth.uid();
end $$;
create function exchange_app.need_admin() returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not exchange_app.is_admin() then raise exception 'Only a LaunchPad administrator can do this.' using errcode = 'P0001', hint = 'forbidden'; end if;
  return auth.uid();
end $$;
create function exchange_app.audit(p_action text, p_entity text, p_id text, p_detail jsonb default '{}') returns void
language sql security definer set search_path = '' as $$
  insert into exchange.audit_log (actor_id, action, entity, entity_id, detail) values (auth.uid(), p_action, p_entity, p_id, p_detail) $$;
create function exchange_app.notify(p_user uuid, p_title text, p_body text, p_link text) returns void
language sql security definer set search_path = '' as $$
  insert into exchange.notifications (user_id, title, body, link) values (p_user, p_title, p_body, p_link) $$;
create function exchange_app.notify_admins(p_title text, p_body text, p_link text) returns void
language sql security definer set search_path = '' as $$
  insert into exchange.notifications (user_id, title, body, link) select user_id, p_title, p_body, p_link from exchange.platform_admins $$;
create function exchange_app.event(p_booking uuid, p_event text, p_detail text default '') returns void
language sql security definer set search_path = '' as $$
  insert into exchange.booking_events (booking_id, actor_id, event, detail) values (p_booking, auth.uid(), p_event, coalesce(p_detail, '')) $$;
create function exchange_app.ledger(p_org uuid, p_kind exchange.ledger_kind, p_amount int, p_key text, p_booking uuid default null,
  p_purchase uuid default null, p_note text default '') returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_amount = 0 then return; end if;
  insert into exchange.credit_ledger (org_id, kind, amount, idempotency_key, booking_id, purchase_id, note, created_by)
  values (p_org, p_kind, p_amount, p_key, p_booking, p_purchase, p_note, auth.uid());
end $$;
create function exchange_app.clean_url(p_url text) returns text language plpgsql immutable set search_path = '' as $$
begin
  if nullif(trim(p_url), '') is null then return null; end if;
  if trim(p_url) !~ '^https://[^\s]+$' then raise exception 'Meeting links must start with https://' using errcode = 'P0001', hint = 'invalid'; end if;
  return trim(p_url);
end $$;

-- ---------- registration ----------
create function exchange_app.on_signup() returns trigger language plpgsql security definer set search_path = '' as $$
declare k exchange.account_kind := case when new.raw_user_meta_data ->> 'kind' = 'eic' then 'eic' else 'professional' end;
begin
  -- The demonstration holds only its own fictional people, and they never get a profile anywhere else.
  if ((select environment from exchange.platform_settings) = 'demo') <> coalesce(new.email like '%@demo.launchpad.example', false) then
    return new; end if;
  insert into exchange.profiles (id, kind, full_name, terms_version, timezone)
  values (new.id, k, left(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''), 120),
          left(new.raw_user_meta_data ->> 'terms_version', 40),
          left(coalesce(nullif(new.raw_user_meta_data ->> 'timezone', ''), 'America/New_York'), 64));
  if k = 'eic' then insert into exchange.eic_profiles (user_id) values (new.id);
  else insert into exchange.professional_profiles (user_id) values (new.id); end if;
  return new;
end $$;
create trigger exchange_on_signup after insert on auth.users for each row execute function exchange_app.on_signup();

create function exchange.finish_onboarding() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  if (select length(trim(full_name)) from exchange.profiles where id = me) < 2 then perform exchange_app.fail('Add your full name first.'); end if;
  update exchange.profiles set onboarded_at = coalesce(onboarded_at, now()) where id = me;
end $$;
create function exchange.request_account_deletion() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  update exchange.profiles set deletion_requested_at = now() where id = me;
  perform exchange_app.notify_admins('Account deletion requested', 'A member asked for their account to be deleted.', '/admin/people');
end $$;
-- What the signed-in person is, in one call.
create function exchange.whoami() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'kind', p.kind, 'status', p.status, 'full_name', p.full_name, 'timezone', p.timezone,
    'onboarded', p.onboarded_at is not null, 'is_admin', exchange_app.is_admin(),
    'instructor', coalesce((select a.status::text from exchange.instructor_applications a where a.user_id = p.id), 'none'),
    'org', (select jsonb_build_object('id', o.id, 'name', o.name, 'status', o.status, 'role', m.role, 'member_id', m.id,
              'credit_limit', m.credit_limit, 'approved_software', o.approved_software)
            from exchange.organization_members m join exchange.organizations o on o.id = m.org_id where m.user_id = p.id and m.active),
    'unread', (select count(*) from exchange.notifications n where n.user_id = p.id and n.read_at is null))
  from exchange.profiles p where p.id = auth.uid() $$;
create function exchange.public_settings() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('environment', environment, 'minutes_per_credit', minutes_per_credit, 'instructor_rate_cents', instructor_rate_cents,
    'cancel_free_hours', cancel_free_hours, 'late_cancel_charge_pct', late_cancel_charge_pct, 'no_show_charge_pct', no_show_charge_pct,
    'min_notice_hours', min_notice_hours, 'max_advance_days', max_advance_days, 'auto_complete_hours', auto_complete_hours,
    'data_rules_version', data_rules_version, 'min_group_size', min_group_size) from exchange.platform_settings $$;
create function exchange.submit_demo_request(p_name text, p_email text, p_company text, p_role text, p_size text, p_message text, p_website text default '')
returns void language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(p_website, '') <> '' then return; end if; -- hidden field: only bots fill it
  if (select environment from exchange.platform_settings) = 'demo' then perform exchange_app.fail('This is the demonstration site, so nothing was sent.', 'demo'); end if;
  if (select count(*) from exchange.demo_requests where lower(email) = lower(p_email) and created_at > now() - interval '1 day') >= 3
     or (select count(*) from exchange.demo_requests where created_at > now() - interval '1 day') >= 200 then
    perform exchange_app.fail('We already have your request. We will be in touch.', 'rate_limited');
  end if;
  insert into exchange.demo_requests (full_name, email, company, role, team_size, message)
  values (trim(p_name), trim(p_email), trim(p_company), coalesce(p_role, ''), coalesce(p_size, ''), coalesce(p_message, ''));
  perform exchange_app.notify_admins('New pilot request', trim(p_company), '/admin/leads');
end $$;

-- ---------- companies ----------
create function exchange.create_organization(p_name text, p_industry text, p_software text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); v uuid;
begin
  if (select kind from exchange.profiles where id = me) <> 'professional' then perform exchange_app.fail('Company workspaces are created from a professional account.'); end if;
  if exists (select 1 from exchange.organization_members where user_id = me and active) then perform exchange_app.fail('You already belong to a company workspace.'); end if;
  insert into exchange.organizations (name, industry, approved_software, created_by)
  values (trim(p_name), coalesce(p_industry, ''), coalesce(p_software, '{}'), me) returning id into v;
  insert into exchange.organization_members (org_id, user_id, role) values (v, me, 'admin');
  insert into exchange.credit_accounts (org_id) values (v);
  perform exchange_app.audit('organization.created', 'organization', v::text, jsonb_build_object('name', p_name));
  perform exchange_app.notify_admins('Company waiting for approval', p_name, '/admin/companies');
  return v;
end $$;
create function exchange.update_organization(p_org uuid, p_name text, p_industry text, p_software text[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  update exchange.organizations set name = trim(p_name), industry = coalesce(p_industry, ''), approved_software = coalesce(p_software, '{}') where id = p_org;
  perform exchange_app.audit('organization.updated', 'organization', p_org::text);
end $$;
create function exchange.invite_member(p_org uuid, p_email text, p_role exchange.org_role default 'employee') returns text
language plpgsql security definer set search_path = '' as $$
declare t text;
begin
  perform exchange_app.need_active();
  if not exchange_app.is_org_admin(p_org) then perform exchange_app.fail('Only a company administrator can invite people.', 'forbidden'); end if;
  if (select status from exchange.organizations where id = p_org) <> 'approved' then perform exchange_app.fail('LaunchPad needs to approve your company before you invite people.'); end if;
  if exists (select 1 from exchange.organization_members m join auth.users u on u.id = m.user_id
             where m.org_id = p_org and m.active and lower(u.email) = lower(trim(p_email))) then perform exchange_app.fail('That person is already in your workspace.'); end if;
  update exchange.organization_invites set revoked_at = now()
    where org_id = p_org and lower(email) = lower(trim(p_email)) and accepted_at is null and revoked_at is null;
  insert into exchange.organization_invites (org_id, email, role, invited_by) values (p_org, trim(p_email), p_role, auth.uid()) returning token into t;
  perform exchange_app.audit('organization.invited', 'organization', p_org::text, jsonb_build_object('role', p_role));
  return t;
end $$;
create function exchange.revoke_invite(p_invite uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  update exchange.organization_invites set revoked_at = now() where id = p_invite and accepted_at is null and exchange_app.is_org_admin(org_id);
  if not found then perform exchange_app.fail('That invitation can no longer be changed.'); end if;
end $$;
create function exchange.preview_invite(p_token text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('company', o.name, 'role', i.role) from exchange.organization_invites i join exchange.organizations o on o.id = i.org_id
  where i.token = p_token and i.accepted_at is null and i.revoked_at is null and i.expires_at > now() $$;
create function exchange.accept_invite(p_token text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); i exchange.organization_invites;
begin
  select * into i from exchange.organization_invites where token = p_token for update;
  if i.id is null or i.revoked_at is not null or i.accepted_at is not null or i.expires_at < now() then
    perform exchange_app.fail('This invitation has expired or was already used. Ask your administrator for a new link.'); end if;
  if lower(i.email) <> lower((select email from auth.users where id = me)) then
    perform exchange_app.fail('This invitation was sent to a different email address. Sign in with that address to accept it.'); end if;
  if (select kind from exchange.profiles where id = me) <> 'professional' then perform exchange_app.fail('Company learning is for professional accounts.'); end if;
  if exists (select 1 from exchange.organization_members where user_id = me and active and org_id <> i.org_id) then perform exchange_app.fail('You already belong to another company workspace.'); end if;
  insert into exchange.organization_members (org_id, user_id, role) values (i.org_id, me, i.role)
    on conflict (org_id, user_id) do update set active = true, role = excluded.role;
  update exchange.organization_invites set accepted_at = now() where id = i.id;
  perform exchange_app.audit('organization.joined', 'organization', i.org_id::text);
end $$;
create function exchange.update_member(p_member uuid, p_role exchange.org_role, p_active boolean, p_limit int) returns void
language plpgsql security definer set search_path = '' as $$
declare m exchange.organization_members;
begin
  perform exchange_app.need_active();
  select * into m from exchange.organization_members where id = p_member for update;
  if m.id is null or not (exchange_app.is_org_admin(m.org_id) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  if m.role = 'admin' and m.active and (p_role <> 'admin' or not p_active) and not exists (
     select 1 from exchange.organization_members where org_id = m.org_id and role = 'admin' and active and id <> m.id) then
    perform exchange_app.fail('A workspace needs at least one administrator.'); end if;
  if not p_active and exists (select 1 from exchange.bookings where learner_id = m.user_id and org_id = m.org_id and status in ('requested', 'confirmed')) then
    perform exchange_app.fail('This person has upcoming sessions. Those need to be cancelled first.'); end if;
  update exchange.organization_members set role = p_role, active = p_active, credit_limit = p_limit where id = p_member;
  perform exchange_app.audit('organization.member_updated', 'organization', m.org_id::text,
    jsonb_build_object('member', m.user_id, 'role', p_role, 'active', p_active, 'credit_limit', p_limit));
end $$;
create function exchange.suggest_module(p_org uuid, p_title text, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  if not exchange_app.is_org_admin(p_org) then perform exchange_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  insert into exchange.module_suggestions (org_id, requested_by, title, reason) values (p_org, auth.uid(), trim(p_title), coalesce(p_reason, ''));
  perform exchange_app.notify_admins('New module suggested', p_title, '/admin/requests');
end $$;

-- ---------- credits ----------
create function exchange.request_purchase(p_org uuid, p_package uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare k exchange.credit_packages; v uuid;
begin
  perform exchange_app.need_active();
  if not exchange_app.is_org_admin(p_org) then perform exchange_app.fail('Only a company administrator can request credits.', 'forbidden'); end if;
  if (select status from exchange.organizations where id = p_org) <> 'approved' then perform exchange_app.fail('LaunchPad needs to approve your company first.'); end if;
  select * into k from exchange.credit_packages where id = p_package and active;
  if k.id is null then perform exchange_app.fail('That package is no longer offered.'); end if;
  if exists (select 1 from exchange.credit_purchases where org_id = p_org and package_id = p_package and status = 'requested') then
    perform exchange_app.fail('You already have a request for this package waiting for an invoice.'); end if;
  insert into exchange.credit_purchases (org_id, package_id, package_name, credits, amount_cents, requested_by)
  values (p_org, k.id, k.name, k.credits, k.price_cents, auth.uid()) returning id into v;
  perform exchange_app.notify_admins('Credit package requested', k.name, '/admin/credits');
  return v;
end $$;
create function exchange.admin_record_purchase(p_org uuid, p_name text, p_credits int, p_amount_cents int, p_invoice text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  perform exchange_app.need_admin();
  insert into exchange.credit_purchases (org_id, package_name, credits, amount_cents, status, invoice_number, requested_by)
  values (p_org, trim(p_name), p_credits, p_amount_cents, 'invoiced', nullif(trim(p_invoice), ''), auth.uid()) returning id into v;
  perform exchange_app.audit('purchase.recorded', 'purchase', v::text, jsonb_build_object('credits', p_credits, 'amount_cents', p_amount_cents));
  return v;
exception when unique_violation then perform exchange_app.fail('That invoice number is already used.'); return null;
end $$;
-- action: invoice | allocate | paid | cancel
create function exchange.admin_update_purchase(p_purchase uuid, p_action text, p_invoice text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare x exchange.credit_purchases;
begin
  perform exchange_app.need_admin();
  select * into x from exchange.credit_purchases where id = p_purchase for update;
  if x.id is null then perform exchange_app.fail('Purchase not found.'); end if;
  if x.status = 'cancelled' then perform exchange_app.fail('This purchase was cancelled.'); end if;
  if p_action = 'invoice' then
    if x.status <> 'requested' then perform exchange_app.fail('This purchase already has an invoice.'); end if;
    if nullif(trim(p_invoice), '') is null then perform exchange_app.fail('Enter the invoice number.'); end if;
    update exchange.credit_purchases set status = 'invoiced', invoice_number = trim(p_invoice) where id = x.id;
  elsif p_action = 'allocate' then
    if x.status = 'requested' then perform exchange_app.fail('Record the invoice before adding credits.'); end if;
    if x.allocated_at is not null then perform exchange_app.fail('These credits were already added.', 'duplicate'); end if;
    perform exchange_app.ledger(x.org_id, 'purchase', x.credits, 'purchase:' || x.id, null, x.id, x.package_name);
    update exchange.credit_purchases set allocated_at = now() where id = x.id;
    perform exchange_app.notify(m.user_id, x.credits || ' credits added', x.package_name, '/app/company')
      from exchange.organization_members m where m.org_id = x.org_id and m.role = 'admin' and m.active;
  elsif p_action = 'paid' then
    if x.status <> 'invoiced' then perform exchange_app.fail('Only an invoiced purchase can be marked paid.'); end if;
    update exchange.credit_purchases set status = 'paid', paid_at = now() where id = x.id;
  elsif p_action = 'cancel' then
    if x.allocated_at is not null or x.status = 'paid' then perform exchange_app.fail('Credits or payment are already recorded. Use a credit adjustment instead.'); end if;
    update exchange.credit_purchases set status = 'cancelled' where id = x.id;
  else perform exchange_app.fail('Unknown action.'); end if;
  perform exchange_app.audit('purchase.' || p_action, 'purchase', x.id::text, jsonb_build_object('invoice', p_invoice));
exception when unique_violation then perform exchange_app.fail('That invoice number or credit entry already exists.', 'duplicate');
end $$;
create function exchange.admin_adjust_credits(p_org uuid, p_amount int, p_note text, p_key text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_app.fail('Add a short reason for the adjustment.'); end if;
  if coalesce(p_amount, 0) = 0 then perform exchange_app.fail('Enter a number of credits other than zero.'); end if;
  if exists (select 1 from exchange.credit_ledger where idempotency_key = 'adjust:' || p_key) then return; end if;
  perform exchange_app.ledger(p_org, 'adjustment', p_amount, 'adjust:' || p_key, null, null, trim(p_note));
  perform exchange_app.audit('credits.adjusted', 'organization', p_org::text, jsonb_build_object('amount', p_amount, 'note', p_note));
end $$;

-- ---------- availability ----------
create function exchange.add_availability(p_purpose exchange.availability_purpose, p_windows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); w jsonb; n int := 0;
begin
  if p_purpose = 'teaching' and not exchange_app.is_approved_instructor(me) then perform exchange_app.fail('You can add teaching times once LaunchPad approves your application.'); end if;
  if p_purpose = 'mentoring' and (select kind from exchange.profiles where id = me) <> 'professional' then perform exchange_app.fail('Career conversations are offered by professionals.'); end if;
  if jsonb_array_length(p_windows) not between 1 and 60 then perform exchange_app.fail('Add between 1 and 60 times at once.'); end if;
  for w in select * from jsonb_array_elements(p_windows) loop
    if (w ->> 'start')::timestamptz < now() or (w ->> 'start')::timestamptz > now() + interval '1 year' then perform exchange_app.fail('Choose times in the next year.'); end if;
    insert into exchange.availability_windows (user_id, purpose, starts_at, ends_at)
    values (me, p_purpose, (w ->> 'start')::timestamptz, (w ->> 'end')::timestamptz);
    n := n + 1;
  end loop;
  return n;
exception
  when exclusion_violation then perform exchange_app.fail('One of those times overlaps availability you already added.'); return 0;
  when check_violation then perform exchange_app.fail('Each time needs an end after its start, and at most 16 hours.'); return 0;
end $$;
create function exchange.remove_availability(p_window uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  delete from exchange.availability_windows where id = p_window and user_id = auth.uid();
end $$;
create function exchange.set_mentoring(p_enabled boolean, p_topics text[]) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  if (select kind from exchange.profiles where id = me) <> 'professional' then perform exchange_app.fail('Career conversations are offered by professionals.'); end if;
  update exchange.professional_profiles set mentoring_enabled = p_enabled, mentoring_topics = coalesce(p_topics, '{}') where user_id = me;
end $$;
-- Free start times inside someone's availability, on the half hour, already excluding what is booked.
create function exchange.open_slots(p_user uuid, p_purpose exchange.availability_purpose, p_minutes int, p_from timestamptz default now(), p_to timestamptz default null)
returns setof timestamptz language plpgsql stable security definer set search_path = '' as $$
declare s exchange.platform_settings;
begin
  perform exchange_app.need_active();
  if exchange_app.blocked(p_user) then return; end if;
  select * into s from exchange.platform_settings;
  return query
  select g from exchange.availability_windows w
    cross join lateral generate_series(w.starts_at, w.ends_at - make_interval(mins => p_minutes), interval '30 minutes') g
  where w.user_id = p_user and w.purpose = p_purpose
    and g >= greatest(p_from, now() + make_interval(hours => s.min_notice_hours))
    and g <= least(coalesce(p_to, 'infinity'), now() + make_interval(days => s.max_advance_days))
    and not exists (select 1 from exchange.bookings b where (b.instructor_id = p_user or b.learner_id = p_user) and b.status in ('requested', 'confirmed')
                    and tstzrange(b.starts_at, b.ends_at) && tstzrange(g, g + make_interval(mins => p_minutes)))
    and not exists (select 1 from exchange.mentorship_requests m where (m.mentor_id = p_user or m.mentee_id = p_user) and m.status in ('requested', 'accepted')
                    and tstzrange(m.starts_at, m.ends_at) && tstzrange(g, g + make_interval(mins => p_minutes)))
  order by g limit 400;
end $$;

-- ---------- instructor applications and qualification ----------
create function exchange.apply_to_teach(p_motivation text, p_experience text, p_modules uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  if (select kind from exchange.profiles where id = me) <> 'eic' then perform exchange_app.fail('Teaching is open to students and early-career accounts.'); end if;
  if length(trim(p_motivation)) < 20 or length(trim(p_experience)) < 20 then perform exchange_app.fail('Please write at least a sentence or two for each answer.'); end if;
  insert into exchange.instructor_applications (user_id, motivation, experience, module_ids)
  values (me, trim(p_motivation), trim(p_experience), coalesce(p_modules, '{}'))
  on conflict (user_id) do update set motivation = excluded.motivation, experience = excluded.experience, module_ids = excluded.module_ids,
    status = 'submitted', created_at = now(), review_note = '' where exchange.instructor_applications.status = 'rejected';
  if not found then perform exchange_app.fail('Your application is already with us.'); end if;
  perform exchange_app.notify_admins('New instructor application', (select full_name from exchange.profiles where id = me), '/admin/instructors');
end $$;
create function exchange.admin_review_application(p_application uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare a exchange.instructor_applications;
begin
  perform exchange_app.need_admin();
  update exchange.instructor_applications set status = case when p_approve then 'approved' else 'rejected' end::exchange.application_status,
    review_note = coalesce(p_note, ''), reviewed_by = auth.uid(), reviewed_at = now() where id = p_application returning * into a;
  if a.id is null then perform exchange_app.fail('Application not found.'); end if;
  perform exchange_app.audit(case when p_approve then 'instructor.approved' else 'instructor.rejected' end, 'application', a.id::text, jsonb_build_object('user', a.user_id));
  perform exchange_app.notify(a.user_id, case when p_approve then 'Your instructor application was approved' else 'Update on your instructor application' end,
    case when p_approve then 'Next, study a module and take its qualification test.' else coalesce(p_note, '') end, '/app/teach');
end $$;
create function exchange.admin_review_qualification(p_qualification uuid, p_action text, p_scores jsonb, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare q exchange.instructor_qualifications; pct int; low int;
  rubric constant text[] := array['Data protection', 'Accuracy', 'Clear explanation', 'Demonstration', 'Coaching', 'Active practice', 'Critical review', 'Time and close'];
begin
  perform exchange_app.need_admin();
  select * into q from exchange.instructor_qualifications where id = p_qualification for update;
  if q.id is null then perform exchange_app.fail('Qualification not found.'); end if;
  if p_action in ('qualify', 'retry') then
    if q.status <> 'pending_review' then perform exchange_app.fail('The instructor needs to pass the qualification test first.'); end if;
    if exists (select 1 from exchange.teaching_evaluations where instructor_id = q.user_id and module_id = q.module_id and created_at > now() - interval '7 days') then
      perform exchange_app.fail('This instructor was scored in the last 7 days. They can try again after that.'); end if;
    -- The written standard: items 13 and 14 of each module.
    if exists (select 1 from unnest(rubric) r where coalesce(p_scores ->> r, '') !~ '^[1-4]$') then perform exchange_app.fail('Score all eight parts of the practice lesson from 1 to 4.'); end if;
    select round(100.0 * sum((p_scores ->> r)::int) / 32), min((p_scores ->> r)::int) into pct, low from unnest(rubric) r;
    if p_action = 'qualify' then
      if (p_scores -> 'Finding mistakes') is distinct from 'true'::jsonb or (p_scores -> 'Practical test') is distinct from 'true'::jsonb then
        perform exchange_app.fail('Confirm that the instructor passed both written exercises.'); end if;
      if (p_scores ->> 'Data protection')::int < 3 then perform exchange_app.fail('Data protection needs a score of at least 3.'); end if;
      if low < 2 then perform exchange_app.fail('A score of 1 on any part means the instructor cannot be approved yet.'); end if;
      if pct < 75 then perform exchange_app.fail('The practice lesson needs an average of at least 3.'); end if;
    elsif nullif(trim(p_note), '') is null then perform exchange_app.fail('Tell the instructor what to work on.'); end if;
    insert into exchange.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes) values (q.user_id, q.module_id, auth.uid(), p_scores, pct, coalesce(p_note, ''));
    if p_action = 'qualify' then
      update exchange.instructor_qualifications set status = 'qualified', rubric_score = pct, review_note = coalesce(p_note, ''), verified_by = auth.uid(), verified_at = now(), updated_at = now() where id = q.id;
      perform exchange_app.notify(q.user_id, 'You are qualified to teach', (select title from exchange.modules where id = q.module_id), '/app/availability');
    else
      update exchange.instructor_qualifications set rubric_score = pct, review_note = p_note, updated_at = now() where id = q.id;
      perform exchange_app.notify(q.user_id, 'Your practice lesson was scored', 'Read the feedback. You can try again after 7 days.', '/app/teach');
    end if;
  elsif p_action = 'revoke' then
    update exchange.instructor_qualifications set status = 'revoked', review_note = coalesce(p_note, ''), updated_at = now() where id = q.id;
    perform exchange_app.notify(q.user_id, 'A teaching qualification was withdrawn', coalesce(p_note, ''), '/app/teach');
  else perform exchange_app.fail('Unknown action.'); end if;
  perform exchange_app.audit('qualification.' || p_action, 'qualification', q.id::text, jsonb_build_object('user', q.user_id, 'module', q.module_id, 'rubric', pct));
end $$;
create function exchange.module_instructors(p_module uuid) returns table (user_id uuid, full_name text, headline text, bio text, university text, major text,
  graduation_year int, rating numeric, reviews bigint, sessions bigint) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, e.university, e.major, e.graduation_year,
    (select round(avg(r.rating), 1) from exchange.session_reviews r join exchange.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange.session_reviews r join exchange.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange.bookings b where b.instructor_id = p.id and b.status = 'completed')
  from exchange.instructor_qualifications q join exchange.profiles p on p.id = q.user_id left join exchange.eic_profiles e on e.user_id = p.id
  where q.module_id = p_module and q.status = 'qualified' and exchange_app.is_approved_instructor(p.id) and not exchange_app.blocked(p.id) and p.id <> auth.uid()
  order by p.full_name;
end $$;

-- ---------- sessions ----------
create function exchange_app.teaching_pay(p_booking exchange.bookings, p_minutes int, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e exchange.compensation_entries; r int; amt int;
begin
  select instructor_rate_cents into r from exchange.platform_settings;
  select * into e from exchange.compensation_entries where booking_id = p_booking.id and kind = 'teaching' for update;
  r := coalesce(e.rate_cents, r); amt := round(r * p_minutes / 60.0);
  if e.id is null then
    if p_active and p_minutes > 0 then insert into exchange.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
      values (p_booking.instructor_id, p_booking.id, 'teaching', p_minutes, r, amt, p_booking.title); end if;
  elsif e.status = 'paid' then
    if amt <> e.amount_cents + coalesce((select sum(amount_cents) from exchange.compensation_entries where booking_id = p_booking.id and kind = 'adjustment' and status <> 'void'), 0) then
      insert into exchange.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
      values (p_booking.instructor_id, p_booking.id, 'adjustment', 0, r,
        amt - e.amount_cents - coalesce((select sum(amount_cents) from exchange.compensation_entries where booking_id = p_booking.id and kind = 'adjustment' and status <> 'void'), 0),
        'Correction after review: ' || p_booking.title); end if;
  else
    update exchange.compensation_entries set minutes = p_minutes, amount_cents = amt, approved_by = null, approved_at = null,
      status = case when p_active and p_minutes > 0 then 'estimated' else 'void' end::exchange.pay_status where id = e.id;
  end if;
end $$;
-- Brings a session's credits and pay to a target, whatever was settled before.
create function exchange_app.settle(p_booking uuid, p_redeem int, p_pay_minutes int, p_status exchange.booking_status, p_note text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare b exchange.bookings; held int; used int; k text;
begin
  select * into b from exchange.bookings where id = p_booking for update;
  if p_redeem < 0 or p_redeem > b.credits then perform exchange_app.fail('Credits charged must be between 0 and ' || b.credits || '.'); end if;
  select coalesce(sum(case kind when 'reserve' then amount when 'release' then -amount when 'redeem' then -amount else 0 end), 0),
         coalesce(sum(case kind when 'redeem' then amount when 'refund' then -amount else 0 end), 0)
    into held, used from exchange.credit_ledger where booking_id = b.id;
  k := 'booking:' || b.id || ':' || (b.settlement_no + 1);
  if p_redeem > used + held then -- an earlier release has to be taken back first
    perform exchange_app.ledger(b.org_id, 'reserve', p_redeem - used - held, k || ':reserve', b.id, null, b.title); held := p_redeem - used; end if;
  if p_redeem > used then perform exchange_app.ledger(b.org_id, 'redeem', p_redeem - used, k || ':redeem', b.id, null, b.title); held := held - (p_redeem - used);
  elsif p_redeem < used then perform exchange_app.ledger(b.org_id, 'refund', used - p_redeem, k || ':refund', b.id, null, b.title); end if;
  if held > 0 then perform exchange_app.ledger(b.org_id, 'release', held, k || ':release', b.id, null, b.title); end if;
  update exchange.bookings set status = p_status, settlement_no = settlement_no + 1, needs_resolution = false, closed_at = now(),
    proposed_start = null, proposed_by = null, status_note = coalesce(nullif(p_note, ''), status_note) where id = b.id;
  perform exchange_app.teaching_pay(b, p_pay_minutes, p_pay_minutes > 0);
end $$;
create function exchange_app.slot_is_open(p_instructor uuid, p_start timestamptz, p_minutes int) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.availability_windows w where w.user_id = p_instructor and w.purpose = 'teaching'
    and w.starts_at <= p_start and w.ends_at >= p_start + make_interval(mins => p_minutes)) $$;

create function exchange.create_booking(p_module uuid, p_custom_request uuid, p_instructor uuid, p_start timestamptz, p_software text,
  p_level exchange.skill_level, p_objective text, p_acknowledged boolean, p_client_key text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); s exchange.platform_settings; m exchange.organization_members; x exchange.modules; c exchange.custom_requests;
  v uuid; ver uuid; cr int; mins int; ttl text; used int;
begin
  select id into v from exchange.bookings where learner_id = me and client_key = p_client_key;
  if v is not null then return v; end if; -- the same click, sent twice
  select * into s from exchange.platform_settings;
  select mm.* into m from exchange.organization_members mm join exchange.organizations o on o.id = mm.org_id
    where mm.user_id = me and mm.active and o.status = 'approved' for update of mm;
  if m.id is null then perform exchange_app.fail('Sessions are booked with company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if p_acknowledged is not true then perform exchange_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
  if p_custom_request is not null then
    select * into c from exchange.custom_requests where id = p_custom_request and user_id = me for update;
    if c.id is null or c.status <> 'approved' or c.instructor_id is distinct from p_instructor or c.org_id <> m.org_id then perform exchange_app.fail('This request is not ready to book.'); end if;
    if not exchange_app.is_approved_instructor(p_instructor) then perform exchange_app.fail('That instructor is not available for this request.'); end if;
    cr := c.credits; mins := c.credits * s.minutes_per_credit; ttl := c.skill;
  else
    select * into x from exchange.modules where id = p_module and status = 'published';
    if x.id is null then perform exchange_app.fail('That module is not available.'); end if;
    if not exchange_app.is_approved_instructor(p_instructor) or not exists (select 1 from exchange.instructor_qualifications where user_id = p_instructor and module_id = p_module and status = 'qualified') then
      perform exchange_app.fail('That instructor is not qualified for this module.'); end if;
    select id into ver from exchange.module_versions where module_id = p_module and is_current;
    cr := x.credits; mins := x.duration_minutes; ttl := x.title;
  end if;
  if p_instructor = me or exchange_app.blocked(p_instructor) then perform exchange_app.fail('That instructor is not available.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) then perform exchange_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now.'); end if;
  if p_start > now() + make_interval(days => s.max_advance_days) then perform exchange_app.fail('That time is too far ahead.'); end if;
  if not exchange_app.slot_is_open(p_instructor, p_start, mins) then perform exchange_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  if m.credit_limit is not null then
    select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'refund' then -l.amount else 0 end), 0) into used
      from exchange.credit_ledger l join exchange.bookings b on b.id = l.booking_id where b.learner_id = me and b.org_id = m.org_id;
    if used + cr > m.credit_limit then perform exchange_app.fail('This would go over the ' || m.credit_limit || ' credits your company set aside for you.', 'insufficient_credits'); end if;
  end if;
  insert into exchange.bookings (org_id, learner_id, instructor_id, module_id, version_id, custom_request_id, title, software, level, objective, starts_at, ends_at, credits, client_key)
  values (m.org_id, me, p_instructor, p_module, ver, p_custom_request, ttl, trim(p_software), p_level, coalesce(trim(p_objective), ''), p_start, p_start + make_interval(mins => mins), cr, p_client_key)
  returning id into v;
  perform exchange_app.ledger(m.org_id, 'reserve', cr, 'booking:' || v || ':0:reserve', v, null, ttl);
  if p_custom_request is not null then update exchange.custom_requests set status = 'booked' where id = c.id; end if;
  insert into exchange.data_rule_acknowledgments (user_id, booking_id, version) values (me, v, s.data_rules_version);
  perform exchange_app.event(v, 'requested');
  perform exchange_app.notify(p_instructor, 'New session request', ttl, '/app/sessions/' || v);
  return v;
exception when exclusion_violation then perform exchange_app.fail('That time was just booked. Please pick another.', 'slot_taken'); return null;
end $$;

create function exchange.respond_booking(p_booking uuid, p_accept boolean, p_acknowledged boolean, p_meeting_url text, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and instructor_id = me for update;
  if b.id is null or b.status <> 'requested' then perform exchange_app.fail('This request can no longer be answered.'); end if;
  if b.starts_at <= now() then perform exchange_app.fail('The requested time has passed.'); end if;
  if p_accept then
    if p_acknowledged is not true then perform exchange_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
    if not exchange_app.is_approved_instructor(me) then perform exchange_app.fail('Your instructor approval is not active.', 'forbidden'); end if;
    update exchange.bookings set status = 'confirmed', meeting_url = coalesce(exchange_app.clean_url(p_meeting_url), meeting_url) where id = b.id;
    insert into exchange.data_rule_acknowledgments (user_id, booking_id, version) select me, b.id, data_rules_version from exchange.platform_settings;
    perform exchange_app.teaching_pay(b, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, true);
    perform exchange_app.event(b.id, 'confirmed');
    perform exchange_app.notify(b.learner_id, 'Your session is confirmed', b.title, '/app/sessions/' || b.id);
  else
    perform exchange_app.settle(b.id, 0, 0, 'declined', p_note);
    if b.custom_request_id is not null then update exchange.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
    perform exchange_app.event(b.id, 'declined', p_note);
    perform exchange_app.notify(b.learner_id, 'Your instructor could not take this session', 'The credits are available again. Please pick another time.', '/app/sessions/' || b.id);
  end if;
end $$;
create function exchange.set_meeting_link(p_booking uuid, p_url text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  update exchange.bookings set meeting_url = exchange_app.clean_url(p_url) where id = p_booking and status in ('requested', 'confirmed')
    and (me in (learner_id, instructor_id) or exchange_app.is_admin()) returning * into b;
  if b.id is null then perform exchange_app.fail('The meeting link can no longer be changed.'); end if;
  perform exchange_app.event(b.id, 'meeting link updated');
  perform exchange_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'Meeting link updated', b.title, '/app/sessions/' || b.id);
end $$;
create function exchange.propose_reschedule(p_booking uuid, p_start timestamptz) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; s exchange.platform_settings;
begin
  select * into s from exchange.platform_settings;
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' or b.starts_at <= now() then perform exchange_app.fail('Only an upcoming confirmed session can be moved.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) or p_start > now() + make_interval(days => s.max_advance_days) then
    perform exchange_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now and within ' || s.max_advance_days || ' days.'); end if;
  if me = b.learner_id and not exchange_app.slot_is_open(b.instructor_id, p_start, (extract(epoch from b.ends_at - b.starts_at) / 60)::int) then perform exchange_app.fail('Your instructor is not available then.', 'slot_taken'); end if;
  update exchange.bookings set proposed_start = p_start, proposed_by = me where id = b.id;
  perform exchange_app.event(b.id, 'new time proposed', p_start::text);
  perform exchange_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'A new time was proposed', b.title, '/app/sessions/' || b.id);
end $$;
create function exchange.respond_reschedule(p_booking uuid, p_accept boolean) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' or b.proposed_start is null then perform exchange_app.fail('There is no proposed time to answer.'); end if;
  if p_accept and b.proposed_by = me then perform exchange_app.fail('The other person needs to accept the new time.', 'forbidden'); end if;
  if p_accept and b.proposed_start <= now() then perform exchange_app.fail('The proposed time has passed.'); end if;
  if p_accept then update exchange.bookings set starts_at = b.proposed_start, ends_at = b.proposed_start + (b.ends_at - b.starts_at), proposed_start = null, proposed_by = null where id = b.id;
  else update exchange.bookings set proposed_start = null, proposed_by = null where id = b.id; end if;
  perform exchange_app.event(b.id, case when p_accept then 'moved to a new time' else 'kept at the original time' end);
  perform exchange_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, case when p_accept then 'Your session was moved' else 'Your session stays at its original time' end, b.title, '/app/sessions/' || b.id);
exception when exclusion_violation then perform exchange_app.fail('That time clashes with another session.', 'slot_taken');
end $$;
create function exchange.cancel_booking(p_booking uuid, p_reason text) returns int language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; s exchange.platform_settings; pct int := 0; charge int; mins int;
begin
  select * into s from exchange.platform_settings;
  select * into b from exchange.bookings where id = p_booking and (me in (learner_id, instructor_id) or exchange_app.is_admin()) for update;
  if b.id is null or b.status not in ('requested', 'confirmed') then perform exchange_app.fail('This session can no longer be cancelled.'); end if;
  if b.starts_at <= now() and b.status = 'confirmed' then perform exchange_app.fail('The session has started. Report what happened instead.'); end if;
  if me = b.learner_id and b.status = 'confirmed' and b.starts_at < now() + make_interval(hours => s.cancel_free_hours) then pct := s.late_cancel_charge_pct; end if;
  charge := ceil(b.credits * pct / 100.0);
  mins := round(extract(epoch from b.ends_at - b.starts_at) / 60 * pct / 100.0);
  perform exchange_app.settle(b.id, charge, mins, 'cancelled', p_reason);
  if b.custom_request_id is not null and charge = 0 then update exchange.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
  perform exchange_app.event(b.id, 'cancelled', p_reason);
  if exchange_app.is_admin() and me not in (b.learner_id, b.instructor_id) then perform exchange_app.audit('booking.cancelled', 'booking', b.id::text); end if;
  perform exchange_app.notify(u, 'Session cancelled', b.title, '/app/sessions/' || b.id) from unnest(array[b.learner_id, b.instructor_id]) u where u <> me;
  return charge;
end $$;
-- outcome: delivered | no_show_learner (instructor), no_show_instructor (learner)
create function exchange.report_session(p_booking uuid, p_outcome text, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; s exchange.platform_settings; mins int;
begin
  select * into s from exchange.platform_settings;
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' then perform exchange_app.fail('This session is not open for an update.'); end if;
  if now() < b.starts_at + interval '10 minutes' then perform exchange_app.fail('You can report this once the session is at least 10 minutes in.'); end if;
  mins := extract(epoch from b.ends_at - b.starts_at) / 60;
  if p_outcome = 'delivered' and me = b.instructor_id then
    update exchange.bookings set status = 'delivered', delivered_at = now(), proposed_start = null, proposed_by = null where id = b.id;
    perform exchange_app.notify(b.learner_id, 'How was your session?', 'Take the short assessment and leave a review to finish.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_learner' and me = b.instructor_id then
    perform exchange_app.settle(b.id, ceil(b.credits * s.no_show_charge_pct / 100.0)::int, round(mins * s.no_show_charge_pct / 100.0)::int, 'no_show_learner', p_note);
    perform exchange_app.notify(b.learner_id, 'You were marked as not attending', 'If this is wrong, open the session and dispute it.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_instructor' and me = b.learner_id then
    update exchange.bookings set status = 'no_show_instructor', needs_resolution = true, status_note = coalesce(p_note, '') where id = b.id;
    perform exchange_app.notify(b.instructor_id, 'You were marked as not attending', 'LaunchPad will review this.', '/app/sessions/' || b.id);
    perform exchange_app.notify_admins('Instructor no-show reported', b.title, '/admin/sessions');
  else perform exchange_app.fail('You cannot record that outcome.', 'forbidden'); end if;
  perform exchange_app.event(b.id, replace(p_outcome, '_', ' '), p_note);
end $$;
create function exchange.stop_session(p_booking uuid, p_kind text, p_description text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('confirmed', 'delivered') then perform exchange_app.fail('This session is not in progress.'); end if;
  if b.starts_at > now() then perform exchange_app.fail('This session has not started. Cancel it instead.'); end if;
  insert into exchange.incident_reports (reporter_id, subject_id, booking_id, kind, description, session_stopped)
  values (me, case when me = b.learner_id then b.instructor_id else b.learner_id end, b.id, p_kind, p_description, true);
  update exchange.bookings set status = 'incomplete', needs_resolution = true where id = b.id;
  perform exchange_app.event(b.id, 'stopped');
  perform exchange_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'Your session was stopped', 'LaunchPad will review it and settle the credits.', '/app/sessions/' || b.id);
  perform exchange_app.notify_admins('Session stopped: ' || replace(p_kind, '_', ' '), b.title, '/admin/incidents');
end $$;
create function exchange.dispute_session(p_booking uuid, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed', 'no_show_learner', 'cancelled') or coalesce(b.closed_at, now()) < now() - interval '14 days' then
    perform exchange_app.fail('Sessions can be disputed for 14 days after they close.'); end if;
  if length(trim(coalesce(p_reason, ''))) < 10 then perform exchange_app.fail('Tell us briefly what happened.'); end if;
  update exchange.bookings set status = 'disputed', needs_resolution = true, status_note = trim(p_reason) where id = b.id;
  perform exchange_app.event(b.id, 'disputed', p_reason);
  perform exchange_app.notify_admins('Session disputed', b.title, '/admin/sessions');
end $$;
create function exchange.admin_resolve_session(p_booking uuid, p_status exchange.booking_status, p_credits int, p_pay_minutes int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare b exchange.bookings;
begin
  perform exchange_app.need_admin();
  select * into b from exchange.bookings where id = p_booking;
  if b.id is null or b.status in ('requested', 'declined', 'expired') then perform exchange_app.fail('This session cannot be resolved.'); end if;
  if p_status not in ('completed', 'cancelled', 'incomplete', 'no_show_learner', 'no_show_instructor') then perform exchange_app.fail('Choose a final outcome.'); end if;
  if b.status = 'confirmed' and b.starts_at > now() then perform exchange_app.fail('Cancel an upcoming session instead.'); end if;
  if p_pay_minutes < 0 or p_pay_minutes > 480 then perform exchange_app.fail('Paid minutes must be between 0 and 480.'); end if;
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_app.fail('Add a short note explaining the decision.'); end if;
  perform exchange_app.settle(b.id, p_credits, p_pay_minutes, p_status, p_note);
  perform exchange_app.event(b.id, 'resolved by LaunchPad', p_note);
  perform exchange_app.audit('booking.resolved', 'booking', b.id::text, jsonb_build_object('from', b.status, 'to', p_status, 'credits', p_credits, 'pay_minutes', p_pay_minutes, 'note', p_note));
  perform exchange_app.notify(u, 'LaunchPad reviewed your session', p_note, '/app/sessions/' || b.id) from unnest(array[b.learner_id, b.instructor_id]) u;
end $$;

-- ---------- assessments and reviews ----------
create function exchange_app.normal(p text) returns text language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(lower(trim(coalesce(p, ''))), '[\s$,]+', '', 'g'), '(\.\d*?)0+$|\.$', '\1') $$;
create function exchange.submit_assessment(p_assessment uuid, p_booking uuid, p_answers jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); a exchange.assessments; v exchange.module_versions; q record; ans jsonb; ok boolean; n int := 0; tot int := 0; pct int; res jsonb := '[]'; att uuid; missed boolean := false; pass boolean;
begin
  if not exchange_app.can_take_assessment(p_assessment) then perform exchange_app.fail('This assessment is not open to you yet.', 'forbidden'); end if;
  select * into a from exchange.assessments where id = p_assessment;
  select * into v from exchange.module_versions where id = a.version_id;
  if a.kind <> 'qualification' and not exists (select 1 from exchange.bookings where id = p_booking and learner_id = me and module_id = v.module_id) then perform exchange_app.fail('Open the assessment from your session.'); end if;
  if a.kind = 'qualification' and exists (select 1 from exchange.assessment_attempts where user_id = me and assessment_id = a.id and not passed and created_at > now() - interval '7 days') then
    perform exchange_app.fail('You can take this test again 7 days after your last try. Review the material first.', 'rate_limited'); end if;
  for q in select x.id, x.type, x.position, x.must_be_correct, k.correct, k.explanation from exchange.assessment_questions x join exchange.assessment_keys k on k.question_id = x.id where x.assessment_id = a.id order by x.position loop
    tot := tot + 1; ans := p_answers -> q.id::text;
    if q.type = 'short' then
      ok := exists (select 1 from jsonb_array_elements_text(q.correct) c where exchange_app.normal(c) = exchange_app.normal(ans #>> '{}') and exchange_app.normal(c) <> '');
    else
      ok := jsonb_typeof(ans) = 'array' and ans @> q.correct and q.correct @> ans;
    end if;
    if coalesce(ok, false) then n := n + 1; elsif q.must_be_correct then missed := true; end if;
    res := res || jsonb_build_object('question_id', q.id, 'correct', coalesce(ok, false), 'explanation', case when a.kind = 'qualification' then null else q.explanation end);
  end loop;
  if tot = 0 then perform exchange_app.fail('This assessment has no questions yet.'); end if;
  pct := floor(100.0 * n / tot); pass := pct >= a.pass_percent and not missed;
  insert into exchange.assessment_attempts (user_id, assessment_id, booking_id, answers, score, max_score, percent, passed)
  values (me, a.id, case when a.kind = 'qualification' then null else p_booking end, p_answers, n, tot, pct, pass) returning id into att;
  if a.kind = 'qualification' then
    insert into exchange.instructor_qualifications (user_id, module_id, version_id, status, test_score)
    values (me, v.module_id, v.id, case when pass then 'pending_review' else 'in_progress' end::exchange.qualification_status, pct)
    on conflict (user_id, module_id) do update set test_score = greatest(coalesce(exchange.instructor_qualifications.test_score, 0), excluded.test_score), version_id = excluded.version_id, updated_at = now(),
      status = case when exchange.instructor_qualifications.status in ('qualified', 'pending_review', 'revoked') then exchange.instructor_qualifications.status else excluded.status end;
    if pass then perform exchange_app.notify_admins('Qualification test passed', (select full_name from exchange.profiles where id = me), '/admin/instructors'); end if;
  end if;
  return jsonb_build_object('attempt', att, 'score', n, 'max', tot, 'percent', pct, 'passed', pass, 'missed_required', missed, 'results', case when a.kind = 'qualification' then null else res end);
end $$;
create function exchange.record_practical_score(p_booking uuid, p_score int, p_max int, p_passed boolean, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and (instructor_id = me or exchange_app.is_admin());
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_app.fail('Scores can be recorded after the session takes place.'); end if;
  insert into exchange.practical_reviews (booking_id, reviewer_id, score, max_score, passed, note) values (b.id, me, p_score, p_max, p_passed, coalesce(p_note, ''))
  on conflict (booking_id) do update set reviewer_id = me, score = excluded.score, max_score = excluded.max_score, passed = excluded.passed, note = excluded.note, created_at = now();
  perform exchange_app.event(b.id, 'practical score recorded');
  perform exchange_app.notify(b.learner_id, 'Your practical test was marked', b.title, '/app/sessions/' || b.id);
exception when check_violation then perform exchange_app.fail('The score must be between 0 and the maximum.');
end $$;
create function exchange.submit_review(p_booking uuid, p_rating int, p_before int, p_after int, p_minutes_saved int, p_feedback text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; r text;
begin
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_app.fail('You can review a session after it takes place.'); end if;
  r := case when me = b.learner_id then 'learner' else 'instructor' end;
  if r = 'learner' and b.status = 'delivered' and exists (select 1 from exchange.assessments a where a.version_id = b.version_id and a.kind = 'post')
     and not exists (select 1 from exchange.assessment_attempts t join exchange.assessments a on a.id = t.assessment_id where t.booking_id = b.id and t.user_id = me and a.kind = 'post') then
    perform exchange_app.fail('Please take the short knowledge check first.', 'assessment'); end if;
  insert into exchange.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback)
  values (b.id, me, r, p_rating, case when r = 'learner' then p_before end, case when r = 'learner' then p_after end, case when r = 'learner' then p_minutes_saved end, coalesce(trim(p_feedback), ''));
  if r = 'learner' then
    if b.status = 'delivered' then
      perform exchange_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
      perform exchange_app.event(b.id, 'completed');
    end if;
    perform exchange_app.notify(b.instructor_id, 'You received a review', b.title, '/app/sessions/' || b.id);
  end if;
exception when unique_violation then perform exchange_app.fail('You already reviewed this session.', 'duplicate');
end $$;
-- Closes what time has decided. Safe to call as often as you like, by anyone signed in.
create function exchange.housekeeping() returns void language plpgsql security definer set search_path = '' as $$
declare b record; h int;
begin
  perform exchange_app.need_active();
  select auto_complete_hours into h from exchange.platform_settings;
  for b in select * from exchange.bookings where status = 'requested' and starts_at <= now() for update skip locked loop
    perform exchange_app.settle(b.id, 0, 0, 'expired', 'The instructor did not answer in time.');
    if b.custom_request_id is not null then update exchange.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
    perform exchange_app.notify(b.learner_id, 'A session request expired', 'The credits are available again.', '/app/sessions/' || b.id);
  end loop;
  for b in select * from exchange.bookings where status = 'delivered' and delivered_at <= now() - make_interval(hours => h) for update skip locked loop
    perform exchange_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
    insert into exchange.booking_events (booking_id, event, detail) values (b.id, 'completed', 'Closed automatically after ' || h || ' hours.');
  end loop;
  update exchange.bookings set needs_resolution = true where status = 'confirmed' and ends_at < now() - interval '48 hours' and not needs_resolution;
end $$;

-- ---------- pay ----------
create function exchange.log_preparation(p_booking uuid, p_minutes int, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); r int;
begin
  if not exchange_app.is_approved_instructor(me) then perform exchange_app.fail('Preparation time is for approved instructors.', 'forbidden'); end if;
  if p_minutes not between 5 and 240 then perform exchange_app.fail('Enter between 5 and 240 minutes.'); end if;
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_app.fail('Say briefly what you prepared.'); end if;
  if p_booking is not null and not exists (select 1 from exchange.bookings where id = p_booking and instructor_id = me) then perform exchange_app.fail('Session not found.'); end if;
  if (select coalesce(sum(minutes), 0) from exchange.compensation_entries where instructor_id = me and kind = 'preparation' and status = 'estimated' and created_at > now() - interval '7 days') + p_minutes > 1200 then
    perform exchange_app.fail('That is more preparation time than we can record in a week. Please contact LaunchPad.', 'rate_limited'); end if;
  select preparation_rate_cents into r from exchange.platform_settings;
  insert into exchange.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
  values (me, p_booking, 'preparation', p_minutes, r, round(r * p_minutes / 60.0), trim(p_note));
end $$;
-- action: approve | pay | void
create function exchange.admin_update_pay(p_ids uuid[], p_action text, p_reference text default null) returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform exchange_app.need_admin();
  if p_action = 'approve' then
    update exchange.compensation_entries e set status = 'approved', approved_by = auth.uid(), approved_at = now()
    where e.id = any (p_ids) and e.status = 'estimated' and (e.kind <> 'teaching' or exists (select 1 from exchange.bookings b where b.id = e.booking_id and b.closed_at is not null and not b.needs_resolution));
  elsif p_action = 'pay' then
    if nullif(trim(p_reference), '') is null then perform exchange_app.fail('Enter a payment reference.'); end if;
    update exchange.compensation_entries set status = 'paid', paid_at = now(), payment_reference = trim(p_reference) where id = any (p_ids) and status = 'approved';
  elsif p_action = 'void' then
    update exchange.compensation_entries set status = 'void' where id = any (p_ids) and status in ('estimated', 'approved') and kind <> 'teaching';
  else perform exchange_app.fail('Unknown action.'); end if;
  get diagnostics n = row_count;
  if n = 0 then perform exchange_app.fail('Nothing to update. Teaching pay can be approved once its session is closed.'); end if;
  perform exchange_app.audit('pay.' || p_action, 'compensation', null, jsonb_build_object('entries', to_jsonb(p_ids), 'updated', n, 'reference', p_reference));
  return n;
end $$;

-- ---------- custom requests ----------
create function exchange.submit_custom_request(p_skill text, p_software text, p_level exchange.skill_level, p_process text, p_outcome text, p_no_confidential boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); o uuid; v uuid;
begin
  if p_no_confidential is not true then perform exchange_app.fail('Please confirm your request has no confidential information.', 'rules'); end if;
  select m.org_id into o from exchange.organization_members m join exchange.organizations g on g.id = m.org_id where m.user_id = me and m.active and g.status = 'approved';
  if o is null then perform exchange_app.fail('Custom requests use company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if (select count(*) from exchange.custom_requests where user_id = me and status = 'submitted') >= 5 then perform exchange_app.fail('You have five requests waiting. We will answer those first.', 'rate_limited'); end if;
  insert into exchange.custom_requests (user_id, org_id, skill, software, level, process, outcome) values (me, o, trim(p_skill), trim(p_software), p_level, trim(p_process), trim(p_outcome)) returning id into v;
  perform exchange_app.notify_admins('New custom learning request', p_skill, '/admin/requests');
  return v;
end $$;
create function exchange.admin_review_custom_request(p_request uuid, p_approve boolean, p_instructor uuid, p_credits int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare c exchange.custom_requests;
begin
  perform exchange_app.need_admin();
  select * into c from exchange.custom_requests where id = p_request for update;
  if c.id is null or c.status not in ('submitted', 'approved') then perform exchange_app.fail('This request was already closed.'); end if;
  if p_approve then
    if p_instructor is null or not exchange_app.is_approved_instructor(p_instructor) then perform exchange_app.fail('Choose an approved instructor.'); end if;
    if coalesce(p_credits, 0) < 1 then perform exchange_app.fail('Set how many credits the session uses.'); end if;
    update exchange.custom_requests set status = 'approved', instructor_id = p_instructor, credits = p_credits, review_note = coalesce(p_note, ''), reviewed_at = now() where id = c.id;
    perform exchange_app.notify(p_instructor, 'You were matched with a custom request', c.skill, '/app/requests');
  else update exchange.custom_requests set status = 'declined', review_note = coalesce(p_note, ''), reviewed_at = now() where id = c.id; end if;
  perform exchange_app.audit(case when p_approve then 'request.approved' else 'request.declined' end, 'custom_request', c.id::text);
  perform exchange_app.notify(c.user_id, case when p_approve then 'Your learning request is ready to book' else 'Update on your learning request' end, c.skill, '/app/requests');
end $$;

-- ---------- mentorship ----------
create function exchange.mentor_directory() returns table (user_id uuid, full_name text, headline text, bio text, job_title text, industry text, job_function text, education text,
  leadership text, expertise text[], can_teach text[], wants_to_learn text[], topics text[], has_times boolean) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, x.job_title, x.industry, x.job_function, x.education, x.leadership, x.expertise, x.can_teach, x.wants_to_learn, x.mentoring_topics,
    exists (select 1 from exchange.availability_windows w where w.user_id = p.id and w.purpose = 'mentoring' and w.ends_at > now())
  from exchange.professional_profiles x join exchange.profiles p on p.id = x.user_id
  where x.mentoring_enabled and p.status = 'active' and p.id <> auth.uid() and not exchange_app.blocked(p.id) order by p.full_name;
end $$;
create function exchange.request_conversation(p_mentor uuid, p_topic text, p_message text, p_start timestamptz, p_acknowledged boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); v uuid;
begin
  if (select kind from exchange.profiles where id = me) <> 'eic' then perform exchange_app.fail('Career conversations are for students and early-career members.'); end if;
  if p_acknowledged is not true then perform exchange_app.fail('Please confirm the conversation rules.', 'rules'); end if;
  if exchange_app.blocked(p_mentor) or not exists (select 1 from exchange.professional_profiles x join exchange.profiles p on p.id = x.user_id where x.user_id = p_mentor and x.mentoring_enabled and p.status = 'active') then
    perform exchange_app.fail('This person is not taking conversations right now.'); end if;
  if (select count(*) from exchange.mentorship_requests where mentee_id = me and status = 'requested') >= 5 then perform exchange_app.fail('You have five requests waiting for an answer.', 'rate_limited'); end if;
  if not exists (select 1 from exchange.open_slots(p_mentor, 'mentoring', 30) g where g = p_start) then perform exchange_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  insert into exchange.mentorship_requests (mentee_id, mentor_id, topic, message, starts_at, ends_at) values (me, p_mentor, trim(p_topic), coalesce(trim(p_message), ''), p_start, p_start + interval '30 minutes') returning id into v;
  insert into exchange.data_rule_acknowledgments (user_id, mentorship_id, version) select me, v, data_rules_version from exchange.platform_settings;
  perform exchange_app.notify(p_mentor, 'Career conversation request', p_topic, '/app/mentoring');
  return v;
exception when exclusion_violation then perform exchange_app.fail('That time was just taken. Please pick another.', 'slot_taken'); return null;
end $$;
-- action: accept | decline | cancel | complete
create function exchange.update_conversation(p_request uuid, p_action text, p_note text default '', p_meeting_url text default null, p_rating int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); m exchange.mentorship_requests; other uuid;
begin
  select * into m from exchange.mentorship_requests where id = p_request and me in (mentor_id, mentee_id) for update;
  if m.id is null then perform exchange_app.fail('Conversation not found.'); end if;
  other := case when me = m.mentor_id then m.mentee_id else m.mentor_id end;
  if p_action = 'accept' and me = m.mentor_id and m.status = 'requested' and m.starts_at > now() then
    update exchange.mentorship_requests set status = 'accepted', response_note = coalesce(p_note, ''), meeting_url = exchange_app.clean_url(p_meeting_url) where id = m.id;
  elsif p_action = 'decline' and me = m.mentor_id and m.status = 'requested' then
    update exchange.mentorship_requests set status = 'declined', response_note = coalesce(p_note, '') where id = m.id;
  elsif p_action = 'cancel' and m.status in ('requested', 'accepted') then
    update exchange.mentorship_requests set status = 'cancelled', response_note = coalesce(p_note, '') where id = m.id;
  elsif p_action = 'complete' and ((m.status = 'accepted' and m.starts_at <= now()) or m.status = 'completed') then
    update exchange.mentorship_requests set status = 'completed', mentee_rating = case when me = m.mentee_id then coalesce(p_rating, mentee_rating) else mentee_rating end where id = m.id;
    return;
  else perform exchange_app.fail('That is not possible for this conversation.', 'forbidden'); end if;
  perform exchange_app.notify(other, 'Career conversation ' || case p_action when 'accept' then 'accepted' when 'decline' then 'declined' else 'cancelled' end, m.topic, '/app/mentoring');
end $$;

-- ---------- reporting a problem ----------
create function exchange.report_incident(p_kind text, p_description text, p_booking uuid default null, p_mentorship uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); other uuid;
begin
  if p_booking is not null then
    select case when me = learner_id then instructor_id else learner_id end into other from exchange.bookings where id = p_booking and me in (learner_id, instructor_id);
    if other is null then perform exchange_app.fail('Session not found.'); end if;
  elsif p_mentorship is not null then
    select case when me = mentor_id then mentee_id else mentor_id end into other from exchange.mentorship_requests where id = p_mentorship and me in (mentor_id, mentee_id);
    if other is null then perform exchange_app.fail('Conversation not found.'); end if;
  end if;
  insert into exchange.incident_reports (reporter_id, subject_id, booking_id, mentorship_id, kind, description) values (me, other, p_booking, p_mentorship, p_kind, trim(p_description));
  perform exchange_app.notify_admins('Problem reported: ' || replace(p_kind, '_', ' '), left(p_description, 120), '/admin/incidents');
end $$;
create function exchange.admin_update_incident(p_incident uuid, p_status exchange.incident_status, p_resolution text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  if p_status = 'resolved' and length(trim(coalesce(p_resolution, ''))) < 5 then perform exchange_app.fail('Write how this was resolved.'); end if;
  update exchange.incident_reports set status = p_status, resolution = coalesce(p_resolution, resolution), resolved_at = case when p_status = 'resolved' then now() end where id = p_incident;
  perform exchange_app.audit('incident.' || p_status, 'incident', p_incident::text);
end $$;
