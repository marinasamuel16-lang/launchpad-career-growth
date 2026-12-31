-- Problems, not lessons. A professional brings a problem from their work, a student solves it with digital tools the company
-- allows, then teaches how they did it. AI and Excel are areas of student expertise. Before anyone starts on a solution the
-- company's digital limits are written down, the professional confirms them for that problem, and the student can read both.

-- Trims a set of named text answers, drops anything unexpected, and names the first required one that is missing.
create function exchange_app.answers(p jsonb, p_keys text[], p_required text[], p_missing text) returns jsonb language plpgsql stable set search_path = '' as $$
declare k text; v text; r jsonb := '{}';
begin
  foreach k in array p_keys loop
    v := trim(coalesce(p ->> k, ''));
    if length(v) > 1000 then perform exchange_app.fail('One of the answers is too long. Please keep each under 1,000 characters.'); end if;
    if v = '' and k = any (p_required) then perform exchange_app.fail(p_missing); end if;
    r := r || jsonb_build_object(k, v);
  end loop;
  return r;
end $$;

-- ---------- the company's digital limits ----------
alter table exchange.organizations add column digital_limits jsonb not null default '{}' check (jsonb_typeof(digital_limits) = 'object'), add column limits_set_at timestamptz;
create function exchange.set_digital_limits(p_org uuid, p_software text[], p_limits jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare s text[];
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  select array_agg(distinct trim(x)) into s from unnest(p_software) x where length(trim(x)) between 2 and 120;
  if s is null then perform exchange_app.fail('List at least one program your company allows.'); end if;
  update exchange.organizations set approved_software = s, limits_set_at = now(), digital_limits = exchange_app.answers(p_limits,
    array['ai', 'scripts', 'connections', 'results', 'off_limits', 'approver'], array['ai', 'scripts', 'connections', 'results', 'off_limits', 'approver'],
    'Answer every question. If you don''t know yet, write "Not confirmed". It then counts as not allowed.') where id = p_org;
  perform exchange_app.audit('organization.limits_set', 'organization', p_org::text);
end $$;
drop function exchange.update_organization(uuid, text, text, text[]);
create function exchange.update_organization(p_org uuid, p_name text, p_industry text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  update exchange.organizations set name = trim(p_name), industry = coalesce(p_industry, '') where id = p_org;
  perform exchange_app.audit('organization.updated', 'organization', p_org::text);
end $$;

-- The limits are settled in the agreement, before any credits are provided.
create or replace function exchange.admin_update_purchase(p_purchase uuid, p_action text, p_invoice text default null) returns void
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
    if not exists (select 1 from exchange.organizations where id = x.org_id and limits_set_at is not null) then perform exchange_app.fail('Agree this company''s digital limits before adding credits.', 'no_limits'); end if;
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

drop function exchange.admin_companies();
create function exchange.admin_companies() returns table (id uuid, name text, industry text, status exchange.org_status, people bigint, available int, reserved int, redeemed int, purchased int, created_at timestamptz, approved_software text[], limits jsonb, limits_set_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  return query select o.id, o.name, o.industry, o.status, (select count(*) from exchange.organization_members m where m.org_id = o.id and m.active),
    coalesce(c.available, 0), coalesce(c.reserved, 0), coalesce(c.redeemed, 0), coalesce(c.purchased, 0), o.created_at, o.approved_software, o.digital_limits, o.limits_set_at
  from exchange.organizations o left join exchange.credit_accounts c on c.org_id = o.id order by o.created_at desc;
end $$;

-- ---------- the problem, and the limits as they stood when it was brought ----------
alter table exchange.bookings
  add column problem jsonb not null default '{}' check (jsonb_typeof(problem) = 'object'),
  add column limits jsonb not null default '{}' check (jsonb_typeof(limits) = 'object');
create table exchange.solution_notes (
  booking_id uuid primary key references exchange.bookings (id) on delete cascade,
  note jsonb not null check (jsonb_typeof(note) = 'object'),
  updated_at timestamptz not null default now()
);
alter table exchange.solution_notes enable row level security;
grant select on exchange.solution_notes to authenticated;
create policy "own solution notes" on exchange.solution_notes for select to authenticated
  using (exists (select 1 from exchange.bookings b where b.id = booking_id));
-- When the problem is cleared, by the retention period or because someone leaves, everything written about it goes too.
create function exchange_app.clear_problem() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.problem := '{}'; new.limits := '{}';
  delete from exchange.solution_notes where booking_id = new.id;
  return new;
end $$;
create trigger clear_problem before update of objective on exchange.bookings for each row when (new.objective = '' and old.objective <> '') execute function exchange_app.clear_problem();

drop function exchange.create_booking(uuid, uuid, uuid, timestamptz, text, exchange.skill_level, text, boolean, text);
create function exchange.create_booking(p_module uuid, p_custom_request uuid, p_instructor uuid, p_start timestamptz, p_software text,
  p_level exchange.skill_level, p_problem jsonb, p_extra_limit text, p_limits_confirmed boolean, p_acknowledged boolean, p_client_key text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); s exchange.platform_settings; m exchange.organization_members; x exchange.modules; c exchange.custom_requests;
  v uuid; ver uuid; cr int; mins int; ttl text; used int; co exchange.organizations; prob jsonb;
begin
  select id into v from exchange.bookings where learner_id = me and client_key = p_client_key;
  if v is not null then return v; end if; -- the same click, sent twice
  select * into s from exchange.platform_settings;
  select mm.* into m from exchange.organization_members mm join exchange.organizations o on o.id = mm.org_id
    where mm.user_id = me and mm.active and o.status = 'approved' for update of mm;
  if m.id is null then perform exchange_app.fail('Sessions are booked with company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if p_acknowledged is not true then perform exchange_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
  select * into co from exchange.organizations where id = m.org_id;
  if co.limits_set_at is null then perform exchange_app.fail('Your company has not set its digital limits yet. Ask your company administrator to do that first.', 'no_limits'); end if;
  if p_limits_confirmed is not true then perform exchange_app.fail('Please confirm your company''s digital limits for this problem.', 'limits'); end if;
  if not coalesce(trim(p_software) = any (co.approved_software), false) then perform exchange_app.fail('Choose a program your company allows.', 'limits'); end if;
  prob := exchange_app.answers(p_problem, array['slow', 'today', 'result', 'users', 'costly'], array['slow', 'today', 'result'],
    'Say what the problem is, how it is done today, and what a good result looks like.');
  if p_custom_request is not null then
    select * into c from exchange.custom_requests where id = p_custom_request and user_id = me for update;
    if c.id is null or c.status <> 'approved' or c.instructor_id is distinct from p_instructor or c.org_id <> m.org_id then perform exchange_app.fail('This request is not ready to book.'); end if;
    if not exchange_app.is_approved_instructor(p_instructor) then perform exchange_app.fail('That student is not available for this request.'); end if;
    cr := c.credits; mins := c.credits * s.minutes_per_credit; ttl := c.skill;
  else
    select * into x from exchange.modules where id = p_module and status = 'published';
    if x.id is null then perform exchange_app.fail('That area is not open yet.'); end if;
    if not exchange_app.is_approved_instructor(p_instructor) or not exists (select 1 from exchange.instructor_qualifications where user_id = p_instructor and module_id = p_module and status = 'qualified') then
      perform exchange_app.fail('That student is not qualified in this area.'); end if;
    select id into ver from exchange.module_versions where module_id = p_module and is_current;
    cr := x.credits; mins := x.duration_minutes; ttl := x.title;
  end if;
  if p_instructor = me or exchange_app.blocked(p_instructor) then perform exchange_app.fail('That student is not available.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) then perform exchange_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now.'); end if;
  if p_start > now() + make_interval(days => s.max_advance_days) then perform exchange_app.fail('That time is too far ahead.'); end if;
  if not exchange_app.slot_is_open(p_instructor, p_start, mins) then perform exchange_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  if m.credit_limit is not null then
    select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'refund' then -l.amount else 0 end), 0) into used
      from exchange.credit_ledger l join exchange.bookings b on b.id = l.booking_id where b.learner_id = me and b.org_id = m.org_id;
    if used + cr > m.credit_limit then perform exchange_app.fail('This would go over the ' || m.credit_limit || ' credits your company set aside for you.', 'insufficient_credits'); end if;
  end if;
  insert into exchange.bookings (org_id, learner_id, instructor_id, module_id, version_id, custom_request_id, title, software, level, objective, problem, limits, starts_at, ends_at, credits, client_key)
  values (m.org_id, me, p_instructor, p_module, ver, p_custom_request, ttl, trim(p_software), p_level, prob ->> 'slow', prob - 'slow',
    co.digital_limits || jsonb_build_object('programs', co.approved_software, 'extra', left(trim(coalesce(p_extra_limit, '')), 1000)), p_start, p_start + make_interval(mins => mins), cr, p_client_key)
  returning id into v;
  perform exchange_app.ledger(m.org_id, 'reserve', cr, 'booking:' || v || ':0:reserve', v, null, ttl);
  if p_custom_request is not null then update exchange.custom_requests set status = 'booked' where id = c.id; end if;
  insert into exchange.data_rule_acknowledgments (user_id, booking_id, version) values (me, v, s.data_rules_version);
  perform exchange_app.event(v, 'requested');
  perform exchange_app.notify(p_instructor, 'A professional brought you a problem', ttl, '/app/sessions/' || v);
  return v;
exception when exclusion_violation then perform exchange_app.fail('That time was just booked. Please pick another.', 'slot_taken'); return null;
end $$;

-- ---------- the student's note: what they used, how it works and how to change it ----------
create function exchange.save_solution_note(p_booking uuid, p_note jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings;
begin
  select * into b from exchange.bookings where id = p_booking and instructor_id = me for update;
  if b.id is null or b.status not in ('confirmed', 'delivered', 'completed') then perform exchange_app.fail('This note can''t be changed now.', 'forbidden'); end if;
  if b.status = 'completed' and b.objective = '' then perform exchange_app.fail('This session''s details have been cleared.'); end if;
  insert into exchange.solution_notes (booking_id, note) values (b.id, exchange_app.answers(p_note, array['problem', 'used', 'works', 'change', 'checked', 'watch', 'ask_it'],
    array['problem', 'used', 'works', 'change', 'checked', 'watch'], 'Fill in every part except the last one, which is optional.'))
  on conflict (booking_id) do update set note = excluded.note, updated_at = now();
  if b.status <> 'confirmed' then perform exchange_app.notify(b.learner_id, 'Your solution note was updated', b.title, '/app/sessions/' || b.id); end if;
end $$;
create or replace function exchange.report_session(p_booking uuid, p_outcome text, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; s exchange.platform_settings; mins int;
begin
  select * into s from exchange.platform_settings;
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' then perform exchange_app.fail('This session is not open for an update.'); end if;
  if now() < b.starts_at + interval '10 minutes' then perform exchange_app.fail('You can report this once the session is at least 10 minutes in.'); end if;
  mins := extract(epoch from b.ends_at - b.starts_at) / 60;
  if p_outcome = 'delivered' and me = b.instructor_id then
    if not exists (select 1 from exchange.solution_notes where booking_id = b.id) then perform exchange_app.fail('Fill in the solution note first, so the professional can use the solution without you.', 'note'); end if;
    update exchange.bookings set status = 'delivered', delivered_at = now(), proposed_start = null, proposed_by = null where id = b.id;
    perform exchange_app.notify(b.learner_id, 'Is your problem solved?', 'Read the solution note, then answer two questions to finish.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_learner' and me = b.instructor_id then
    perform exchange_app.settle(b.id, ceil(b.credits * s.no_show_charge_pct / 100.0)::int, round(mins * s.no_show_charge_pct / 100.0)::int, 'no_show_learner', p_note);
    perform exchange_app.notify(b.learner_id, 'You were marked as not attending', 'If this is wrong, open the session and dispute it.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_instructor' and me = b.learner_id then
    update exchange.bookings set status = 'no_show_instructor', needs_resolution = true, status_note = coalesce(p_note, '') where id = b.id;
    perform exchange_app.notify(b.instructor_id, 'You were marked as not attending', 'LaunchPad will review this.', '/app/sessions/' || b.id);
    perform exchange_app.notify_admins('Student no-show reported', b.title, '/admin/sessions');
  else perform exchange_app.fail('You cannot record that outcome.', 'forbidden'); end if;
  perform exchange_app.event(b.id, replace(p_outcome, '_', ' '), p_note);
end $$;

-- ---------- closing: two yeses close a problem ----------
alter table exchange.session_reviews
  add column solved text check (solved in ('yes', 'partly', 'no')),
  add column can_repeat text check (can_repeat in ('yes', 'partly', 'no'));
drop function exchange.submit_review(uuid, int, int, int, int, text);
create function exchange.submit_review(p_booking uuid, p_rating int, p_before int, p_after int, p_minutes_saved int, p_feedback text, p_solved text, p_can_repeat text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); b exchange.bookings; r text;
begin
  select * into b from exchange.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_app.fail('You can review a session after it takes place.'); end if;
  r := case when me = b.learner_id then 'learner' else 'instructor' end;
  if r = 'learner' and (coalesce(p_solved, '') not in ('yes', 'partly', 'no') or coalesce(p_can_repeat, '') not in ('yes', 'partly', 'no')) then
    perform exchange_app.fail('Tell us whether the problem is solved and whether you could do it again.'); end if;
  insert into exchange.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback, solved, can_repeat)
  values (b.id, me, r, p_rating, case when r = 'learner' then p_before end, case when r = 'learner' then p_after end, case when r = 'learner' then p_minutes_saved end, coalesce(trim(p_feedback), ''),
    case when r = 'learner' then p_solved end, case when r = 'learner' then p_can_repeat end);
  if r = 'learner' then
    if b.status = 'delivered' then
      perform exchange_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
      perform exchange_app.event(b.id, 'completed');
    end if;
    perform exchange_app.notify(b.instructor_id, case when p_solved = 'yes' and p_can_repeat = 'yes' then 'Problem closed: solved, and they can do it again' else 'You received a review' end, b.title, '/app/sessions/' || b.id);
  end if;
exception when unique_violation then perform exchange_app.fail('You already reviewed this session.', 'duplicate');
end $$;

-- ---------- reports ----------
create or replace function exchange.org_report(p_org uuid, p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g int; r jsonb;
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can see this report.', 'forbidden'); end if;
  select min_group_size into g from exchange.platform_settings;
  with b as (select * from exchange.bookings where org_id = p_org and starts_at >= p_from and starts_at < p_to),
  rv as (select v.* from exchange.session_reviews v join b on b.id = v.booking_id where v.author_role = 'learner'),
  cl as (select * from rv where solved is not null)
  select jsonb_build_object(
    'min_group', g,
    'employees', (select count(*) from exchange.organization_members where org_id = p_org and active),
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
create or replace function exchange.founder_metrics(p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform exchange_app.need_admin();
  with s as (select * from exchange.platform_settings),
  b as (select * from exchange.bookings where starts_at >= p_from and starts_at < p_to),
  price as ( -- what each company paid per credit, on average, across allocated purchases
    select o.id as org_id, coalesce((select sum(amount_cents)::numeric / nullif(sum(credits), 0) from exchange.credit_purchases c where c.org_id = o.id and c.allocated_at is not null), 0) as cents from exchange.organizations o),
  l as (select * from exchange.credit_ledger where created_at >= p_from and created_at < p_to),
  earned as (select coalesce(round(sum((case l.kind when 'redeem' then l.amount when 'refund' then -l.amount else 0 end) * price.cents)), 0) as cents from l join price on price.org_id = l.org_id),
  pay as (select * from exchange.compensation_entries where created_at >= p_from and created_at < p_to and status <> 'void'
          and (kind <> 'teaching' or exists (select 1 from exchange.bookings x where x.id = booking_id and x.closed_at is not null))),
  x as (select coalesce(sum(amount_cents), 0) as cents from exchange.delivery_expenses where incurred_on >= p_from::date and incurred_on < p_to::date),
  done as (select count(*) as n from b where status = 'completed'),
  comp as (select coalesce(sum(amount_cents), 0) as cents from pay),
  rep as (select learner_id, count(*) as n from exchange.bookings where status = 'completed' and starts_at < p_to group by learner_id)
  select jsonb_build_object(
    'companies', (select count(*) from exchange.organizations where status = 'approved'),
    'companies_pending', (select count(*) from exchange.organizations where status = 'pending'),
    'active_professionals', (select count(distinct learner_id) from b where status in ('confirmed', 'delivered', 'completed')),
    'approved_instructors', (select count(distinct user_id) from exchange.instructor_qualifications where status = 'qualified'),
    'credits_purchased', (select coalesce(sum(amount), 0) from l where kind = 'purchase'),
    'credits_redeemed', (select coalesce(sum(case kind when 'redeem' then amount when 'refund' then -amount else 0 end), 0) from l),
    'credits_outstanding', (select coalesce(sum(available + reserved), 0) from exchange.credit_accounts),
    'sessions_completed', (select n from done),
    'teaching_hours', (select coalesce(round(sum(extract(epoch from ends_at - starts_at)) / 3600, 1), 0) from b where status = 'completed'),
    'learners', (select count(*) from rep), 'repeat_learners', (select count(*) from rep where n > 1),
    'closing_answers', (select count(*) from exchange.session_reviews where solved is not null and created_at >= p_from and created_at < p_to),
    'problems_closed', (select count(*) from exchange.session_reviews where solved = 'yes' and can_repeat = 'yes' and created_at >= p_from and created_at < p_to),
    'learner_rating', (select round(avg(rating), 1) from exchange.session_reviews where author_role = 'learner' and created_at >= p_from and created_at < p_to),
    'instructor_rating', (select round(avg(rating), 1) from exchange.session_reviews where author_role = 'instructor' and created_at >= p_from and created_at < p_to),
    'mentorship_requests', (select count(*) from exchange.mentorship_requests where created_at >= p_from and created_at < p_to),
    'mentorship_completed', (select count(*) from exchange.mentorship_requests where status = 'completed' and starts_at >= p_from and starts_at < p_to),
    'cash_collected_cents', (select coalesce(sum(amount_cents), 0) from exchange.credit_purchases where status = 'paid' and paid_at >= p_from and paid_at < p_to),
    'invoiced_unpaid_cents', (select coalesce(sum(amount_cents), 0) from exchange.credit_purchases where status = 'invoiced'),
    'earned_cents', (select cents from earned),
    'unearned_cents', (select coalesce(round(sum((c.available + c.reserved) * price.cents)), 0) from exchange.credit_accounts c join price on price.org_id = c.org_id),
    'compensation_cents', (select cents from comp),
    'compensation_by_status', (select coalesce(jsonb_object_agg(status, c), '{}') from (select status, sum(amount_cents) c from pay group by status) z),
    'expenses_cents', (select cents from x),
    'admin_cost_cents', (select n from done) * (select admin_cost_per_session_cents from s),
    'contribution_cents', (select cents from earned) - (select cents from comp) - (select cents from x) - (select n from done) * (select admin_cost_per_session_cents from s),
    'open_incidents', (select count(*) from exchange.incident_reports where status <> 'resolved'),
    'needs_resolution', (select count(*) from exchange.bookings where needs_resolution),
    'applications_waiting', (select count(*) from exchange.instructor_applications where status = 'submitted'),
    'qualifications_waiting', (select count(*) from exchange.instructor_qualifications where status = 'pending_review'),
    'requests_waiting', (select count(*) from exchange.custom_requests where status = 'submitted'),
    'purchases_waiting', (select count(*) from exchange.credit_purchases where status = 'requested' or (status in ('invoiced', 'paid') and allocated_at is null)),
    'leads_new', (select count(*) from exchange.demo_requests where status = 'new')
  ) into r;
  return r;
end $$;
create or replace function exchange.whoami() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'kind', p.kind, 'status', p.status, 'full_name', p.full_name, 'timezone', p.timezone,
    'onboarded', p.onboarded_at is not null, 'is_admin', exchange_app.is_admin(),
    'instructor', coalesce((select a.status::text from exchange.instructor_applications a where a.user_id = p.id), 'none'),
    'org', (select jsonb_build_object('id', o.id, 'name', o.name, 'status', o.status, 'role', m.role, 'member_id', m.id,
              'credit_limit', m.credit_limit, 'approved_software', o.approved_software, 'limits', o.digital_limits, 'limits_set_at', o.limits_set_at)
            from exchange.organization_members m join exchange.organizations o on o.id = m.org_id where m.user_id = p.id and m.active),
    'unread', (select count(*) from exchange.notifications n where n.user_id = p.id and n.read_at is null))
  from exchange.profiles p where p.id = auth.uid() $$;
create or replace function exchange.public_settings() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('environment', environment, 'minutes_per_credit', minutes_per_credit, 'instructor_rate_cents', instructor_rate_cents,
    'cancel_free_hours', cancel_free_hours, 'late_cancel_charge_pct', late_cancel_charge_pct, 'no_show_charge_pct', no_show_charge_pct,
    'min_notice_hours', min_notice_hours, 'max_advance_days', max_advance_days, 'auto_complete_hours', auto_complete_hours,
    'data_rules_version', data_rules_version, 'min_group_size', min_group_size) from exchange.platform_settings $$;
create or replace function exchange.submit_demo_request(p_name text, p_email text, p_company text, p_role text, p_size text, p_message text, p_website text default '')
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

-- ---------- the practice session, scored on seven lines with no written exercises ----------
alter table exchange.module_versions alter column lesson_standard set default
  '{"scores": ["Data rules", "Accuracy", "Understanding the problem", "Working within the limits", "Solving it", "Teaching how", "Handing it over"], "exercises": []}';
update exchange.module_versions set lesson_standard = default;

-- ---------- modules become areas of student expertise ----------
update exchange.modules set audience = 'Any professional', skill_level = 'Any level',
  summary = 'Bring a problem that takes too long to write, read or sort through. A student who is strong in AI solves it with tools your company allows, then teaches you how they did it.',
  objectives = array['Writing the same kind of update, email or summary every week', 'Finding answers in long documents', 'Turning rough notes into something others can use', 'Sorting or comparing a lot of text by hand']
  where slug = 'ai-workplace-productivity';
update exchange.modules set audience = 'Any professional', skill_level = 'Any level',
  summary = 'Bring a problem with spreadsheets, reports or repeated steps. A student who is strong in Excel and automation solves it with tools your company allows, then teaches you how they did it.',
  objectives = array['Copying the same files into one report', 'Totals that never match', 'Exports that need cleaning every time', 'Steps you repeat by hand each week']
  where slug = 'excel-workflow-automation';

-- ---------- the same words everywhere: messages people read say problems and practice sessions ----------
do $$ declare f record; w text[]; d text; begin
  for f in select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange' and p.prolang = (select oid from pg_language where lanname = 'plpgsql') loop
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
revoke execute on function exchange_app.answers(jsonb, text[], text[], text), exchange_app.clear_problem() from public, anon, authenticated;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange'
    and p.proname in ('set_digital_limits', 'update_organization', 'admin_companies', 'create_booking', 'save_solution_note', 'submit_review') loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
