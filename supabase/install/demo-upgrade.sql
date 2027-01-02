-- Brings a demonstration installed before 31 December 2026 up to date. It touches only exchange_demo and exchange_demo_app,
-- keeps the loaded curriculum, and puts the fictional people and sessions back to their starting point. Run it as one transaction.
drop policy "visible projects" on exchange_demo.instructor_projects;
create policy "own projects" on exchange_demo.instructor_projects for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create or replace function exchange_demo_app.store_showcase(p_user uuid, p_projects jsonb, p_approaches jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare x jsonb;
begin
  if jsonb_typeof(p_projects) is distinct from 'array' or jsonb_array_length(p_projects) not between 1 and 5 then perform exchange_demo_app.fail('Add between one and five projects.'); end if;
  if jsonb_typeof(p_approaches) is distinct from 'array' or jsonb_array_length(p_approaches) not between 1 and 20 then perform exchange_demo_app.fail('Choose at least one module to teach.'); end if;
  for x in select value from jsonb_array_elements(p_projects) loop
    if length(trim(coalesce(x ->> 'title', ''))) not between 3 and 120 or length(trim(coalesce(x ->> 'summary', ''))) not between 20 and 1000 then
      perform exchange_demo_app.fail('Give each project a name and a sentence or two about what you did.'); end if;
    if trim(coalesce(x ->> 'link', '')) <> '' and (trim(x ->> 'link') !~ '^https://[^\s]+$' or length(trim(x ->> 'link')) > 500) then perform exchange_demo_app.fail('Project links need to start with https:// and be under 500 characters.'); end if;
  end loop;
  for x in select value from jsonb_array_elements(p_approaches) loop
    if not exists (select 1 from exchange_demo.modules m where m.id = (x ->> 'module_id')::uuid and m.status = 'published') then perform exchange_demo_app.fail('That module is not available.'); end if;
    if length(trim(coalesce(x ->> 'title', ''))) not between 5 and 120 or length(trim(coalesce(x ->> 'approach', ''))) not between 40 and 1500 then
      perform exchange_demo_app.fail('For each module, name the skill and describe in a few sentences what it solves and how you would teach it.'); end if;
  end loop;
  delete from exchange_demo.instructor_projects where user_id = p_user;
  insert into exchange_demo.instructor_projects (user_id, title, summary, link, sort)
  select p_user, trim(value ->> 'title'), trim(value ->> 'summary'), trim(coalesce(value ->> 'link', '')), ordinality from jsonb_array_elements(p_projects) with ordinality;
  insert into exchange_demo.teaching_approaches (user_id, module_id, title, approach)
  select distinct on (1, 2) p_user, (value ->> 'module_id')::uuid, trim(value ->> 'title'), trim(value ->> 'approach') from jsonb_array_elements(p_approaches)
  on conflict (user_id, module_id) do update set title = excluded.title, approach = excluded.approach, updated_at = now();
end $$;
drop function exchange_demo.module_instructors(uuid);
create function exchange_demo.module_instructors(p_module uuid) returns table (user_id uuid, full_name text, headline text, bio text, university text, major text,
  graduation_year int, rating numeric, reviews bigint, sessions bigint, skill text, approach text) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, e.university, e.major, e.graduation_year,
    (select round(avg(r.rating), 1) from exchange_demo.session_reviews r join exchange_demo.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange_demo.session_reviews r join exchange_demo.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange_demo.bookings b where b.instructor_id = p.id and b.status = 'completed'), t.title, t.approach
  from exchange_demo.instructor_qualifications q join exchange_demo.profiles p on p.id = q.user_id left join exchange_demo.eic_profiles e on e.user_id = p.id
    left join exchange_demo.teaching_approaches t on t.user_id = p.id and t.module_id = p_module
  where q.module_id = p_module and q.status = 'qualified' and exchange_demo_app.is_approved_instructor(p.id) and not exchange_demo_app.blocked(p.id) and p.id <> auth.uid()
  order by p.full_name;
end $$;
revoke execute on function exchange_demo.module_instructors(uuid) from public, anon;
grant execute on function exchange_demo.module_instructors(uuid) to exchange_demo_member;

-- Problems, not lessons. A professional brings a problem from their work, a student solves it with digital tools the company
-- allows, then teaches how they did it. AI and Excel are areas of student expertise. Before anyone starts on a solution the
-- company's digital limits are written down, the professional confirms them for that problem, and the student can read both.

-- Trims a set of named text answers, drops anything unexpected, and names the first required one that is missing.
create function exchange_demo_app.answers(p jsonb, p_keys text[], p_required text[], p_missing text) returns jsonb language plpgsql stable set search_path = '' as $$
declare k text; v text; r jsonb := '{}';
begin
  foreach k in array p_keys loop
    v := trim(coalesce(p ->> k, ''));
    if length(v) > 1000 then perform exchange_demo_app.fail('One of the answers is too long. Please keep each under 1,000 characters.'); end if;
    if v = '' and k = any (p_required) then perform exchange_demo_app.fail(p_missing); end if;
    r := r || jsonb_build_object(k, v);
  end loop;
  return r;
end $$;

-- ---------- the company's digital limits ----------
alter table exchange_demo.organizations add column digital_limits jsonb not null default '{}' check (jsonb_typeof(digital_limits) = 'object'), add column limits_set_at timestamptz;
create function exchange_demo.set_digital_limits(p_org uuid, p_software text[], p_limits jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare s text[];
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  select array_agg(distinct trim(x)) into s from unnest(p_software) x where length(trim(x)) between 2 and 120;
  if s is null then perform exchange_demo_app.fail('List at least one program your company allows.'); end if;
  update exchange_demo.organizations set approved_software = s, limits_set_at = now(), digital_limits = exchange_demo_app.answers(p_limits,
    array['ai', 'scripts', 'connections', 'results', 'off_limits', 'approver'], array['ai', 'scripts', 'connections', 'results', 'off_limits', 'approver'],
    'Answer every question. If you don''t know yet, write "Not confirmed". It then counts as not allowed.') where id = p_org;
  perform exchange_demo_app.audit('organization.limits_set', 'organization', p_org::text);
end $$;
drop function exchange_demo.update_organization(uuid, text, text, text[]);
create function exchange_demo.update_organization(p_org uuid, p_name text, p_industry text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  update exchange_demo.organizations set name = trim(p_name), industry = coalesce(p_industry, '') where id = p_org;
  perform exchange_demo_app.audit('organization.updated', 'organization', p_org::text);
end $$;

-- The limits are settled in the agreement, before any credits are provided.
create or replace function exchange_demo.admin_update_purchase(p_purchase uuid, p_action text, p_invoice text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare x exchange_demo.credit_purchases;
begin
  perform exchange_demo_app.need_admin();
  select * into x from exchange_demo.credit_purchases where id = p_purchase for update;
  if x.id is null then perform exchange_demo_app.fail('Purchase not found.'); end if;
  if x.status = 'cancelled' then perform exchange_demo_app.fail('This purchase was cancelled.'); end if;
  if p_action = 'invoice' then
    if x.status <> 'requested' then perform exchange_demo_app.fail('This purchase already has an invoice.'); end if;
    if nullif(trim(p_invoice), '') is null then perform exchange_demo_app.fail('Enter the invoice number.'); end if;
    update exchange_demo.credit_purchases set status = 'invoiced', invoice_number = trim(p_invoice) where id = x.id;
  elsif p_action = 'allocate' then
    if x.status = 'requested' then perform exchange_demo_app.fail('Record the invoice before adding credits.'); end if;
    if not exists (select 1 from exchange_demo.organizations where id = x.org_id and limits_set_at is not null) then perform exchange_demo_app.fail('Agree this company''s digital limits before adding credits.', 'no_limits'); end if;
    if x.allocated_at is not null then perform exchange_demo_app.fail('These credits were already added.', 'duplicate'); end if;
    perform exchange_demo_app.ledger(x.org_id, 'purchase', x.credits, 'purchase:' || x.id, null, x.id, x.package_name);
    update exchange_demo.credit_purchases set allocated_at = now() where id = x.id;
    perform exchange_demo_app.notify(m.user_id, x.credits || ' credits added', x.package_name, '/app/company')
      from exchange_demo.organization_members m where m.org_id = x.org_id and m.role = 'admin' and m.active;
  elsif p_action = 'paid' then
    if x.status <> 'invoiced' then perform exchange_demo_app.fail('Only an invoiced purchase can be marked paid.'); end if;
    update exchange_demo.credit_purchases set status = 'paid', paid_at = now() where id = x.id;
  elsif p_action = 'cancel' then
    if x.allocated_at is not null or x.status = 'paid' then perform exchange_demo_app.fail('Credits or payment are already recorded. Use a credit adjustment instead.'); end if;
    update exchange_demo.credit_purchases set status = 'cancelled' where id = x.id;
  else perform exchange_demo_app.fail('Unknown action.'); end if;
  perform exchange_demo_app.audit('purchase.' || p_action, 'purchase', x.id::text, jsonb_build_object('invoice', p_invoice));
exception when unique_violation then perform exchange_demo_app.fail('That invoice number or credit entry already exists.', 'duplicate');
end $$;

drop function exchange_demo.admin_companies();
create function exchange_demo.admin_companies() returns table (id uuid, name text, industry text, status exchange_demo.org_status, people bigint, available int, reserved int, redeemed int, purchased int, created_at timestamptz, approved_software text[], limits jsonb, limits_set_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  return query select o.id, o.name, o.industry, o.status, (select count(*) from exchange_demo.organization_members m where m.org_id = o.id and m.active),
    coalesce(c.available, 0), coalesce(c.reserved, 0), coalesce(c.redeemed, 0), coalesce(c.purchased, 0), o.created_at, o.approved_software, o.digital_limits, o.limits_set_at
  from exchange_demo.organizations o left join exchange_demo.credit_accounts c on c.org_id = o.id order by o.created_at desc;
end $$;

-- ---------- the problem, and the limits as they stood when it was brought ----------
alter table exchange_demo.bookings
  add column problem jsonb not null default '{}' check (jsonb_typeof(problem) = 'object'),
  add column limits jsonb not null default '{}' check (jsonb_typeof(limits) = 'object');
create table exchange_demo.solution_notes (
  booking_id uuid primary key references exchange_demo.bookings (id) on delete cascade,
  note jsonb not null check (jsonb_typeof(note) = 'object'),
  updated_at timestamptz not null default now()
);
alter table exchange_demo.solution_notes enable row level security;
grant select on exchange_demo.solution_notes to exchange_demo_member;
create policy "own solution notes" on exchange_demo.solution_notes for select to exchange_demo_member
  using (exists (select 1 from exchange_demo.bookings b where b.id = booking_id));
-- When the problem is cleared, by the retention period or because someone leaves, everything written about it goes too.
create function exchange_demo_app.clear_problem() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.problem := '{}'; new.limits := '{}';
  delete from exchange_demo.solution_notes where booking_id = new.id;
  return new;
end $$;
create trigger clear_problem before update of objective on exchange_demo.bookings for each row when (new.objective = '' and old.objective <> '') execute function exchange_demo_app.clear_problem();

drop function exchange_demo.create_booking(uuid, uuid, uuid, timestamptz, text, exchange_demo.skill_level, text, boolean, text);
create function exchange_demo.create_booking(p_module uuid, p_custom_request uuid, p_instructor uuid, p_start timestamptz, p_software text,
  p_level exchange_demo.skill_level, p_problem jsonb, p_extra_limit text, p_limits_confirmed boolean, p_acknowledged boolean, p_client_key text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); s exchange_demo.platform_settings; m exchange_demo.organization_members; x exchange_demo.modules; c exchange_demo.custom_requests;
  v uuid; ver uuid; cr int; mins int; ttl text; used int; co exchange_demo.organizations; prob jsonb;
begin
  select id into v from exchange_demo.bookings where learner_id = me and client_key = p_client_key;
  if v is not null then return v; end if; -- the same click, sent twice
  select * into s from exchange_demo.platform_settings;
  select mm.* into m from exchange_demo.organization_members mm join exchange_demo.organizations o on o.id = mm.org_id
    where mm.user_id = me and mm.active and o.status = 'approved' for update of mm;
  if m.id is null then perform exchange_demo_app.fail('Sessions are booked with company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if p_acknowledged is not true then perform exchange_demo_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
  select * into co from exchange_demo.organizations where id = m.org_id;
  if co.limits_set_at is null then perform exchange_demo_app.fail('Your company has not set its digital limits yet. Ask your company administrator to do that first.', 'no_limits'); end if;
  if p_limits_confirmed is not true then perform exchange_demo_app.fail('Please confirm your company''s digital limits for this problem.', 'limits'); end if;
  if not coalesce(trim(p_software) = any (co.approved_software), false) then perform exchange_demo_app.fail('Choose a program your company allows.', 'limits'); end if;
  prob := exchange_demo_app.answers(p_problem, array['slow', 'today', 'result', 'users', 'costly'], array['slow', 'today', 'result'],
    'Say what the problem is, how it is done today, and what a good result looks like.');
  if p_custom_request is not null then
    select * into c from exchange_demo.custom_requests where id = p_custom_request and user_id = me for update;
    if c.id is null or c.status <> 'approved' or c.instructor_id is distinct from p_instructor or c.org_id <> m.org_id then perform exchange_demo_app.fail('This request is not ready to book.'); end if;
    if not exchange_demo_app.is_approved_instructor(p_instructor) then perform exchange_demo_app.fail('That student is not available for this request.'); end if;
    cr := c.credits; mins := c.credits * s.minutes_per_credit; ttl := c.skill;
  else
    select * into x from exchange_demo.modules where id = p_module and status = 'published';
    if x.id is null then perform exchange_demo_app.fail('That area is not open yet.'); end if;
    if not exchange_demo_app.is_approved_instructor(p_instructor) or not exists (select 1 from exchange_demo.instructor_qualifications where user_id = p_instructor and module_id = p_module and status = 'qualified') then
      perform exchange_demo_app.fail('That student is not qualified in this area.'); end if;
    select id into ver from exchange_demo.module_versions where module_id = p_module and is_current;
    cr := x.credits; mins := x.duration_minutes; ttl := x.title;
  end if;
  if p_instructor = me or exchange_demo_app.blocked(p_instructor) then perform exchange_demo_app.fail('That student is not available.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) then perform exchange_demo_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now.'); end if;
  if p_start > now() + make_interval(days => s.max_advance_days) then perform exchange_demo_app.fail('That time is too far ahead.'); end if;
  if not exchange_demo_app.slot_is_open(p_instructor, p_start, mins) then perform exchange_demo_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  if m.credit_limit is not null then
    select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'refund' then -l.amount else 0 end), 0) into used
      from exchange_demo.credit_ledger l join exchange_demo.bookings b on b.id = l.booking_id where b.learner_id = me and b.org_id = m.org_id;
    if used + cr > m.credit_limit then perform exchange_demo_app.fail('This would go over the ' || m.credit_limit || ' credits your company set aside for you.', 'insufficient_credits'); end if;
  end if;
  insert into exchange_demo.bookings (org_id, learner_id, instructor_id, module_id, version_id, custom_request_id, title, software, level, objective, problem, limits, starts_at, ends_at, credits, client_key)
  values (m.org_id, me, p_instructor, p_module, ver, p_custom_request, ttl, trim(p_software), p_level, prob ->> 'slow', prob - 'slow',
    co.digital_limits || jsonb_build_object('programs', co.approved_software, 'extra', left(trim(coalesce(p_extra_limit, '')), 1000)), p_start, p_start + make_interval(mins => mins), cr, p_client_key)
  returning id into v;
  perform exchange_demo_app.ledger(m.org_id, 'reserve', cr, 'booking:' || v || ':0:reserve', v, null, ttl);
  if p_custom_request is not null then update exchange_demo.custom_requests set status = 'booked' where id = c.id; end if;
  insert into exchange_demo.data_rule_acknowledgments (user_id, booking_id, version) values (me, v, s.data_rules_version);
  perform exchange_demo_app.event(v, 'requested');
  perform exchange_demo_app.notify(p_instructor, 'A professional brought you a problem', ttl, '/app/sessions/' || v);
  return v;
exception when exclusion_violation then perform exchange_demo_app.fail('That time was just booked. Please pick another.', 'slot_taken'); return null;
end $$;

-- ---------- the student's note: what they used, how it works and how to change it ----------
create function exchange_demo.save_solution_note(p_booking uuid, p_note jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and instructor_id = me for update;
  if b.id is null or b.status not in ('confirmed', 'delivered', 'completed') then perform exchange_demo_app.fail('This note can''t be changed now.', 'forbidden'); end if;
  if b.status = 'completed' and b.objective = '' then perform exchange_demo_app.fail('This session''s details have been cleared.'); end if;
  insert into exchange_demo.solution_notes (booking_id, note) values (b.id, exchange_demo_app.answers(p_note, array['problem', 'used', 'works', 'change', 'checked', 'watch', 'ask_it'],
    array['problem', 'used', 'works', 'change', 'checked', 'watch'], 'Fill in every part except the last one, which is optional.'))
  on conflict (booking_id) do update set note = excluded.note, updated_at = now();
  if b.status <> 'confirmed' then perform exchange_demo_app.notify(b.learner_id, 'Your solution note was updated', b.title, '/app/sessions/' || b.id); end if;
end $$;
create or replace function exchange_demo.report_session(p_booking uuid, p_outcome text, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; s exchange_demo.platform_settings; mins int;
begin
  select * into s from exchange_demo.platform_settings;
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' then perform exchange_demo_app.fail('This session is not open for an update.'); end if;
  if now() < b.starts_at + interval '10 minutes' then perform exchange_demo_app.fail('You can report this once the session is at least 10 minutes in.'); end if;
  mins := extract(epoch from b.ends_at - b.starts_at) / 60;
  if p_outcome = 'delivered' and me = b.instructor_id then
    if not exists (select 1 from exchange_demo.solution_notes where booking_id = b.id) then perform exchange_demo_app.fail('Fill in the solution note first, so the professional can use the solution without you.', 'note'); end if;
    update exchange_demo.bookings set status = 'delivered', delivered_at = now(), proposed_start = null, proposed_by = null where id = b.id;
    perform exchange_demo_app.notify(b.learner_id, 'Is your problem solved?', 'Read the solution note, then answer two questions to finish.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_learner' and me = b.instructor_id then
    perform exchange_demo_app.settle(b.id, ceil(b.credits * s.no_show_charge_pct / 100.0)::int, round(mins * s.no_show_charge_pct / 100.0)::int, 'no_show_learner', p_note);
    perform exchange_demo_app.notify(b.learner_id, 'You were marked as not attending', 'If this is wrong, open the session and dispute it.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_instructor' and me = b.learner_id then
    update exchange_demo.bookings set status = 'no_show_instructor', needs_resolution = true, status_note = coalesce(p_note, '') where id = b.id;
    perform exchange_demo_app.notify(b.instructor_id, 'You were marked as not attending', 'LaunchPad will review this.', '/app/sessions/' || b.id);
    perform exchange_demo_app.notify_admins('Student no-show reported', b.title, '/admin/sessions');
  else perform exchange_demo_app.fail('You cannot record that outcome.', 'forbidden'); end if;
  perform exchange_demo_app.event(b.id, replace(p_outcome, '_', ' '), p_note);
end $$;

-- ---------- closing: two yeses close a problem ----------
alter table exchange_demo.session_reviews
  add column solved text check (solved in ('yes', 'partly', 'no')),
  add column can_repeat text check (can_repeat in ('yes', 'partly', 'no'));
drop function exchange_demo.submit_review(uuid, int, int, int, int, text);
create function exchange_demo.submit_review(p_booking uuid, p_rating int, p_before int, p_after int, p_minutes_saved int, p_feedback text, p_solved text, p_can_repeat text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; r text;
begin
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_demo_app.fail('You can review a session after it takes place.'); end if;
  r := case when me = b.learner_id then 'learner' else 'instructor' end;
  if r = 'learner' and (coalesce(p_solved, '') not in ('yes', 'partly', 'no') or coalesce(p_can_repeat, '') not in ('yes', 'partly', 'no')) then
    perform exchange_demo_app.fail('Tell us whether the problem is solved and whether you could do it again.'); end if;
  insert into exchange_demo.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback, solved, can_repeat)
  values (b.id, me, r, p_rating, case when r = 'learner' then p_before end, case when r = 'learner' then p_after end, case when r = 'learner' then p_minutes_saved end, coalesce(trim(p_feedback), ''),
    case when r = 'learner' then p_solved end, case when r = 'learner' then p_can_repeat end);
  if r = 'learner' then
    if b.status = 'delivered' then
      perform exchange_demo_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
      perform exchange_demo_app.event(b.id, 'completed');
    end if;
    perform exchange_demo_app.notify(b.instructor_id, case when p_solved = 'yes' and p_can_repeat = 'yes' then 'Problem closed: solved, and they can do it again' else 'You received a review' end, b.title, '/app/sessions/' || b.id);
  end if;
exception when unique_violation then perform exchange_demo_app.fail('You already reviewed this session.', 'duplicate');
end $$;

-- ---------- reports ----------
create or replace function exchange_demo.org_report(p_org uuid, p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g int; r jsonb;
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can see this report.', 'forbidden'); end if;
  select min_group_size into g from exchange_demo.platform_settings;
  with b as (select * from exchange_demo.bookings where org_id = p_org and starts_at >= p_from and starts_at < p_to),
  rv as (select v.* from exchange_demo.session_reviews v join b on b.id = v.booking_id where v.author_role = 'learner'),
  cl as (select * from rv where solved is not null)
  select jsonb_build_object(
    'min_group', g,
    'employees', (select count(*) from exchange_demo.organization_members where org_id = p_org and active),
    'participants', (select count(distinct learner_id) from b where status in ('confirmed', 'delivered', 'completed')),
    'completed', (select count(*) from b where status = 'completed'), 'upcoming', (select count(*) from b where status in ('requested', 'confirmed') and starts_at > now()),
    'hours', (select coalesce(round(sum(extract(epoch from ends_at - starts_at)) / 3600, 1), 0) from b where status = 'completed'),
    'by_module', (select coalesce(jsonb_agg(jsonb_build_object('title', title, 'sessions', n, 'credits', c) order by n desc), '[]') from (select title, count(*) n, sum(credits) c from b where status = 'completed' and module_id is not null group by title) z),
    'reviewers', (select count(distinct author_id) from rv),
    'satisfaction', case when (select count(distinct author_id) from rv) >= g then (select round(avg(rating), 1) from rv) end,
    'confidence_before', case when (select count(distinct author_id) from rv where confidence_before is not null) >= g then (select round(avg(confidence_before), 1) from rv) end,
    'confidence_after', case when (select count(distinct author_id) from rv where confidence_after is not null) >= g then (select round(avg(confidence_after), 1) from rv) end,
    'minutes_saved', case when (select count(distinct author_id) from rv where minutes_saved_weekly is not null) >= g then (select round(avg(minutes_saved_weekly)) from rv) end,
    'solved_rate', case when (select count(distinct author_id) from cl) >= g then (select round(100.0 * count(*) filter (where solved = 'yes') / count(*)) from cl) end,
    'repeat_rate', case when (select count(distinct author_id) from cl) >= g then (select round(100.0 * count(*) filter (where can_repeat = 'yes') / count(*)) from cl) end
  ) into r;
  return r;
end $$;
create or replace function exchange_demo.founder_metrics(p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform exchange_demo_app.need_admin();
  with s as (select * from exchange_demo.platform_settings),
  b as (select * from exchange_demo.bookings where starts_at >= p_from and starts_at < p_to),
  price as ( -- what each company paid per credit, on average, across allocated purchases
    select o.id as org_id, coalesce((select sum(amount_cents)::numeric / nullif(sum(credits), 0) from exchange_demo.credit_purchases c where c.org_id = o.id and c.allocated_at is not null), 0) as cents from exchange_demo.organizations o),
  l as (select * from exchange_demo.credit_ledger where created_at >= p_from and created_at < p_to),
  earned as (select coalesce(round(sum((case l.kind when 'redeem' then l.amount when 'refund' then -l.amount else 0 end) * price.cents)), 0) as cents from l join price on price.org_id = l.org_id),
  pay as (select * from exchange_demo.compensation_entries where created_at >= p_from and created_at < p_to and status <> 'void'
          and (kind <> 'teaching' or exists (select 1 from exchange_demo.bookings x where x.id = booking_id and x.closed_at is not null))),
  x as (select coalesce(sum(amount_cents), 0) as cents from exchange_demo.delivery_expenses where incurred_on >= p_from::date and incurred_on < p_to::date),
  done as (select count(*) as n from b where status = 'completed'),
  comp as (select coalesce(sum(amount_cents), 0) as cents from pay),
  rep as (select learner_id, count(*) as n from exchange_demo.bookings where status = 'completed' and starts_at < p_to group by learner_id)
  select jsonb_build_object(
    'companies', (select count(*) from exchange_demo.organizations where status = 'approved'),
    'companies_pending', (select count(*) from exchange_demo.organizations where status = 'pending'),
    'active_professionals', (select count(distinct learner_id) from b where status in ('confirmed', 'delivered', 'completed')),
    'approved_instructors', (select count(distinct user_id) from exchange_demo.instructor_qualifications where status = 'qualified'),
    'credits_purchased', (select coalesce(sum(amount), 0) from l where kind = 'purchase'),
    'credits_redeemed', (select coalesce(sum(case kind when 'redeem' then amount when 'refund' then -amount else 0 end), 0) from l),
    'credits_outstanding', (select coalesce(sum(available + reserved), 0) from exchange_demo.credit_accounts),
    'sessions_completed', (select n from done),
    'teaching_hours', (select coalesce(round(sum(extract(epoch from ends_at - starts_at)) / 3600, 1), 0) from b where status = 'completed'),
    'learners', (select count(*) from rep), 'repeat_learners', (select count(*) from rep where n > 1),
    'closing_answers', (select count(*) from exchange_demo.session_reviews where solved is not null and created_at >= p_from and created_at < p_to),
    'problems_closed', (select count(*) from exchange_demo.session_reviews where solved = 'yes' and can_repeat = 'yes' and created_at >= p_from and created_at < p_to),
    'learner_rating', (select round(avg(rating), 1) from exchange_demo.session_reviews where author_role = 'learner' and created_at >= p_from and created_at < p_to),
    'instructor_rating', (select round(avg(rating), 1) from exchange_demo.session_reviews where author_role = 'instructor' and created_at >= p_from and created_at < p_to),
    'mentorship_requests', (select count(*) from exchange_demo.mentorship_requests where created_at >= p_from and created_at < p_to),
    'mentorship_completed', (select count(*) from exchange_demo.mentorship_requests where status = 'completed' and starts_at >= p_from and starts_at < p_to),
    'cash_collected_cents', (select coalesce(sum(amount_cents), 0) from exchange_demo.credit_purchases where status = 'paid' and paid_at >= p_from and paid_at < p_to),
    'invoiced_unpaid_cents', (select coalesce(sum(amount_cents), 0) from exchange_demo.credit_purchases where status = 'invoiced'),
    'earned_cents', (select cents from earned),
    'unearned_cents', (select coalesce(round(sum((c.available + c.reserved) * price.cents)), 0) from exchange_demo.credit_accounts c join price on price.org_id = c.org_id),
    'compensation_cents', (select cents from comp),
    'compensation_by_status', (select coalesce(jsonb_object_agg(status, c), '{}') from (select status, sum(amount_cents) c from pay group by status) z),
    'expenses_cents', (select cents from x),
    'admin_cost_cents', (select n from done) * (select admin_cost_per_session_cents from s),
    'contribution_cents', (select cents from earned) - (select cents from comp) - (select cents from x) - (select n from done) * (select admin_cost_per_session_cents from s),
    'open_incidents', (select count(*) from exchange_demo.incident_reports where status <> 'resolved'),
    'needs_resolution', (select count(*) from exchange_demo.bookings where needs_resolution),
    'applications_waiting', (select count(*) from exchange_demo.instructor_applications where status = 'submitted'),
    'qualifications_waiting', (select count(*) from exchange_demo.instructor_qualifications where status = 'pending_review'),
    'requests_waiting', (select count(*) from exchange_demo.custom_requests where status = 'submitted'),
    'purchases_waiting', (select count(*) from exchange_demo.credit_purchases where status = 'requested' or (status in ('invoiced', 'paid') and allocated_at is null)),
    'leads_new', (select count(*) from exchange_demo.demo_requests where status = 'new')
  ) into r;
  return r;
end $$;
create or replace function exchange_demo.whoami() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'kind', p.kind, 'status', p.status, 'full_name', p.full_name, 'timezone', p.timezone,
    'onboarded', p.onboarded_at is not null, 'is_admin', exchange_demo_app.is_admin(),
    'instructor', coalesce((select a.status::text from exchange_demo.instructor_applications a where a.user_id = p.id), 'none'),
    'org', (select jsonb_build_object('id', o.id, 'name', o.name, 'status', o.status, 'role', m.role, 'member_id', m.id,
              'credit_limit', m.credit_limit, 'approved_software', o.approved_software, 'limits', o.digital_limits, 'limits_set_at', o.limits_set_at)
            from exchange_demo.organization_members m join exchange_demo.organizations o on o.id = m.org_id where m.user_id = p.id and m.active),
    'unread', (select count(*) from exchange_demo.notifications n where n.user_id = p.id and n.read_at is null))
  from exchange_demo.profiles p where p.id = auth.uid() $$;
create or replace function exchange_demo.public_settings() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('environment', environment, 'minutes_per_credit', minutes_per_credit, 'instructor_rate_cents', instructor_rate_cents,
    'cancel_free_hours', cancel_free_hours, 'late_cancel_charge_pct', late_cancel_charge_pct, 'no_show_charge_pct', no_show_charge_pct,
    'min_notice_hours', min_notice_hours, 'max_advance_days', max_advance_days, 'auto_complete_hours', auto_complete_hours,
    'data_rules_version', data_rules_version, 'min_group_size', min_group_size) from exchange_demo.platform_settings $$;
create or replace function exchange_demo.submit_demo_request(p_name text, p_email text, p_company text, p_role text, p_size text, p_message text, p_website text default '')
returns void language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(p_website, '') <> '' then return; end if; -- hidden field: only bots fill it
  if (select environment from exchange_demo.platform_settings) = 'demo' then perform exchange_demo_app.fail('This is the demonstration site, so nothing was sent.', 'demo'); end if;
  if (select count(*) from exchange_demo.demo_requests where lower(email) = lower(p_email) and created_at > now() - interval '1 day') >= 3
     or (select count(*) from exchange_demo.demo_requests where created_at > now() - interval '1 day') >= 200 then
    perform exchange_demo_app.fail('We already have your request. We will be in touch.', 'rate_limited');
  end if;
  insert into exchange_demo.demo_requests (full_name, email, company, role, team_size, message)
  values (trim(p_name), trim(p_email), trim(p_company), coalesce(p_role, ''), coalesce(p_size, ''), coalesce(p_message, ''));
  perform exchange_demo_app.notify_admins('New pilot request', trim(p_company), '/admin/leads');
end $$;

-- ---------- the practice session, scored on seven lines with no written exercises ----------
alter table exchange_demo.module_versions alter column lesson_standard set default
  '{"scores": ["Data rules", "Accuracy", "Understanding the problem", "Working within the limits", "Solving it", "Teaching how", "Handing it over"], "exercises": []}';
update exchange_demo.module_versions set lesson_standard = default;

-- ---------- modules become areas of student expertise ----------
update exchange_demo.modules set audience = 'Any professional', skill_level = 'Any level',
  summary = 'Bring a problem that takes too long to write, read or sort through. A student who is strong in AI solves it with tools your company allows, then teaches you how they did it.',
  objectives = array['Writing the same kind of update, email or summary every week', 'Finding answers in long documents', 'Turning rough notes into something others can use', 'Sorting or comparing a lot of text by hand']
  where slug = 'ai-workplace-productivity';
update exchange_demo.modules set audience = 'Any professional', skill_level = 'Any level',
  summary = 'Bring a problem with spreadsheets, reports or repeated steps. A student who is strong in Excel and automation solves it with tools your company allows, then teaches you how they did it.',
  objectives = array['Copying the same files into one report', 'Totals that never match', 'Exports that need cleaning every time', 'Steps you repeat by hand each week']
  where slug = 'excel-workflow-automation';

-- ---------- the same words everywhere: messages people read say problems and practice sessions ----------
do $$ declare f record; w text[]; d text; begin
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange_demo' and p.prolang = (select oid from pg_language where lanname = 'plpgsql') loop
    d := pg_get_functiondef(f.oid);
    foreach w slice 1 in array array[
      ['practice lesson', 'practice session'],
      ['Your instructor could not take this session', 'The student could not take this problem'],
      ['Your instructor is not available then.', 'The student is not available then.'],
      ['You are qualified to teach', 'You are qualified to take problems'],
      ['A teaching qualification was withdrawn', 'A qualification was withdrawn'],
      ['You can add teaching times once', 'You can add your hours once'],
      ['Choose at least one module to teach.', 'Choose at least one area of expertise.'],
      ['That module is not available.', 'That area is not open yet.'],
      ['For each module, name the skill and describe in a few sentences what it solves and how you would teach it.', 'For each area, name what you are good at and describe in a few sentences the problems you can solve.'],
      ['New custom learning request', 'New problem to match'],
      ['Your learning request is ready to book', 'We found a student for your problem'],
      ['Update on your learning request', 'Update on your problem'],
      ['You were matched with a custom request', 'You were matched with a problem'],
      ['Choose an approved instructor.', 'Choose an approved student.'],
      ['This instructor was scored', 'This student was scored'],
      ['The instructor needs to pass', 'The student needs to pass'],
      ['that the instructor passed', 'that the student passed'],
      ['means the instructor cannot', 'means the student cannot'],
      ['Tell the instructor what', 'Tell the student what'],
      ['LaunchPad approves instructors first.', 'LaunchPad approves students first.'],
      ['New instructor application', 'New student application']] loop
      d := replace(d, w[1], w[2]);
    end loop;
    if d <> pg_get_functiondef(f.oid) then execute d; end if;
  end loop;
end $$;

-- ---------- who may call what ----------
revoke execute on function exchange_demo_app.answers(jsonb, text[], text[], text), exchange_demo_app.clear_problem() from public, anon, exchange_demo_member;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange_demo'
    and p.proname in ('set_digital_limits', 'update_organization', 'admin_companies', 'create_booking', 'save_solution_note', 'submit_review') loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to exchange_demo_member', f.sig);
  end loop;
end $$;

-- Demonstration data: every person, company and number here is fictional.
-- Run after the migrations, on a copy used ONLY for the demonstration. Running it again resets the demonstration.
-- It removes only accounts ending in @demo.launchpad.example, and refuses to run where Exchange holds real people.
create or replace function exchange_demo_app.reset_demo() returns text language plpgsql security definer set search_path = '' as $$
declare
  pw text := extensions.crypt('Fictional-walkthrough-2027', extensions.gen_salt('bf'));
  r record; org uuid; ai uuid; xl uuid; aiv uuid; xlv uuid; b uuid; at timestamptz; pay exchange_demo.pay_status; n int := 0; q uuid;
  today timestamptz := date_trunc('day', now() at time zone 'America/New_York') at time zone 'America/New_York';
  id_of jsonb := '{}';
  member_role constant text := 'exchange_demo_member';
begin
  if exists (select 1 from exchange_demo.profiles p join auth.users u on u.id = p.id where u.email is null or u.email not like '%@demo.launchpad.example') then
    raise exception 'Exchange holds real accounts here. The demonstration needs its own copy.';
  end if;
  update exchange_demo.platform_settings set environment = 'demo', admin_cost_per_session_cents = 500;

  truncate exchange_demo.audit_log, exchange_demo.delivery_expenses, exchange_demo.demo_requests, exchange_demo.notifications, exchange_demo.incident_reports, exchange_demo.mentorship_requests,
    exchange_demo.compensation_entries, exchange_demo.credit_ledger, exchange_demo.credit_accounts, exchange_demo.credit_purchases, exchange_demo.session_reviews, exchange_demo.practical_reviews,
    exchange_demo.assessment_attempts, exchange_demo.data_rule_acknowledgments, exchange_demo.booking_events, exchange_demo.solution_notes, exchange_demo.bookings, exchange_demo.module_suggestions, exchange_demo.custom_requests,
    exchange_demo.availability_windows, exchange_demo.teaching_evaluations, exchange_demo.instructor_qualifications, exchange_demo.instructor_applications,
    exchange_demo.organization_invites, exchange_demo.organization_members, exchange_demo.organizations, exchange_demo.user_blocks, exchange_demo.platform_admins,
    exchange_demo.professional_profiles, exchange_demo.eic_profiles, exchange_demo.profiles cascade;
  delete from auth.users where email like '%@demo.launchpad.example';

  -- ---------- people ----------
  for r in select * from (values
    ('founder', 'professional', 'Jordan Ellis', 'LaunchPad founder', 'Runs the company pilots.'),
    ('priya', 'professional', 'Priya Raman', 'Learning and development lead, Northwind Devices', 'Helps the R&D and operations teams get their digital problems solved.'),
    ('daniel', 'professional', 'Daniel Osei', 'Vice President, Medical Device R&D', 'Twenty-two years building device teams, from bench engineer to vice president.'),
    ('elena', 'professional', 'Elena Vasquez', 'Director of Quality, Northwind Devices', 'Leads quality systems for two product lines and enjoys coaching first-time managers.'),
    ('marcus', 'professional', 'Marcus Hill', 'Senior Operations Manager', 'Keeps three assembly lines supplied and on schedule.'),
    ('ruth', 'professional', 'Ruth Abrams', 'Finance Manager, R&D programs', 'Budgets, forecasts and a great many spreadsheets.'),
    ('tom', 'professional', 'Tom Nakamura', 'Program Manager', 'Runs cross-functional product launches.'),
    ('maya', 'eic', 'Maya Chen', 'Biomedical engineering student', 'Peer tutor who likes turning a messy task into a clear set of steps.'),
    ('andre', 'eic', 'Andre Williams', 'Industrial engineering student', 'Built the reporting workbook for his campus logistics club and has taught it to three new teams.'),
    ('sofia', 'eic', 'Sofia Marino', 'Information systems graduate', 'Former help desk lead. Patient, organized and curious about finance.'),
    ('leah', 'eic', 'Leah Brooks', 'Statistics student and lab assistant', 'Keeps three years of lab data tidy and likes explaining how.'),
    ('noah', 'eic', 'Noah Patel', 'Supply chain student', 'Runs the stock list for a campus food pantry.')
  ) v(k, kind, name, head, bio) loop
    id_of := id_of || jsonb_build_object(r.k, gen_random_uuid());
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', (id_of ->> r.k)::uuid, 'authenticated', member_role, r.k || '@demo.launchpad.example', pw, now(),
      '{"provider":"email","providers":["email"]}', jsonb_build_object('full_name', r.name, 'kind', r.kind), now() - interval '75 days', now(), '', '', '', '');
    insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (id_of ->> r.k, (id_of ->> r.k)::uuid, jsonb_build_object('sub', id_of ->> r.k, 'email', r.k || '@demo.launchpad.example', 'email_verified', true), 'email', now(), now(), now());
    update exchange_demo.profiles set headline = r.head, bio = r.bio, onboarded_at = now() - interval '74 days', created_at = now() - interval '75 days' where id = (id_of ->> r.k)::uuid;
  end loop;
  -- In a project shared with the Career Hub, its sign-up step also makes Hub records for these fictional people. Remove them.
  if to_regclass('public.milestone_tasks') is not null then
    execute 'delete from public.milestones where user_id = any ($1)' using (select array_agg(value::uuid) from jsonb_each_text(id_of));
    execute 'delete from public.profiles where id = any ($1)' using (select array_agg(value::uuid) from jsonb_each_text(id_of));
  end if;
  insert into exchange_demo.platform_admins (user_id) values ((id_of ->> 'founder')::uuid);

  update exchange_demo.professional_profiles p set job_title = v.title, industry = 'Medical devices', job_function = v.fn, education = v.edu, leadership = v.lead, expertise = v.ex, can_teach = v.teach, wants_to_learn = v.learn,
    mentoring_enabled = v.topics <> '{}', mentoring_topics = v.topics
  from (values
    ('daniel', 'Vice President, R&D', 'Research and development', 'MS, Biomedical Engineering', 'Vice president', array['Medical devices', 'Design controls', 'Team building'], array['Career paths in R&D', 'Presenting to executives'], array['Prompt writing', 'Meeting summaries with AI'], array['Career paths', 'Leadership', 'Interviewing']),
    ('elena', 'Director of Quality', 'Quality', 'BS, Chemical Engineering', 'Director', array['Quality systems', 'Audits', 'Coaching new managers'], array['Working in regulated industries'], array['Power Query', 'Trend charts'], array['Regulated industries', 'First job advice']),
    ('marcus', 'Senior Operations Manager', 'Operations', 'BS, Supply Chain Management', 'Manager', array['Production planning', 'Lean'], array['Supply chain careers'], array['Combining weekly reports', 'AI for email'], array['Supply chain careers', 'Internships']),
    ('ruth', 'Finance Manager', 'Finance', 'MBA', 'Manager', array['Budgeting', 'Forecasting'], array['Finance for engineers'], array['Refreshable summaries'], array[]::text[]),
    ('tom', 'Program Manager', 'Project management', 'BA, Economics', 'Team lead', array['Launch planning', 'Facilitation'], array['Running good meetings'], array['Prompt templates'], array[]::text[]),
    ('priya', 'Learning and Development Lead', 'Human resources', 'MA, Organizational Psychology', 'Manager', array['Learning programs'], array['Resume reviews'], array['AI for training plans'], array[]::text[])
  ) v(k, title, fn, edu, lead, ex, teach, learn, topics) where p.user_id = (id_of ->> v.k)::uuid;
  update exchange_demo.eic_profiles e set university = v.uni, major = v.major, graduation_year = extract(year from now())::int + v.y, interests = v.ints, career_aspirations = v.asp, can_teach = v.teach, wants_to_learn = v.learn
  from (values
    ('maya', 'Example State University', 'Biomedical Engineering', 1, array['Medical devices', 'R&D'], 'Lead a device design team.', array['AI writing tools', 'Prompt templates'], array['Design controls', 'Interviewing']),
    ('andre', 'Example Institute of Technology', 'Industrial Engineering', 2, array['Operations', 'Supply chain'], 'Run operations for a manufacturer.', array['Excel', 'Power Query'], array['Leading a team']),
    ('sofia', 'Example City College', 'Information Systems', 0, array['Finance', 'Analytics'], 'Become a financial systems analyst.', array['Excel', 'AI writing tools'], array['Corporate finance']),
    ('leah', 'Example State University', 'Statistics', 1, array['Research', 'Quality'], 'Work in clinical data.', array['Excel', 'Charts'], array['Regulated industries']),
    ('noah', 'Example City College', 'Supply Chain Management', 1, array['Operations'], 'Plan supply for a hospital network.', array['Excel'], array['Negotiation'])
  ) v(k, uni, major, y, ints, asp, teach, learn) where e.user_id = (id_of ->> v.k)::uuid;

  -- ---------- company and credits ----------
  insert into exchange_demo.organizations (name, industry, status, approved_software, digital_limits, limits_set_at, created_by, created_at)
  values ('Northwind Devices', 'Medical devices', 'approved', array['Microsoft Copilot', 'Excel for Microsoft 365 (Windows)', 'Claude'], jsonb_build_object(
    'ai', 'Microsoft Copilot and Claude, with company accounts only. Nothing about customers, patients or unreleased products.', 'scripts', 'Only with approval', 'connections', 'No',
    'results', 'In company Microsoft 365 folders. Nothing goes outside the company.', 'off_limits', 'Patient information, quality records and anything under audit.', 'approver', 'The IT service desk'),
    now() - interval '69 days', (id_of ->> 'priya')::uuid, now() - interval '70 days') returning id into org;
  insert into exchange_demo.organization_members (org_id, user_id, role, joined_at) select org, (id_of ->> k)::uuid, case when k = 'priya' then 'admin' else 'employee' end::exchange_demo.org_role, now() - interval '68 days'
  from unnest(array['priya', 'daniel', 'elena', 'marcus', 'ruth', 'tom']) k;
  update exchange_demo.organization_members set credit_limit = 8 where org_id = org and user_id = (id_of ->> 'tom')::uuid;
  insert into exchange_demo.organization_invites (org_id, email, invited_by) values (org, 'new.colleague@northwind.example', (id_of ->> 'priya')::uuid);
  insert into exchange_demo.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, invoice_number, requested_by, allocated_at, paid_at, created_at)
  select org, id, name, credits, price_cents, 'paid', 'DEMO-1001', (id_of ->> 'priya')::uuid, now() - interval '62 days', now() - interval '45 days', now() - interval '64 days' from exchange_demo.credit_packages where credits = 40 order by sort limit 1 returning id into q;
  insert into exchange_demo.credit_ledger (org_id, kind, amount, purchase_id, idempotency_key, note, created_at) values (org, 'purchase', 40, q, 'demo:purchase', 'Standard Package', now() - interval '62 days');
  insert into exchange_demo.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, requested_by, created_at)
  select org, id, name, credits, price_cents, 'requested', (id_of ->> 'priya')::uuid, now() - interval '1 day' from exchange_demo.credit_packages where credits = 20 order by sort limit 1;

  -- ---------- instructors ----------
  select m.id, v.id into ai, aiv from exchange_demo.modules m join exchange_demo.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'ai-workplace-productivity';
  select m.id, v.id into xl, xlv from exchange_demo.modules m join exchange_demo.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'excel-workflow-automation';
  insert into exchange_demo.instructor_applications (user_id, motivation, experience, module_ids, status, review_note, reviewed_by, reviewed_at, created_at)
  select (id_of ->> k)::uuid, 'I like helping people who are great at their job get comfortable with a new tool.', 'Two years of peer tutoring, and I use these tools every week in class projects.',
    case k when 'maya' then array[ai] when 'andre' then array[xl] else array[ai, xl] end, 'approved', 'Welcome to the pilot.', (id_of ->> 'founder')::uuid, now() - interval '66 days', now() - interval '70 days'
  from unnest(array['maya', 'andre', 'sofia']) k;
  insert into exchange_demo.instructor_applications (user_id, motivation, experience, module_ids, created_at) values ((id_of ->> 'leah')::uuid,
    'I fix spreadsheets for new lab assistants every term and show them how, and I would like to do that for people outside the lab.', 'Three years as a lab assistant, and I run a short Excel evening for my department.', array[xl], now() - interval '1 day');
  update exchange_demo.instructor_applications set rules_version = '2026-12-draft', rules_agreed_at = created_at;
  insert into exchange_demo.instructor_resumes (user_id, file_name, content_base64, uploaded_at) select user_id, 'sample-resume.pdf', exchange_demo_app.sample_resume(), created_at from exchange_demo.instructor_applications;
  insert into exchange_demo.instructor_projects (user_id, title, summary, link, sort) select (id_of ->> k)::uuid, t, w, l, n2 from (values
    ('maya', 'Lab notes to weekly update', 'I built a set of prompts that turns rough lab notes into a one-page update my supervisor can read in two minutes, with a checklist for catching invented numbers.', 'https://example.com/fictional-lab-update', 1),
    ('maya', 'Interview practice partner', 'A reusable prompt that plays an interviewer for a device company and gives feedback. Twelve classmates have used it.', '', 2),
    ('andre', 'Campus logistics report', 'A workbook that combines weekly delivery files from four buildings and refreshes with one button. It replaced an afternoon of copying.', 'https://example.com/fictional-logistics', 1),
    ('sofia', 'Help desk trend tracker', 'I turned a year of messy ticket exports into a refreshable summary that showed which problems kept coming back.', 'https://example.com/fictional-help-desk', 1),
    ('sofia', 'Club budget workbook', 'A budget that checks itself against bank exports and flags anything that does not match.', '', 2),
    ('leah', 'Three years of lab readings', 'I cleaned readings kept by nine different people into one table, wrote down the rules I used, and built the charts our lab now shows visitors.', 'https://example.com/fictional-lab-readings', 1),
    ('leah', 'Department Excel evening', 'A one-hour evening where people bring a boring task and leave with a faster way to do it. I have run it five times.', '', 2)) v(k, t, w, l, n2);
  insert into exchange_demo.teaching_approaches (user_id, module_id, title, approach) select (id_of ->> k)::uuid, m, t, w from (values
    ('maya', ai, 'Turning rough notes into a clear update', 'Good for status updates, meeting summaries and long emails. I build a prompt around the update you need, test it on made-up notes, and show you why it works and where it can go wrong.'),
    ('andre', xl, 'Turning weekly files into one report that refreshes', 'Good if you copy and paste the same files every week or month. I build a report that picks up new files by itself, then show you each step so you can change it when your files change.'),
    ('sofia', xl, 'Cleaning up a messy export so you can trust it', 'Good for exports with mixed dates, blanks and duplicates. You tell me what usually goes wrong. I build the steps that fix it, with a check on the totals, and show you how to add your own.'),
    ('sofia', ai, 'Getting reliable answers from a long document', 'Good for policies, manuals and reports. I set up questions that make the tool quote the page it used, and show you how to check each answer and write new ones.'),
    ('leah', xl, 'Fixing data that many people typed in', 'Good for shared lists and logs. You describe the mess in general terms. I build the fixes on a made-up list shaped like yours, and show you how to run them again.')) v(k, m, t, w);
  insert into exchange_demo.instructor_qualifications (user_id, module_id, version_id, status, test_score, rubric_score, verified_by, verified_at) values
    ((id_of ->> 'maya')::uuid, ai, aiv, 'qualified', 100, 91, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'andre')::uuid, xl, xlv, 'qualified', 92, 84, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'sofia')::uuid, xl, xlv, 'qualified', 92, 81, (id_of ->> 'founder')::uuid, now() - interval '58 days'),
    ((id_of ->> 'sofia')::uuid, ai, aiv, 'pending_review', 92, null, null, null);
  insert into exchange_demo.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes, created_at)
  select (id_of ->> k)::uuid, m, (id_of ->> 'founder')::uuid, '{"Data rules":4,"Accuracy":3,"Solving it":4,"Teaching how":3}', p, t, now() - interval '60 days' from (values
    ('maya', ai, 91, 'Solved it within every limit. Ask one more question before you start building.'), ('andre', xl, 84, 'Strong solution. Say why you chose each tool as you go.'), ('sofia', xl, 81, 'Good questions at the start. Leave more time for handing it over.')) v(k, m, p, t);
  insert into exchange_demo.availability_windows (user_id, purpose, starts_at, ends_at)
  select (id_of ->> v.k)::uuid, v.p::exchange_demo.availability_purpose, today + make_interval(days => d, hours => v.h), today + make_interval(days => d, hours => v.h + v.len)
  from (values ('maya', 'teaching', 12, 6, 0), ('andre', 'teaching', 10, 5, 0), ('sofia', 'teaching', 15, 5, 1), ('daniel', 'mentoring', 16, 2, 1), ('elena', 'mentoring', 12, 1, 0), ('marcus', 'mentoring', 8, 2, 2)) v(k, p, h, len, skip),
    generate_series(1, 28) d where extract(isodow from today + make_interval(days => d)) < 6 and (v.skip = 0 or d % (v.skip + 1) = 0);

  -- ---------- sessions: days from today, hour, learner, instructor, module, outcome ----------
  for r in select * from (values
    (-52, 13, 'daniel', 'maya', 'ai', 'completed', 'paid', 5, 2, 4, 45, 'Practical from the first minute. I used it on my real notes the next day.'),
    (-48, 11, 'marcus', 'andre', 'xl', 'completed', 'paid', 5, 2, 5, 60, 'It works, and I understand every step well enough to change it.'),
    (-40, 16, 'elena', 'sofia', 'xl', 'completed', 'paid', 4, 3, 4, 30, 'Very useful. One of my exports still needs a fix, so I will book again.'),
    (-33, 14, 'tom', 'maya', 'ai', 'completed', 'paid', 5, 3, 5, 40, 'The review checklist alone was worth the hour.'),
    (-26, 12, 'ruth', 'andre', 'xl', 'completed', 'approved', 4, 3, 5, 90, 'Finally a refresh button instead of an afternoon of copy and paste.'),
    (-19, 13, 'marcus', 'maya', 'ai', 'completed', 'approved', 4, 2, 4, 25, 'They asked good questions before starting.'),
    (-12, 16, 'daniel', 'sofia', 'xl', 'completed', 'estimated', 5, 2, 4, 35, 'Patient and well prepared.'),
    (-6, 13, 'tom', 'andre', 'xl', 'no_show_learner', 'estimated', null, null, null, null, 'The professional did not join.'),
    (-2, 14, 'elena', 'maya', 'ai', 'delivered', 'estimated', null, null, null, null, ''),
    (-1, 11, 'ruth', 'maya', 'ai', 'disputed', 'estimated', null, null, null, null, 'The call dropped after 25 minutes and we could not reconnect.'),
    (3, 14, 'daniel', 'maya', 'ai', 'confirmed', 'estimated', null, null, null, null, ''),
    (5, 12, 'marcus', 'andre', 'xl', 'confirmed', 'estimated', null, null, null, null, ''),
    (8, 13, 'tom', 'maya', 'ai', 'requested', null, null, null, null, null, '')
  ) v(d, h, learner, teacher, m, st, pay, rating, before, after, saved, words) loop
    n := n + 1; at := today + make_interval(days => r.d, hours => r.h);
    -- keep sample sessions on weekdays
    if extract(isodow from at) = 6 then at := at - interval '1 day' * case when r.d < 0 then 1 else -2 end; elsif extract(isodow from at) = 7 then at := at + interval '1 day' * case when r.d < 0 then -2 else 1 end; end if;
    insert into exchange_demo.bookings (org_id, learner_id, instructor_id, module_id, version_id, title, software, level, objective, problem, limits, starts_at, ends_at, credits, status, needs_resolution, meeting_url, status_note, settlement_no, delivered_at, closed_at, created_at)
    select org, (id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid, m.id, case r.m when 'ai' then aiv else xlv end, m.title, case r.m when 'ai' then 'Microsoft Copilot' else 'Excel for Microsoft 365 (Windows)' end, 'beginner',
      case r.m when 'ai' then 'I rewrite rough meeting notes into a weekly update, and it takes me an hour.' else 'I copy five weekly files into one report by hand.' end,
      case r.m when 'ai' then jsonb_build_object('today', 'Every Friday I read my notes twice and type the update from scratch.', 'result', 'A clear one-page draft I can check and send in ten minutes.', 'users', 'My leadership team', 'costly', 'A wrong date or an invented decision')
        else jsonb_build_object('today', 'Each Monday I open five files and paste them under each other.', 'result', 'One report that picks up the new files and has totals I can trust.', 'users', 'The operations review', 'costly', 'A missing file that nobody notices') end,
      (select digital_limits || jsonb_build_object('programs', approved_software, 'extra', '') from exchange_demo.organizations where id = org),
      at, at + interval '60 minutes', 2, r.st::exchange_demo.booking_status, r.st = 'disputed', case when r.st <> 'requested' then 'https://meet.example.com/fictional-session-' || n end,
      case when r.st in ('no_show_learner', 'disputed') then r.words else '' end, case when r.st in ('completed', 'no_show_learner') then 1 else 0 end,
      case when r.st in ('completed', 'delivered') then at + interval '65 minutes' end, case when r.st in ('completed', 'no_show_learner') then at + interval '1 day' end, at - interval '6 days'
    from exchange_demo.modules m where m.id = case r.m when 'ai' then ai else xl end returning id into b;
    insert into exchange_demo.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'reserve', 2, b, 'booking:' || b || ':0:reserve', title, least(at - interval '6 days', now()) from exchange_demo.bookings where id = b;
    insert into exchange_demo.data_rule_acknowledgments (user_id, booking_id, version) select u, b, '2026-12-draft' from unnest(array[(id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid]) u where r.st <> 'requested' or u = (id_of ->> r.learner)::uuid;
    insert into exchange_demo.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.learner)::uuid, 'requested', least(at - interval '6 days', now()));
    if r.st <> 'requested' then insert into exchange_demo.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, 'accepted', least(at - interval '5 days', now())); end if;
    if r.st in ('completed', 'no_show_learner') then
      insert into exchange_demo.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'redeem', 2, b, 'booking:' || b || ':1:redeem', title, at + interval '1 day' from exchange_demo.bookings where id = b;
      insert into exchange_demo.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, case r.st when 'completed' then 'completed' else 'learner absent' end, at + interval '65 minutes');
    end if;
    if r.st in ('completed', 'delivered') then
      insert into exchange_demo.solution_notes (booking_id, note, updated_at) values (b, case r.m when 'ai' then jsonb_build_object(
        'problem', 'A weekly update takes an hour to write from rough notes.', 'used', 'A saved prompt in Microsoft Copilot, because the company allows it and it needs nothing installed.',
        'works', 'Paste the notes under the prompt. It sorts them into decisions, risks and next steps, and marks anything unclear with a question instead of guessing.',
        'change', 'Edit the list of headings in the prompt to change the sections.', 'checked', 'I ran it on three sets of made-up notes and compared every date and name with the notes.',
        'watch', 'The wording changes each time. Check dates, names and decisions against your notes before sending.', 'ask_it', '')
      else jsonb_build_object(
        'problem', 'Five weekly files are pasted into one report by hand.', 'used', 'Power Query in Excel, because it is already part of the Excel the company allows and needs no macros.',
        'works', 'Put the files in one folder and press Refresh All. Excel stacks them, cleans the dates and updates the summary.',
        'change', 'Open Queries and Connections, choose the query, and edit the step you want to change.', 'checked', 'I used five made-up files and added a sixth. The row counts and totals matched.',
        'watch', 'A renamed column stops the refresh. Check the file count at the top of the report first.', 'ask_it', '') end, at + interval '55 minutes');
    end if;
    if r.pay is not null then
      insert into exchange_demo.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, approved_at, paid_at, payment_reference, created_at)
      select (id_of ->> r.teacher)::uuid, b, 'teaching', 60, 2000, 2000, r.pay::exchange_demo.pay_status, title, case when r.pay in ('approved', 'paid') then at + interval '3 days' end,
        case when r.pay = 'paid' then at + interval '7 days' end, case when r.pay = 'paid' then 'DEMO-PAY-' || n end, least(at, now()) from exchange_demo.bookings where id = b;
    end if;
    if r.rating is not null then
      insert into exchange_demo.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback, solved, can_repeat, created_at) values
        (b, (id_of ->> r.learner)::uuid, 'learner', r.rating, r.before, r.after, r.saved, r.words, case when r.rating = 4 and r.learner = 'elena' then 'partly' else 'yes' end, case when r.after < 4 then 'partly' else 'yes' end, at + interval '1 day'),
        (b, (id_of ->> r.teacher)::uuid, 'instructor', 5, null, null, null, 'Clear about what a good result looks like.', null, null, at + interval '2 hours');
    end if;
  end loop;
  insert into exchange_demo.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, created_at)
  select (id_of ->> 'maya')::uuid, id, 'preparation', 30, 2000, 1000, 'estimated', 'Read the problem and built made-up notes', now() - interval '3 days' from exchange_demo.bookings where instructor_id = (id_of ->> 'maya')::uuid and status = 'delivered' limit 1;

  -- ---------- requests, conversations, operations ----------
  insert into exchange_demo.custom_requests (user_id, org_id, skill, software, level, process, outcome, status, instructor_id, credits, review_note, created_at) values
    ((id_of ->> 'ruth')::uuid, org, 'Reconciling two lists in Excel', 'Excel for Microsoft 365 (Windows)', 'intermediate', 'Every month I compare two long lists by eye to find what is missing.', 'Build a comparison I can refresh and explain to my team.', 'approved', (id_of ->> 'sofia')::uuid, 2, 'Sofia is a good match for this.', now() - interval '4 days'),
    ((id_of ->> 'tom')::uuid, org, 'Turning meeting notes into action lists', 'Microsoft Copilot', 'beginner', 'After each launch meeting I retype notes into a list of owners and dates.', 'Get a reliable first draft and check it in five minutes.', 'submitted', null, null, '', now() - interval '1 day');
  insert into exchange_demo.module_suggestions (org_id, requested_by, title, reason) values (org, (id_of ->> 'priya')::uuid, 'Power BI for first-time report builders', 'Several teams want shared dashboards.');
  insert into exchange_demo.mentorship_requests (mentee_id, mentor_id, topic, message, starts_at, ends_at, status, meeting_url, response_note, mentee_rating, created_at) values
    ((id_of ->> 'maya')::uuid, (id_of ->> 'daniel')::uuid, 'Moving from the lab into device R&D', 'I graduate next year and would like to understand early roles in R&D.', today - interval '14 days' + interval '16 hours', today - interval '14 days' + interval '16 hours 30 minutes', 'completed', 'https://meet.example.com/fictional-talk-1', 'Happy to help.', 5, now() - interval '20 days'),
    ((id_of ->> 'andre')::uuid, (id_of ->> 'marcus')::uuid, 'Supply chain careers', 'I am choosing between two internships.', today + interval '6 days 9 hours', today + interval '6 days 9 hours 30 minutes', 'accepted', 'https://meet.example.com/fictional-talk-2', 'Looking forward to it.', null, now() - interval '2 days'),
    ((id_of ->> 'sofia')::uuid, (id_of ->> 'daniel')::uuid, 'Presenting to executives', 'I have my first presentation to a leadership team next month.', today + interval '9 days 16 hours', today + interval '9 days 16 hours 30 minutes', 'requested', null, '', null, now() - interval '5 hours');
  insert into exchange_demo.incident_reports (reporter_id, subject_id, booking_id, kind, description, status, created_at)
  select learner_id, instructor_id, id, 'technical', 'The call dropped after 25 minutes and we could not reconnect.', 'open', now() - interval '20 hours' from exchange_demo.bookings where status = 'disputed';
  insert into exchange_demo.delivery_expenses (incurred_on, category, amount_cents, note) values (current_date - 20, 'Video meetings', 1500, 'Fictional monthly cost');
  insert into exchange_demo.demo_requests (full_name, email, company, role, team_size, message) values ('Alex Moreau', 'alex@contoso.example', 'Contoso Instruments', 'HR director', '26 to 100', 'We would like to see how reporting works. (Fictional inquiry)');
  delete from exchange_demo.notifications;
  insert into exchange_demo.notifications (user_id, title, body, link, created_at)
  select (id_of ->> k)::uuid, t, x, l, now() - interval '5 hours' from (values
    ('maya', 'A professional brought you a problem', 'AI for Everyday Workplace Productivity', '/app/sessions'), ('daniel', 'Career conversation request', 'Presenting to executives', '/app/mentoring'),
    ('priya', 'Order received', 'LaunchPad will send an invoice for your Founding Corporate Pilot order.', '/app/company'), ('founder', 'A session needs a decision', 'AI for Everyday Workplace Productivity', '/admin/sessions')) v(k, t, x, l);
  return n || ' fictional sessions ready';
end $$;
revoke execute on function exchange_demo_app.reset_demo() from public, anon, exchange_demo_member;
select exchange_demo_app.reset_demo();

-- A new reference package is loaded right after this. The door for that opens for ten minutes and then locks itself.
do $up$ begin
  if to_regnamespace('cron') is not null then
    grant execute on function exchange_demo.admin_import_curriculum(jsonb) to exchange_demo_member;
    perform cron.schedule('lock-exchange-demo-import', '* * * * *', format($job$do $x$ begin
      if now() > %L::timestamptz then
        revoke execute on function exchange_demo.admin_import_curriculum(jsonb) from exchange_demo_member;
        perform cron.unschedule('lock-exchange-demo-import');
      end if;
    end $x$; $job$, now() + interval '10 minutes'));
  end if;
end $up$;
notify pgrst, 'reload schema';
