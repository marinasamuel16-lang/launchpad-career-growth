-- Demonstration data: every person, company and number here is fictional.
-- Run after the migrations, on a database used ONLY for the demonstration. Running it again resets the demonstration.
-- It refuses to run on any database that holds real accounts.
create or replace function app.reset_demo() returns text language plpgsql security definer set search_path = '' as $$
declare
  pw text := extensions.crypt('Fictional-walkthrough-2027', extensions.gen_salt('bf'));
  r record; org uuid; ai uuid; xl uuid; aiv uuid; xlv uuid; b uuid; at timestamptz; pay public.pay_status; n int := 0; q uuid;
  today timestamptz := date_trunc('day', now() at time zone 'America/New_York') at time zone 'America/New_York';
  id_of jsonb := '{}';
begin
  if exists (select 1 from auth.users where email not like '%@demo.launchpad.example' or email is null) then
    raise exception 'This database holds real accounts. The demonstration needs its own database.';
  end if;
  update public.platform_settings set environment = 'demo', admin_cost_per_session_cents = 500;

  truncate public.audit_log, public.delivery_expenses, public.demo_requests, public.notifications, public.incident_reports, public.mentorship_requests,
    public.compensation_entries, public.credit_ledger, public.credit_accounts, public.credit_purchases, public.session_reviews, public.practical_reviews,
    public.assessment_attempts, public.data_rule_acknowledgments, public.booking_events, public.bookings, public.module_suggestions, public.custom_requests,
    public.availability_windows, public.teaching_evaluations, public.instructor_qualifications, public.instructor_applications,
    public.organization_invites, public.organization_members, public.organizations, public.user_blocks, public.platform_admins,
    public.professional_profiles, public.eic_profiles, public.profiles cascade;
  delete from auth.users;

  -- ---------- people ----------
  for r in select * from (values
    ('founder', 'professional', 'Jordan Ellis', 'LaunchPad founder', 'Runs the Exchange pilot.'),
    ('priya', 'professional', 'Priya Raman', 'Learning and development lead, Northwind Devices', 'Coordinates digital skills learning for the R&D and operations teams.'),
    ('daniel', 'professional', 'Daniel Osei', 'Vice President, Medical Device R&D', 'Twenty-two years building device teams, from bench engineer to vice president.'),
    ('elena', 'professional', 'Elena Vasquez', 'Director of Quality, Northwind Devices', 'Leads quality systems for two product lines and enjoys coaching first-time managers.'),
    ('marcus', 'professional', 'Marcus Hill', 'Senior Operations Manager', 'Keeps three assembly lines supplied and on schedule.'),
    ('ruth', 'professional', 'Ruth Abrams', 'Finance Manager, R&D programs', 'Budgets, forecasts and a great many spreadsheets.'),
    ('tom', 'professional', 'Tom Nakamura', 'Program Manager', 'Runs cross-functional product launches.'),
    ('maya', 'eic', 'Maya Chen', 'Biomedical engineering student', 'Peer tutor who likes turning a messy task into a clear set of steps.'),
    ('andre', 'eic', 'Andre Williams', 'Industrial engineering student', 'Built the reporting workbook for his campus logistics club and has taught it to three new teams.'),
    ('sofia', 'eic', 'Sofia Marino', 'Information systems graduate', 'Former help desk lead. Patient, organized and curious about finance.')
  ) v(k, kind, name, head, bio) loop
    id_of := id_of || jsonb_build_object(r.k, gen_random_uuid());
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', (id_of ->> r.k)::uuid, 'authenticated', 'authenticated', r.k || '@demo.launchpad.example', pw, now(),
      '{"provider":"email","providers":["email"]}', jsonb_build_object('full_name', r.name, 'kind', r.kind), now() - interval '75 days', now(), '', '', '', '');
    insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (id_of ->> r.k, (id_of ->> r.k)::uuid, jsonb_build_object('sub', id_of ->> r.k, 'email', r.k || '@demo.launchpad.example', 'email_verified', true), 'email', now(), now(), now());
    update public.profiles set headline = r.head, bio = r.bio, onboarded_at = now() - interval '74 days', created_at = now() - interval '75 days' where id = (id_of ->> r.k)::uuid;
  end loop;
  insert into public.platform_admins (user_id) values ((id_of ->> 'founder')::uuid);

  update public.professional_profiles p set job_title = v.title, industry = 'Medical devices', job_function = v.fn, education = v.edu, leadership = v.lead, expertise = v.ex, can_teach = v.teach, wants_to_learn = v.learn,
    mentoring_enabled = v.topics <> '{}', mentoring_topics = v.topics
  from (values
    ('daniel', 'Vice President, R&D', 'Research and development', 'MS, Biomedical Engineering', 'Vice president', array['Medical devices', 'Design controls', 'Team building'], array['Career paths in R&D', 'Presenting to executives'], array['Prompt writing', 'Meeting summaries with AI'], array['Career paths', 'Leadership', 'Interviewing']),
    ('elena', 'Director of Quality', 'Quality', 'BS, Chemical Engineering', 'Director', array['Quality systems', 'Audits', 'Coaching new managers'], array['Working in regulated industries'], array['Power Query', 'Trend charts'], array['Regulated industries', 'First job advice']),
    ('marcus', 'Senior Operations Manager', 'Operations', 'BS, Supply Chain Management', 'Manager', array['Production planning', 'Lean'], array['Supply chain careers'], array['Combining weekly reports', 'AI for email'], array['Supply chain careers', 'Internships']),
    ('ruth', 'Finance Manager', 'Finance', 'MBA', 'Manager', array['Budgeting', 'Forecasting'], array['Finance for engineers'], array['Refreshable summaries'], array[]::text[]),
    ('tom', 'Program Manager', 'Project management', 'BA, Economics', 'Team lead', array['Launch planning', 'Facilitation'], array['Running good meetings'], array['Prompt templates'], array[]::text[]),
    ('priya', 'Learning and Development Lead', 'Human resources', 'MA, Organizational Psychology', 'Manager', array['Learning programs'], array['Resume reviews'], array['AI for training plans'], array[]::text[])
  ) v(k, title, fn, edu, lead, ex, teach, learn, topics) where p.user_id = (id_of ->> v.k)::uuid;
  update public.eic_profiles e set university = v.uni, major = v.major, graduation_year = extract(year from now())::int + v.y, interests = v.ints, career_aspirations = v.asp, can_teach = v.teach, wants_to_learn = v.learn
  from (values
    ('maya', 'Example State University', 'Biomedical Engineering', 1, array['Medical devices', 'R&D'], 'Lead a device design team.', array['AI writing tools', 'Prompt templates'], array['Design controls', 'Interviewing']),
    ('andre', 'Example Institute of Technology', 'Industrial Engineering', 2, array['Operations', 'Supply chain'], 'Run operations for a manufacturer.', array['Excel', 'Power Query'], array['Leading a team']),
    ('sofia', 'Example City College', 'Information Systems', 0, array['Finance', 'Analytics'], 'Become a financial systems analyst.', array['Excel', 'AI writing tools'], array['Corporate finance'])
  ) v(k, uni, major, y, ints, asp, teach, learn) where e.user_id = (id_of ->> v.k)::uuid;

  -- ---------- company and credits ----------
  insert into public.organizations (name, industry, status, approved_software, created_by, created_at)
  values ('Northwind Devices', 'Medical devices', 'approved', array['Microsoft Copilot', 'Excel for Microsoft 365 (Windows)', 'Claude'], (id_of ->> 'priya')::uuid, now() - interval '70 days') returning id into org;
  insert into public.organization_members (org_id, user_id, role, joined_at) select org, (id_of ->> k)::uuid, case when k = 'priya' then 'admin' else 'employee' end::public.org_role, now() - interval '68 days'
  from unnest(array['priya', 'daniel', 'elena', 'marcus', 'ruth', 'tom']) k;
  update public.organization_members set credit_limit = 8 where org_id = org and user_id = (id_of ->> 'tom')::uuid;
  insert into public.organization_invites (org_id, email, invited_by) values (org, 'new.colleague@northwind.example', (id_of ->> 'priya')::uuid);
  insert into public.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, invoice_number, requested_by, allocated_at, paid_at, created_at)
  select org, id, name, credits, price_cents, 'paid', 'DEMO-1001', (id_of ->> 'priya')::uuid, now() - interval '62 days', now() - interval '45 days', now() - interval '64 days' from public.credit_packages where credits = 40 order by sort limit 1 returning id into q;
  insert into public.credit_ledger (org_id, kind, amount, purchase_id, idempotency_key, note, created_at) values (org, 'purchase', 40, q, 'demo:purchase', 'Standard Package', now() - interval '62 days');
  insert into public.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, requested_by, created_at)
  select org, id, name, credits, price_cents, 'requested', (id_of ->> 'priya')::uuid, now() - interval '1 day' from public.credit_packages where credits = 20 order by sort limit 1;

  -- ---------- instructors ----------
  select m.id, v.id into ai, aiv from public.modules m join public.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'ai-workplace-productivity';
  select m.id, v.id into xl, xlv from public.modules m join public.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'excel-workflow-automation';
  insert into public.instructor_applications (user_id, motivation, experience, module_ids, status, review_note, reviewed_by, reviewed_at, created_at)
  select (id_of ->> k)::uuid, 'I like helping people who are great at their job get comfortable with a new tool.', 'Two years of peer tutoring, and I use these tools every week in class projects.',
    case k when 'maya' then array[ai] when 'andre' then array[xl] else array[ai, xl] end, 'approved', 'Welcome to the pilot.', (id_of ->> 'founder')::uuid, now() - interval '66 days', now() - interval '70 days'
  from unnest(array['maya', 'andre', 'sofia']) k;
  insert into public.instructor_qualifications (user_id, module_id, version_id, status, test_score, rubric_score, verified_by, verified_at) values
    ((id_of ->> 'maya')::uuid, ai, aiv, 'qualified', 100, 91, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'andre')::uuid, xl, xlv, 'qualified', 92, 84, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'sofia')::uuid, xl, xlv, 'qualified', 92, 81, (id_of ->> 'founder')::uuid, now() - interval '58 days'),
    ((id_of ->> 'sofia')::uuid, ai, aiv, 'pending_review', 92, null, null, null);
  insert into public.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes, created_at)
  select (id_of ->> k)::uuid, m, (id_of ->> 'founder')::uuid, '{"Data protection":4,"Accuracy":3,"Clear explanation":4,"Demonstration":3}', p, t, now() - interval '60 days' from (values
    ('maya', ai, 91, 'Clear and calm. Leave a little more quiet time during practice.'), ('andre', xl, 84, 'Strong demonstration. Name each step before clicking.'), ('sofia', xl, 81, 'Good coaching questions. Keep an eye on the closing five minutes.')) v(k, m, p, t);
  insert into public.availability_windows (user_id, purpose, starts_at, ends_at)
  select (id_of ->> v.k)::uuid, v.p::public.availability_purpose, today + make_interval(days => d, hours => v.h), today + make_interval(days => d, hours => v.h + v.len)
  from (values ('maya', 'teaching', 12, 6, 0), ('andre', 'teaching', 10, 5, 0), ('sofia', 'teaching', 15, 5, 1), ('daniel', 'mentoring', 16, 2, 1), ('elena', 'mentoring', 12, 1, 0), ('marcus', 'mentoring', 8, 2, 2)) v(k, p, h, len, skip),
    generate_series(1, 28) d where extract(isodow from today + make_interval(days => d)) < 6 and (v.skip = 0 or d % (v.skip + 1) = 0);

  -- ---------- sessions: days from today, hour, learner, instructor, module, outcome ----------
  for r in select * from (values
    (-52, 13, 'daniel', 'maya', 'ai', 'completed', 'paid', 5, 2, 4, 45, 'Practical from the first minute. I saved the prompt template and used it the next day.'),
    (-48, 11, 'marcus', 'andre', 'xl', 'completed', 'paid', 5, 2, 5, 60, 'Clear steps, and my own hands on the keyboard the whole time.'),
    (-40, 16, 'elena', 'sofia', 'xl', 'completed', 'paid', 4, 3, 4, 30, 'Very useful. I would have liked five more minutes on checking the totals.'),
    (-33, 14, 'tom', 'maya', 'ai', 'completed', 'paid', 5, 3, 5, 40, 'The review checklist alone was worth the hour.'),
    (-26, 12, 'ruth', 'andre', 'xl', 'completed', 'approved', 4, 3, 5, 90, 'Finally a refresh button instead of an afternoon of copy and paste.'),
    (-19, 13, 'marcus', 'maya', 'ai', 'completed', 'approved', 4, 2, 4, 25, 'Good pace. Helpful examples from operations.'),
    (-12, 16, 'daniel', 'sofia', 'xl', 'completed', 'estimated', 5, 2, 4, 35, 'Patient and well prepared.'),
    (-6, 13, 'tom', 'andre', 'xl', 'no_show_learner', 'estimated', null, null, null, null, 'Learner did not join.'),
    (-2, 14, 'elena', 'maya', 'ai', 'delivered', 'estimated', null, null, null, null, ''),
    (-1, 11, 'ruth', 'maya', 'ai', 'disputed', 'estimated', null, null, null, null, 'The call dropped after 25 minutes and we could not reconnect.'),
    (3, 14, 'daniel', 'maya', 'ai', 'confirmed', 'estimated', null, null, null, null, ''),
    (5, 12, 'marcus', 'andre', 'xl', 'confirmed', 'estimated', null, null, null, null, ''),
    (8, 13, 'tom', 'maya', 'ai', 'requested', null, null, null, null, null, '')
  ) v(d, h, learner, teacher, m, st, pay, rating, before, after, saved, words) loop
    n := n + 1; at := today + make_interval(days => r.d, hours => r.h);
    -- keep sample sessions on weekdays
    if extract(isodow from at) = 6 then at := at - interval '1 day' * case when r.d < 0 then 1 else -2 end; elsif extract(isodow from at) = 7 then at := at + interval '1 day' * case when r.d < 0 then -2 else 1 end; end if;
    insert into public.bookings (org_id, learner_id, instructor_id, module_id, version_id, title, software, level, objective, starts_at, ends_at, credits, status, needs_resolution, meeting_url, status_note, settlement_no, delivered_at, closed_at, created_at)
    select org, (id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid, m.id, case r.m when 'ai' then aiv else xlv end, m.title, case r.m when 'ai' then 'Microsoft Copilot' else 'Excel for Microsoft 365 (Windows)' end, 'beginner',
      case r.m when 'ai' then 'Write clearer status updates and check drafts for mistakes.' else 'Combine weekly reports without copying and pasting.' end,
      at, at + interval '60 minutes', 2, r.st::public.booking_status, r.st = 'disputed', case when r.st <> 'requested' then 'https://meet.example.com/fictional-session-' || n end,
      case when r.st in ('no_show_learner', 'disputed') then r.words else '' end, case when r.st in ('completed', 'no_show_learner') then 1 else 0 end,
      case when r.st in ('completed', 'delivered') then at + interval '65 minutes' end, case when r.st in ('completed', 'no_show_learner') then at + interval '1 day' end, at - interval '6 days'
    from public.modules m where m.id = case r.m when 'ai' then ai else xl end returning id into b;
    insert into public.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'reserve', 2, b, 'booking:' || b || ':0:reserve', title, least(at - interval '6 days', now()) from public.bookings where id = b;
    insert into public.data_rule_acknowledgments (user_id, booking_id, version) select u, b, '2026-12-draft' from unnest(array[(id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid]) u where r.st <> 'requested' or u = (id_of ->> r.learner)::uuid;
    insert into public.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.learner)::uuid, 'requested', least(at - interval '6 days', now()));
    if r.st <> 'requested' then insert into public.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, 'accepted', least(at - interval '5 days', now())); end if;
    if r.st in ('completed', 'no_show_learner') then
      insert into public.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'redeem', 2, b, 'booking:' || b || ':1:redeem', title, at + interval '1 day' from public.bookings where id = b;
      insert into public.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, case r.st when 'completed' then 'completed' else 'learner absent' end, at + interval '65 minutes');
    end if;
    if r.pay is not null then
      insert into public.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, approved_at, paid_at, payment_reference, created_at)
      select (id_of ->> r.teacher)::uuid, b, 'teaching', 60, 2000, 2000, r.pay::public.pay_status, title, case when r.pay in ('approved', 'paid') then at + interval '3 days' end,
        case when r.pay = 'paid' then at + interval '7 days' end, case when r.pay = 'paid' then 'DEMO-PAY-' || n end, least(at, now()) from public.bookings where id = b;
    end if;
    if r.rating is not null then
      insert into public.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback, created_at) values
        (b, (id_of ->> r.learner)::uuid, 'learner', r.rating, r.before, r.after, r.saved, r.words, at + interval '1 day'),
        (b, (id_of ->> r.teacher)::uuid, 'instructor', 5, null, null, null, 'Engaged learner.', at + interval '2 hours');
      insert into public.assessment_attempts (user_id, assessment_id, booking_id, answers, score, max_score, percent, passed, created_at)
      select (id_of ->> r.learner)::uuid, a.id, b, '{}', s.got, s.total, round(100.0 * s.got / s.total), 100.0 * s.got / s.total >= a.pass_percent, case a.kind when 'pre' then at - interval '1 day' else at + interval '3 hours' end
      from public.assessments a cross join lateral (select t.total, case a.kind when 'pre' then greatest(1, t.total / 2 - n % 2) else greatest(1, t.total - n % 3) end as got from (select count(*)::int as total from public.assessment_questions x where x.assessment_id = a.id) t) s
      where a.version_id = case r.m when 'ai' then aiv else xlv end and a.kind in ('pre', 'post') and s.total > 0;
    end if;
  end loop;
  insert into public.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, created_at)
  select (id_of ->> 'maya')::uuid, id, 'preparation', 30, 2000, 1000, 'estimated', 'Adapted the operations examples', now() - interval '3 days' from public.bookings where instructor_id = (id_of ->> 'maya')::uuid and status = 'delivered' limit 1;

  -- ---------- requests, conversations, operations ----------
  insert into public.custom_requests (user_id, org_id, skill, software, level, process, outcome, status, instructor_id, credits, review_note, created_at) values
    ((id_of ->> 'ruth')::uuid, org, 'Reconciling two lists in Excel', 'Excel for Microsoft 365 (Windows)', 'intermediate', 'Every month I compare two long lists by eye to find what is missing.', 'Build a comparison I can refresh and explain to my team.', 'approved', (id_of ->> 'sofia')::uuid, 2, 'Sofia is a good match for this.', now() - interval '4 days'),
    ((id_of ->> 'tom')::uuid, org, 'Turning meeting notes into action lists', 'Microsoft Copilot', 'beginner', 'After each launch meeting I retype notes into a list of owners and dates.', 'Get a reliable first draft and check it in five minutes.', 'submitted', null, null, '', now() - interval '1 day');
  insert into public.module_suggestions (org_id, requested_by, title, reason) values (org, (id_of ->> 'priya')::uuid, 'Power BI for first-time report builders', 'Several teams want shared dashboards.');
  insert into public.mentorship_requests (mentee_id, mentor_id, topic, message, starts_at, ends_at, status, meeting_url, response_note, mentee_rating, created_at) values
    ((id_of ->> 'maya')::uuid, (id_of ->> 'daniel')::uuid, 'Moving from the lab into device R&D', 'I graduate next year and would like to understand early roles in R&D.', today - interval '14 days' + interval '16 hours', today - interval '14 days' + interval '16 hours 30 minutes', 'completed', 'https://meet.example.com/fictional-talk-1', 'Happy to help.', 5, now() - interval '20 days'),
    ((id_of ->> 'andre')::uuid, (id_of ->> 'marcus')::uuid, 'Supply chain careers', 'I am choosing between two internships.', today + interval '6 days 9 hours', today + interval '6 days 9 hours 30 minutes', 'accepted', 'https://meet.example.com/fictional-talk-2', 'Looking forward to it.', null, now() - interval '2 days'),
    ((id_of ->> 'sofia')::uuid, (id_of ->> 'daniel')::uuid, 'Presenting to executives', 'I have my first presentation to a leadership team next month.', today + interval '9 days 16 hours', today + interval '9 days 16 hours 30 minutes', 'requested', null, '', null, now() - interval '5 hours');
  insert into public.incident_reports (reporter_id, subject_id, booking_id, kind, description, status, created_at)
  select learner_id, instructor_id, id, 'technical', 'The call dropped after 25 minutes and we could not reconnect.', 'open', now() - interval '20 hours' from public.bookings where status = 'disputed';
  insert into public.delivery_expenses (incurred_on, category, amount_cents, note) values (current_date - 20, 'Video meetings', 1500, 'Fictional monthly cost');
  insert into public.demo_requests (full_name, email, company, role, team_size, message) values ('Alex Moreau', 'alex@contoso.example', 'Contoso Instruments', 'HR director', '26 to 100', 'We would like to see how reporting works. (Fictional inquiry)');
  delete from public.notifications;
  insert into public.notifications (user_id, title, body, link, created_at)
  select (id_of ->> k)::uuid, t, x, l, now() - interval '5 hours' from (values
    ('maya', 'New session request', 'AI for Everyday Workplace Productivity', '/app/sessions'), ('daniel', 'Career conversation request', 'Presenting to executives', '/app/mentoring'),
    ('priya', 'Order received', 'LaunchPad will send an invoice for your Founding Corporate Pilot order.', '/app/company'), ('founder', 'A session needs a decision', 'AI for Everyday Workplace Productivity', '/admin/sessions')) v(k, t, x, l);
  return n || ' fictional sessions ready';
end $$;
revoke execute on function app.reset_demo() from public, anon, authenticated;
select app.reset_demo();

-- Visitors can change things, so put the demonstration back every night where the scheduler exists (hosted Supabase).
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('reset-exchange-demo', '0 9 * * *', 'select app.reset_demo()');
  end if;
end $$;
