-- Founder tools and reports. All of them re-check who is asking.

create function exchange.admin_people(p_search text default '') returns table (id uuid, email text, full_name text, kind exchange.account_kind, status exchange.account_status,
  company text, instructor text, is_admin boolean, deletion_requested_at timestamptz, created_at timestamptz) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  return query select p.id, u.email::text, p.full_name, p.kind, p.status, o.name, a.status::text, ad.user_id is not null, p.deletion_requested_at, p.created_at
  from exchange.profiles p join auth.users u on u.id = p.id
    left join exchange.organization_members m on m.user_id = p.id and m.active left join exchange.organizations o on o.id = m.org_id
    left join exchange.instructor_applications a on a.user_id = p.id left join exchange.platform_admins ad on ad.user_id = p.id
  where coalesce(p_search, '') = '' or p.full_name ilike '%' || p_search || '%' or u.email ilike '%' || p_search || '%' or o.name ilike '%' || p_search || '%'
  order by p.created_at desc limit 500;
end $$;
create function exchange.admin_set_account_status(p_user uuid, p_status exchange.account_status, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  if p_user = auth.uid() then perform exchange_app.fail('You cannot suspend your own account.'); end if;
  update exchange.profiles set status = p_status where id = p_user;
  perform exchange_app.audit('account.' || p_status, 'profile', p_user::text, jsonb_build_object('reason', p_reason));
end $$;
create function exchange.admin_set_organization_status(p_org uuid, p_status exchange.org_status) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  update exchange.organizations set status = p_status where id = p_org;
  perform exchange_app.audit('organization.' || p_status, 'organization', p_org::text);
  perform exchange_app.notify(m.user_id, 'Your company workspace is ' || p_status, '', '/app/company') from exchange.organization_members m where m.org_id = p_org and m.role = 'admin' and m.active;
end $$;
create function exchange.admin_anonymize_user(p_user uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  if exists (select 1 from exchange.platform_admins where user_id = p_user) then perform exchange_app.fail('Remove administrator access first.'); end if;
  if exists (select 1 from exchange.bookings where p_user in (learner_id, instructor_id) and (status in ('requested', 'confirmed', 'delivered') or needs_resolution)) then
    perform exchange_app.fail('Close this person''s open sessions first.'); end if;
  update exchange.profiles set full_name = 'Former member', headline = '', bio = '', status = 'suspended', deletion_requested_at = null where id = p_user;
  delete from exchange.eic_profiles where user_id = p_user;
  delete from exchange.professional_profiles where user_id = p_user;
  delete from exchange.notifications where user_id = p_user;
  delete from exchange.availability_windows where user_id = p_user;
  update exchange.organization_members set active = false where user_id = p_user;
  update exchange.instructor_applications set motivation = 'Removed at the member''s request.', experience = 'Removed at the member''s request.', status = 'rejected' where user_id = p_user;
  update exchange.bookings set objective = '' where learner_id = p_user;
  update exchange.mentorship_requests set message = '' where mentee_id = p_user;
  perform exchange_app.audit('account.anonymized', 'profile', p_user::text);
end $$;
create function exchange.admin_companies() returns table (id uuid, name text, industry text, status exchange.org_status, people bigint, available int, reserved int, redeemed int, purchased int, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  return query select o.id, o.name, o.industry, o.status, (select count(*) from exchange.organization_members m where m.org_id = o.id and m.active),
    coalesce(c.available, 0), coalesce(c.reserved, 0), coalesce(c.redeemed, 0), coalesce(c.purchased, 0), o.created_at
  from exchange.organizations o left join exchange.credit_accounts c on c.org_id = o.id order by o.created_at desc;
end $$;
create function exchange.admin_save_settings(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  update exchange.platform_settings s set
    instructor_rate_cents = coalesce((p ->> 'instructor_rate_cents')::int, s.instructor_rate_cents),
    preparation_rate_cents = coalesce((p ->> 'preparation_rate_cents')::int, s.preparation_rate_cents),
    cancel_free_hours = coalesce((p ->> 'cancel_free_hours')::int, s.cancel_free_hours),
    late_cancel_charge_pct = coalesce((p ->> 'late_cancel_charge_pct')::int, s.late_cancel_charge_pct),
    no_show_charge_pct = coalesce((p ->> 'no_show_charge_pct')::int, s.no_show_charge_pct),
    min_notice_hours = coalesce((p ->> 'min_notice_hours')::int, s.min_notice_hours),
    max_advance_days = coalesce((p ->> 'max_advance_days')::int, s.max_advance_days),
    auto_complete_hours = coalesce((p ->> 'auto_complete_hours')::int, s.auto_complete_hours),
    admin_cost_per_session_cents = coalesce((p ->> 'admin_cost_per_session_cents')::int, s.admin_cost_per_session_cents),
    retain_notifications_days = coalesce((p ->> 'retain_notifications_days')::int, s.retain_notifications_days),
    retain_leads_days = coalesce((p ->> 'retain_leads_days')::int, s.retain_leads_days),
    retain_free_text_days = coalesce((p ->> 'retain_free_text_days')::int, s.retain_free_text_days), updated_at = now();
  perform exchange_app.audit('settings.updated', 'settings', '1', p);
exception when check_violation then perform exchange_app.fail('One of those values is outside the allowed range.');
end $$;
create function exchange.admin_save_package(p_id uuid, p_name text, p_price_cents int, p_credits int, p_active boolean, p_sort int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  if p_id is null then insert into exchange.credit_packages (name, price_cents, credits, active, sort) values (trim(p_name), p_price_cents, p_credits, p_active, p_sort);
  else update exchange.credit_packages set name = trim(p_name), price_cents = p_price_cents, credits = p_credits, active = p_active, sort = p_sort where id = p_id; end if;
  perform exchange_app.audit('package.saved', 'credit_package', p_id::text, jsonb_build_object('name', p_name, 'price_cents', p_price_cents, 'credits', p_credits, 'active', p_active));
exception when unique_violation then perform exchange_app.fail('A package with that name already exists.');
  when check_violation then perform exchange_app.fail('Price and credits must be positive.');
end $$;
create function exchange.admin_save_module(p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  perform exchange_app.need_admin();
  if p_id is null then
    insert into exchange.modules (slug, title, summary, audience, duration_minutes, credits, skill_level, objectives, software_options, status, sort)
    values (p ->> 'slug', p ->> 'title', coalesce(p ->> 'summary', ''), coalesce(p ->> 'audience', ''), (p ->> 'duration_minutes')::int, (p ->> 'credits')::int, coalesce(p ->> 'skill_level', ''),
      array(select jsonb_array_elements_text(p -> 'objectives')), array(select jsonb_array_elements_text(p -> 'software_options')), 'draft', 100) returning id into v;
    insert into exchange.module_versions (module_id, version, is_current) values (v, '0.1', true);
  else
    update exchange.modules set title = p ->> 'title', summary = coalesce(p ->> 'summary', ''), audience = coalesce(p ->> 'audience', ''), duration_minutes = (p ->> 'duration_minutes')::int,
      credits = (p ->> 'credits')::int, skill_level = coalesce(p ->> 'skill_level', ''), objectives = array(select jsonb_array_elements_text(p -> 'objectives')),
      software_options = array(select jsonb_array_elements_text(p -> 'software_options')), status = coalesce((p ->> 'status')::exchange.publish_status, status) where id = p_id returning id into v;
  end if;
  perform exchange_app.audit('module.saved', 'module', v::text, jsonb_build_object('title', p ->> 'title', 'status', p ->> 'status'));
  return v;
exception when unique_violation then perform exchange_app.fail('A module with that web address already exists.'); return null;
  when check_violation then perform exchange_app.fail('Check the title, web address, length and credits.'); return null;
end $$;
-- Loads a curriculum package as a new version and makes it current. Earlier versions stay for past sessions.
create function exchange.admin_import_curriculum(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare m uuid; v uuid; a jsonb; q jsonb; x jsonb; aid uuid; qid uuid; mid uuid; i int; n int := 0; nq int := 0;
begin
  perform exchange_app.need_admin();
  select id into m from exchange.modules where slug = p ->> 'slug';
  if m is null then perform exchange_app.fail('Create the module "' || coalesce(p ->> 'slug', '?') || '" first.'); end if;
  if exists (select 1 from exchange.module_versions where module_id = m and version = p ->> 'version') then perform exchange_app.fail('Version ' || (p ->> 'version') || ' is already loaded. Use a new version number.', 'duplicate'); end if;
  update exchange.module_versions set is_current = false where module_id = m;
  insert into exchange.module_versions (module_id, version, notes, is_current) values (m, p ->> 'version', coalesce(p ->> 'notes', ''), true) returning id into v;
  for x in select * from jsonb_array_elements(p -> 'materials') loop
    n := n + 1;
    insert into exchange.module_materials (version_id, kind, title, audience, body_md, file_name, mime, after_session, sort)
    values (v, x ->> 'kind', x ->> 'title', case when x ->> 'audience' = 'learner' then 'learner' else 'instructor' end, x ->> 'body_md', x ->> 'file_name', x ->> 'mime',
      coalesce((x ->> 'after_session')::boolean, false), n) returning id into mid;
    if x ->> 'content_base64' is not null then insert into exchange.material_files (material_id, content_base64) values (mid, x ->> 'content_base64'); end if;
  end loop;
  for a in select * from jsonb_array_elements(p -> 'assessments') loop
    insert into exchange.assessments (version_id, kind, title, instructions, pass_percent)
    values (v, (a ->> 'kind')::exchange.assessment_kind, a ->> 'title', coalesce(a ->> 'instructions', ''), coalesce((a ->> 'pass_percent')::int, 80)) returning id into aid;
    i := 0;
    for q in select * from jsonb_array_elements(a -> 'questions') loop
      insert into exchange.assessment_questions (assessment_id, position, prompt, type, options, must_be_correct)
      values (aid, i + 1, q ->> 'prompt', q ->> 'type', coalesce(q -> 'options', '[]'), coalesce(a -> 'must_be_correct' @> to_jsonb(i), false)) returning id into qid;
      insert into exchange.assessment_keys (question_id, correct, explanation) values (qid, q -> 'correct', coalesce(q ->> 'explanation', ''));
      i := i + 1; nq := nq + 1;
    end loop;
  end loop;
  perform exchange_app.audit('curriculum.imported', 'module', m::text, jsonb_build_object('version', p ->> 'version', 'materials', n, 'questions', nq));
  return jsonb_build_object('version', p ->> 'version', 'materials', n, 'questions', nq);
end $$;
create function exchange.admin_update_lead(p_id uuid, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_app.need_admin(); update exchange.demo_requests set status = p_status where id = p_id; end $$;
create function exchange.admin_update_suggestion(p_id uuid, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_app.need_admin(); update exchange.module_suggestions set status = p_status where id = p_id; end $$;
create function exchange.admin_add_expense(p_date date, p_category text, p_amount_cents int, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_app.need_admin();
  insert into exchange.delivery_expenses (incurred_on, category, amount_cents, note) values (p_date, trim(p_category), p_amount_cents, coalesce(p_note, ''));
  perform exchange_app.audit('expense.added', 'expense', null, jsonb_build_object('category', p_category, 'amount_cents', p_amount_cents));
end $$;
create function exchange.admin_remove_expense(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_app.need_admin(); delete from exchange.delivery_expenses where id = p_id; perform exchange_app.audit('expense.removed', 'expense', p_id::text); end $$;
create function exchange.admin_run_retention() returns jsonb language plpgsql security definer set search_path = '' as $$
declare s exchange.platform_settings; a int; b int; c int; d int;
begin
  perform exchange_app.need_admin(); select * into s from exchange.platform_settings;
  delete from exchange.notifications where created_at < now() - make_interval(days => s.retain_notifications_days); get diagnostics a = row_count;
  delete from exchange.demo_requests where created_at < now() - make_interval(days => s.retain_leads_days) and status in ('won', 'closed'); get diagnostics b = row_count;
  update exchange.bookings set objective = '' where closed_at < now() - make_interval(days => s.retain_free_text_days) and objective <> ''; get diagnostics c = row_count;
  update exchange.mentorship_requests set message = '' where ends_at < now() - make_interval(days => s.retain_free_text_days) and message <> ''; get diagnostics d = row_count;
  perform exchange_app.audit('retention.run', 'settings', '1', jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d));
  return jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d);
end $$;

-- Company report: totals always, opinions only when enough people answered to stay anonymous.
create function exchange.org_report(p_org uuid, p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g int; r jsonb;
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can see this report.', 'forbidden'); end if;
  select min_group_size into g from exchange.platform_settings;
  with b as (select * from exchange.bookings where org_id = p_org and starts_at >= p_from and starts_at < p_to),
  rv as (select v.* from exchange.session_reviews v join b on b.id = v.booking_id where v.author_role = 'learner'),
  pr as (select t.percent, t.user_id from exchange.assessment_attempts t join exchange.assessments a on a.id = t.assessment_id join b on b.id = t.booking_id where a.kind = 'pre'),
  po as (select t.percent, t.passed, t.user_id from exchange.assessment_attempts t join exchange.assessments a on a.id = t.assessment_id join b on b.id = t.booking_id where a.kind = 'post')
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
    'pre_score', case when (select count(distinct user_id) from pr) >= g then (select round(avg(percent)) from pr) end,
    'post_score', case when (select count(distinct user_id) from po) >= g then (select round(avg(percent)) from po) end,
    'post_pass_rate', case when (select count(distinct user_id) from po) >= g then (select round(100.0 * count(*) filter (where passed) / count(*)) from po) end
  ) into r;
  return r;
end $$;
create function exchange.org_people(p_org uuid) returns table (member_id uuid, user_id uuid, full_name text, role exchange.org_role, active boolean, credit_limit int, completed bigint, upcoming bigint, credits_used bigint, credits_held bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  if not (exchange_app.is_org_admin(p_org) or exchange_app.is_admin()) then perform exchange_app.fail('Only a company administrator can see this.', 'forbidden'); end if;
  return query select m.id, m.user_id, p.full_name, m.role, m.active, m.credit_limit,
    (select count(*) from exchange.bookings b where b.org_id = p_org and b.learner_id = m.user_id and b.status = 'completed'),
    (select count(*) from exchange.bookings b where b.org_id = p_org and b.learner_id = m.user_id and b.status in ('requested', 'confirmed')),
    (select coalesce(sum(case l.kind when 'redeem' then l.amount when 'refund' then -l.amount else 0 end), 0) from exchange.credit_ledger l join exchange.bookings b on b.id = l.booking_id where b.org_id = p_org and b.learner_id = m.user_id),
    (select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'redeem' then -l.amount else 0 end), 0) from exchange.credit_ledger l join exchange.bookings b on b.id = l.booking_id where b.org_id = p_org and b.learner_id = m.user_id)
  from exchange.organization_members m join exchange.profiles p on p.id = m.user_id where m.org_id = p_org order by m.active desc, p.full_name;
end $$;

-- Founder numbers come only from recorded activity. Unused credits are shown as owed, never as earned.
create function exchange.founder_metrics(p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
    'post_average', (select round(avg(t.percent)) from exchange.assessment_attempts t join exchange.assessments a on a.id = t.assessment_id where a.kind = 'post' and t.created_at >= p_from and t.created_at < p_to),
    'pre_average', (select round(avg(t.percent)) from exchange.assessment_attempts t join exchange.assessments a on a.id = t.assessment_id where a.kind = 'pre' and t.created_at >= p_from and t.created_at < p_to),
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

-- ---------- who may call what ----------
revoke execute on all functions in schema exchange from public, anon, authenticated;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange' and p.prosecdef loop
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
grant execute on function exchange.public_settings(), exchange.preview_invite(text),
  exchange.submit_demo_request(text, text, text, text, text, text, text) to anon;
revoke execute on all functions in schema exchange_app from public;

-- ---------- launch catalog: two modules, three packages ----------
insert into exchange.credit_packages (name, price_cents, credits, sort) values
  ('Founding Corporate Pilot', 50000, 20, 1), ('Standard Package', 120000, 40, 2), ('Growth Package', 240000, 80, 3);
insert into exchange.modules (slug, title, summary, audience, duration_minutes, credits, skill_level, objectives, software_options, status, sort) values
  ('ai-workplace-productivity', 'AI for Everyday Workplace Productivity',
   'Get a useful draft from your employer''s approved AI tool, find what is wrong with it, and save the prompt to use again.',
   'Employees, managers, directors and executives', 60, 2, 'Beginner to intermediate',
   array['Explain what AI tools do well and where they fail', 'Write a prompt with context, constraints and a clear output', 'Use AI for a common workplace activity', 'Build a reusable prompt template', 'Review a draft critically and spot unsupported claims', 'Decide what may be shared with an AI tool'],
   array['ChatGPT', 'Claude', 'Microsoft Copilot'], 'published', 1),
  ('excel-workflow-automation', 'Excel & Workflow Automation',
   'Turn a weekly copy-and-paste report into one that refreshes, using Power Query and fictional operations data.',
   'Engineering, operations, quality, finance, project management and administrative teams', 60, 2, 'Beginner to intermediate',
   array['Spot repetitive tasks worth automating', 'Structure and clean inconsistent data', 'Import and combine files with Power Query', 'Build a summary report that refreshes', 'Check that the output is accurate', 'Know when a more advanced tool is needed'],
   array['Excel for Microsoft 365 (Windows)', 'Excel for Microsoft 365 (Mac)', 'Excel 2021 or later', 'Excel for the web'], 'published', 2);
insert into exchange.module_versions (module_id, version, notes, is_current) select id, '0.0', 'Placeholder until the curriculum package is loaded.', true from exchange.modules;
