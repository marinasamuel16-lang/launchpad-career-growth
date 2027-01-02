-- Demonstration data: every person, company and number here is fictional.
-- Run after the migrations, on a copy used ONLY for the demonstration. Running it again resets the demonstration.
-- It removes only accounts ending in @demo.launchpad.example, and refuses to run where Exchange holds real people.
create or replace function exchange_app.reset_demo() returns text language plpgsql security definer set search_path = '' as $$
declare
  pw text := extensions.crypt('Fictional-walkthrough-2027', extensions.gen_salt('bf'));
  r record; org uuid; ai uuid; xl uuid; aiv uuid; xlv uuid; b uuid; at timestamptz; pay exchange.pay_status; n int := 0; q uuid;
  today timestamptz := date_trunc('day', now() at time zone 'America/New_York') at time zone 'America/New_York';
  id_of jsonb := '{}';
  member_role constant text := 'authenticated';
begin
  if exists (select 1 from exchange.profiles p join auth.users u on u.id = p.id where u.email is null or u.email not like '%@demo.launchpad.example') then
    raise exception 'Exchange holds real accounts here. The demonstration needs its own copy.';
  end if;
  update exchange.platform_settings set environment = 'demo', admin_cost_per_session_cents = 500;

  truncate exchange.audit_log, exchange.delivery_expenses, exchange.demo_requests, exchange.notifications, exchange.incident_reports, exchange.mentorship_requests,
    exchange.compensation_entries, exchange.credit_ledger, exchange.credit_accounts, exchange.credit_purchases, exchange.session_reviews, exchange.practical_reviews,
    exchange.assessment_attempts, exchange.data_rule_acknowledgments, exchange.booking_events, exchange.solution_notes, exchange.bookings, exchange.module_suggestions, exchange.custom_requests,
    exchange.availability_windows, exchange.teaching_evaluations, exchange.instructor_qualifications, exchange.instructor_applications,
    exchange.organization_invites, exchange.organization_members, exchange.organizations, exchange.user_blocks, exchange.platform_admins,
    exchange.professional_profiles, exchange.eic_profiles, exchange.profiles cascade;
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
    update exchange.profiles set headline = r.head, bio = r.bio, onboarded_at = now() - interval '74 days', created_at = now() - interval '75 days' where id = (id_of ->> r.k)::uuid;
  end loop;
  -- In a project shared with the Career Hub, its sign-up step also makes Hub records for these fictional people. Remove them.
  if to_regclass('public.milestone_tasks') is not null then
    execute 'delete from public.milestones where user_id = any ($1)' using (select array_agg(value::uuid) from jsonb_each_text(id_of));
    execute 'delete from public.profiles where id = any ($1)' using (select array_agg(value::uuid) from jsonb_each_text(id_of));
  end if;
  insert into exchange.platform_admins (user_id) values ((id_of ->> 'founder')::uuid);

  update exchange.professional_profiles p set job_title = v.title, industry = 'Medical devices', job_function = v.fn, education = v.edu, leadership = v.lead, expertise = v.ex, can_teach = v.teach, wants_to_learn = v.learn,
    mentoring_enabled = v.topics <> '{}', mentoring_topics = v.topics
  from (values
    ('daniel', 'Vice President, R&D', 'Research and development', 'MS, Biomedical Engineering', 'Vice president', array['Medical devices', 'Design controls', 'Team building'], array['Career paths in R&D', 'Presenting to executives'], array['Prompt writing', 'Meeting summaries with AI'], array['Career paths', 'Leadership', 'Interviewing']),
    ('elena', 'Director of Quality', 'Quality', 'BS, Chemical Engineering', 'Director', array['Quality systems', 'Audits', 'Coaching new managers'], array['Working in regulated industries'], array['Power Query', 'Trend charts'], array['Regulated industries', 'First job advice']),
    ('marcus', 'Senior Operations Manager', 'Operations', 'BS, Supply Chain Management', 'Manager', array['Production planning', 'Lean'], array['Supply chain careers'], array['Combining weekly reports', 'AI for email'], array['Supply chain careers', 'Internships']),
    ('ruth', 'Finance Manager', 'Finance', 'MBA', 'Manager', array['Budgeting', 'Forecasting'], array['Finance for engineers'], array['Refreshable summaries'], array[]::text[]),
    ('tom', 'Program Manager', 'Project management', 'BA, Economics', 'Team lead', array['Launch planning', 'Facilitation'], array['Running good meetings'], array['Prompt templates'], array[]::text[]),
    ('priya', 'Learning and Development Lead', 'Human resources', 'MA, Organizational Psychology', 'Manager', array['Learning programs'], array['Resume reviews'], array['AI for training plans'], array[]::text[])
  ) v(k, title, fn, edu, lead, ex, teach, learn, topics) where p.user_id = (id_of ->> v.k)::uuid;
  update exchange.eic_profiles e set university = v.uni, major = v.major, graduation_year = extract(year from now())::int + v.y, interests = v.ints, career_aspirations = v.asp, can_teach = v.teach, wants_to_learn = v.learn
  from (values
    ('maya', 'Example State University', 'Biomedical Engineering', 1, array['Medical devices', 'R&D'], 'Lead a device design team.', array['AI writing tools', 'Prompt templates'], array['Design controls', 'Interviewing']),
    ('andre', 'Example Institute of Technology', 'Industrial Engineering', 2, array['Operations', 'Supply chain'], 'Run operations for a manufacturer.', array['Excel', 'Power Query'], array['Leading a team']),
    ('sofia', 'Example City College', 'Information Systems', 0, array['Finance', 'Analytics'], 'Become a financial systems analyst.', array['Excel', 'AI writing tools'], array['Corporate finance']),
    ('leah', 'Example State University', 'Statistics', 1, array['Research', 'Quality'], 'Work in clinical data.', array['Excel', 'Charts'], array['Regulated industries']),
    ('noah', 'Example City College', 'Supply Chain Management', 1, array['Operations'], 'Plan supply for a hospital network.', array['Excel'], array['Negotiation'])
  ) v(k, uni, major, y, ints, asp, teach, learn) where e.user_id = (id_of ->> v.k)::uuid;

  -- ---------- company and credits ----------
  insert into exchange.organizations (name, industry, status, approved_software, digital_limits, limits_set_at, created_by, created_at)
  values ('Northwind Devices', 'Medical devices', 'approved', array['Microsoft Copilot', 'Excel for Microsoft 365 (Windows)', 'Claude'], jsonb_build_object(
    'ai', 'Microsoft Copilot and Claude, with company accounts only. Nothing about customers, patients or unreleased products.', 'scripts', 'Only with approval', 'connections', 'No',
    'results', 'In company Microsoft 365 folders. Nothing goes outside the company.', 'off_limits', 'Patient information, quality records and anything under audit.', 'approver', 'The IT service desk'),
    now() - interval '69 days', (id_of ->> 'priya')::uuid, now() - interval '70 days') returning id into org;
  insert into exchange.organization_members (org_id, user_id, role, joined_at) select org, (id_of ->> k)::uuid, case when k = 'priya' then 'admin' else 'employee' end::exchange.org_role, now() - interval '68 days'
  from unnest(array['priya', 'daniel', 'elena', 'marcus', 'ruth', 'tom']) k;
  update exchange.organization_members set credit_limit = 8 where org_id = org and user_id = (id_of ->> 'tom')::uuid;
  insert into exchange.organization_invites (org_id, email, invited_by) values (org, 'new.colleague@northwind.example', (id_of ->> 'priya')::uuid);
  insert into exchange.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, invoice_number, requested_by, allocated_at, paid_at, created_at)
  select org, id, name, credits, price_cents, 'paid', 'DEMO-1001', (id_of ->> 'priya')::uuid, now() - interval '62 days', now() - interval '45 days', now() - interval '64 days' from exchange.credit_packages where credits = 40 order by sort limit 1 returning id into q;
  insert into exchange.credit_ledger (org_id, kind, amount, purchase_id, idempotency_key, note, created_at) values (org, 'purchase', 40, q, 'demo:purchase', 'Standard Package', now() - interval '62 days');
  insert into exchange.credit_purchases (org_id, package_id, package_name, credits, amount_cents, status, requested_by, created_at)
  select org, id, name, credits, price_cents, 'requested', (id_of ->> 'priya')::uuid, now() - interval '1 day' from exchange.credit_packages where credits = 20 order by sort limit 1;

  -- ---------- instructors ----------
  select m.id, v.id into ai, aiv from exchange.modules m join exchange.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'ai-workplace-productivity';
  select m.id, v.id into xl, xlv from exchange.modules m join exchange.module_versions v on v.module_id = m.id and v.is_current where m.slug = 'excel-workflow-automation';
  insert into exchange.instructor_applications (user_id, motivation, experience, module_ids, status, review_note, reviewed_by, reviewed_at, created_at)
  select (id_of ->> k)::uuid, 'I like helping people who are great at their job get comfortable with a new tool.', 'Two years of peer tutoring, and I use these tools every week in class projects.',
    case k when 'maya' then array[ai] when 'andre' then array[xl] else array[ai, xl] end, 'approved', 'Welcome to the pilot.', (id_of ->> 'founder')::uuid, now() - interval '66 days', now() - interval '70 days'
  from unnest(array['maya', 'andre', 'sofia']) k;
  insert into exchange.instructor_applications (user_id, motivation, experience, module_ids, created_at) values ((id_of ->> 'leah')::uuid,
    'I fix spreadsheets for new lab assistants every term and show them how, and I would like to do that for people outside the lab.', 'Three years as a lab assistant, and I run a short Excel evening for my department.', array[xl], now() - interval '1 day');
  update exchange.instructor_applications set rules_version = '2026-12-draft', rules_agreed_at = created_at;
  insert into exchange.instructor_resumes (user_id, file_name, content_base64, uploaded_at) select user_id, 'sample-resume.pdf', exchange_app.sample_resume(), created_at from exchange.instructor_applications;
  insert into exchange.instructor_projects (user_id, title, summary, link, sort) select (id_of ->> k)::uuid, t, w, l, n2 from (values
    ('maya', 'Lab notes to weekly update', 'I built a set of prompts that turns rough lab notes into a one-page update my supervisor can read in two minutes, with a checklist for catching invented numbers.', 'https://example.com/fictional-lab-update', 1),
    ('maya', 'Interview practice partner', 'A reusable prompt that plays an interviewer for a device company and gives feedback. Twelve classmates have used it.', '', 2),
    ('andre', 'Campus logistics report', 'A workbook that combines weekly delivery files from four buildings and refreshes with one button. It replaced an afternoon of copying.', 'https://example.com/fictional-logistics', 1),
    ('sofia', 'Help desk trend tracker', 'I turned a year of messy ticket exports into a refreshable summary that showed which problems kept coming back.', 'https://example.com/fictional-help-desk', 1),
    ('sofia', 'Club budget workbook', 'A budget that checks itself against bank exports and flags anything that does not match.', '', 2),
    ('leah', 'Three years of lab readings', 'I cleaned readings kept by nine different people into one table, wrote down the rules I used, and built the charts our lab now shows visitors.', 'https://example.com/fictional-lab-readings', 1),
    ('leah', 'Department Excel evening', 'A one-hour evening where people bring a boring task and leave with a faster way to do it. I have run it five times.', '', 2)) v(k, t, w, l, n2);
  insert into exchange.teaching_approaches (user_id, module_id, title, approach) select (id_of ->> k)::uuid, m, t, w from (values
    ('maya', ai, 'Turning rough notes into a clear update', 'Good for status updates, meeting summaries and long emails. I build a prompt around the update you need, test it on made-up notes, and show you why it works and where it can go wrong.'),
    ('andre', xl, 'Turning weekly files into one report that refreshes', 'Good if you copy and paste the same files every week or month. I build a report that picks up new files by itself, then show you each step so you can change it when your files change.'),
    ('sofia', xl, 'Cleaning up a messy export so you can trust it', 'Good for exports with mixed dates, blanks and duplicates. You tell me what usually goes wrong. I build the steps that fix it, with a check on the totals, and show you how to add your own.'),
    ('sofia', ai, 'Getting reliable answers from a long document', 'Good for policies, manuals and reports. I set up questions that make the tool quote the page it used, and show you how to check each answer and write new ones.'),
    ('leah', xl, 'Fixing data that many people typed in', 'Good for shared lists and logs. You describe the mess in general terms. I build the fixes on a made-up list shaped like yours, and show you how to run them again.')) v(k, m, t, w);
  insert into exchange.instructor_qualifications (user_id, module_id, version_id, status, test_score, rubric_score, verified_by, verified_at) values
    ((id_of ->> 'maya')::uuid, ai, aiv, 'qualified', 100, 91, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'andre')::uuid, xl, xlv, 'qualified', 92, 84, (id_of ->> 'founder')::uuid, now() - interval '60 days'),
    ((id_of ->> 'sofia')::uuid, xl, xlv, 'qualified', 92, 81, (id_of ->> 'founder')::uuid, now() - interval '58 days'),
    ((id_of ->> 'sofia')::uuid, ai, aiv, 'pending_review', 92, null, null, null);
  insert into exchange.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes, created_at)
  select (id_of ->> k)::uuid, m, (id_of ->> 'founder')::uuid, '{"Data rules":4,"Accuracy":3,"Solving it":4,"Teaching how":3}', p, t, now() - interval '60 days' from (values
    ('maya', ai, 91, 'Solved it within every limit. Ask one more question before you start building.'), ('andre', xl, 84, 'Strong solution. Say why you chose each tool as you go.'), ('sofia', xl, 81, 'Good questions at the start. Leave more time for handing it over.')) v(k, m, p, t);
  insert into exchange.availability_windows (user_id, purpose, starts_at, ends_at)
  select (id_of ->> v.k)::uuid, v.p::exchange.availability_purpose, today + make_interval(days => d, hours => v.h), today + make_interval(days => d, hours => v.h + v.len)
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
    insert into exchange.bookings (org_id, learner_id, instructor_id, module_id, version_id, title, software, level, objective, problem, limits, starts_at, ends_at, credits, status, needs_resolution, meeting_url, status_note, settlement_no, delivered_at, closed_at, created_at)
    select org, (id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid, m.id, case r.m when 'ai' then aiv else xlv end, m.title, case r.m when 'ai' then 'Microsoft Copilot' else 'Excel for Microsoft 365 (Windows)' end, 'beginner',
      case r.m when 'ai' then 'I rewrite rough meeting notes into a weekly update, and it takes me an hour.' else 'I copy five weekly files into one report by hand.' end,
      case r.m when 'ai' then jsonb_build_object('today', 'Every Friday I read my notes twice and type the update from scratch.', 'result', 'A clear one-page draft I can check and send in ten minutes.', 'users', 'My leadership team', 'costly', 'A wrong date or an invented decision')
        else jsonb_build_object('today', 'Each Monday I open five files and paste them under each other.', 'result', 'One report that picks up the new files and has totals I can trust.', 'users', 'The operations review', 'costly', 'A missing file that nobody notices') end,
      (select digital_limits || jsonb_build_object('programs', approved_software, 'extra', '') from exchange.organizations where id = org),
      at, at + interval '60 minutes', 2, r.st::exchange.booking_status, r.st = 'disputed', case when r.st <> 'requested' then 'https://meet.example.com/fictional-session-' || n end,
      case when r.st in ('no_show_learner', 'disputed') then r.words else '' end, case when r.st in ('completed', 'no_show_learner') then 1 else 0 end,
      case when r.st in ('completed', 'delivered') then at + interval '65 minutes' end, case when r.st in ('completed', 'no_show_learner') then at + interval '1 day' end, at - interval '6 days'
    from exchange.modules m where m.id = case r.m when 'ai' then ai else xl end returning id into b;
    insert into exchange.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'reserve', 2, b, 'booking:' || b || ':0:reserve', title, least(at - interval '6 days', now()) from exchange.bookings where id = b;
    insert into exchange.data_rule_acknowledgments (user_id, booking_id, version) select u, b, '2026-12-draft' from unnest(array[(id_of ->> r.learner)::uuid, (id_of ->> r.teacher)::uuid]) u where r.st <> 'requested' or u = (id_of ->> r.learner)::uuid;
    insert into exchange.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.learner)::uuid, 'requested', least(at - interval '6 days', now()));
    if r.st <> 'requested' then insert into exchange.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, 'accepted', least(at - interval '5 days', now())); end if;
    if r.st in ('completed', 'no_show_learner') then
      insert into exchange.credit_ledger (org_id, kind, amount, booking_id, idempotency_key, note, created_at) select org, 'redeem', 2, b, 'booking:' || b || ':1:redeem', title, at + interval '1 day' from exchange.bookings where id = b;
      insert into exchange.booking_events (booking_id, actor_id, event, created_at) values (b, (id_of ->> r.teacher)::uuid, case r.st when 'completed' then 'completed' else 'learner absent' end, at + interval '65 minutes');
    end if;
    if r.st in ('completed', 'delivered') then
      insert into exchange.solution_notes (booking_id, note, updated_at) values (b, case r.m when 'ai' then jsonb_build_object(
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
      insert into exchange.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, approved_at, paid_at, payment_reference, created_at)
      select (id_of ->> r.teacher)::uuid, b, 'teaching', 60, 2000, 2000, r.pay::exchange.pay_status, title, case when r.pay in ('approved', 'paid') then at + interval '3 days' end,
        case when r.pay = 'paid' then at + interval '7 days' end, case when r.pay = 'paid' then 'DEMO-PAY-' || n end, least(at, now()) from exchange.bookings where id = b;
    end if;
    if r.rating is not null then
      insert into exchange.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback, solved, can_repeat, created_at) values
        (b, (id_of ->> r.learner)::uuid, 'learner', r.rating, r.before, r.after, r.saved, r.words, case when r.rating = 4 and r.learner = 'elena' then 'partly' else 'yes' end, case when r.after < 4 then 'partly' else 'yes' end, at + interval '1 day'),
        (b, (id_of ->> r.teacher)::uuid, 'instructor', 5, null, null, null, 'Clear about what a good result looks like.', null, null, at + interval '2 hours');
    end if;
  end loop;
  insert into exchange.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, status, note, created_at)
  select (id_of ->> 'maya')::uuid, id, 'preparation', 30, 2000, 1000, 'estimated', 'Read the problem and built made-up notes', now() - interval '3 days' from exchange.bookings where instructor_id = (id_of ->> 'maya')::uuid and status = 'delivered' limit 1;

  -- ---------- requests, conversations, operations ----------
  insert into exchange.custom_requests (user_id, org_id, skill, software, level, process, outcome, status, instructor_id, credits, review_note, created_at) values
    ((id_of ->> 'ruth')::uuid, org, 'Reconciling two lists in Excel', 'Excel for Microsoft 365 (Windows)', 'intermediate', 'Every month I compare two long lists by eye to find what is missing.', 'Build a comparison I can refresh and explain to my team.', 'approved', (id_of ->> 'sofia')::uuid, 2, 'Sofia is a good match for this.', now() - interval '4 days'),
    ((id_of ->> 'tom')::uuid, org, 'Turning meeting notes into action lists', 'Microsoft Copilot', 'beginner', 'After each launch meeting I retype notes into a list of owners and dates.', 'Get a reliable first draft and check it in five minutes.', 'submitted', null, null, '', now() - interval '1 day');
  insert into exchange.module_suggestions (org_id, requested_by, title, reason) values (org, (id_of ->> 'priya')::uuid, 'Power BI for first-time report builders', 'Several teams want shared dashboards.');
  insert into exchange.mentorship_requests (mentee_id, mentor_id, topic, message, starts_at, ends_at, status, meeting_url, response_note, mentee_rating, created_at) values
    ((id_of ->> 'maya')::uuid, (id_of ->> 'daniel')::uuid, 'Moving from the lab into device R&D', 'I graduate next year and would like to understand early roles in R&D.', today - interval '14 days' + interval '16 hours', today - interval '14 days' + interval '16 hours 30 minutes', 'completed', 'https://meet.example.com/fictional-talk-1', 'Happy to help.', 5, now() - interval '20 days'),
    ((id_of ->> 'andre')::uuid, (id_of ->> 'marcus')::uuid, 'Supply chain careers', 'I am choosing between two internships.', today + interval '6 days 9 hours', today + interval '6 days 9 hours 30 minutes', 'accepted', 'https://meet.example.com/fictional-talk-2', 'Looking forward to it.', null, now() - interval '2 days'),
    ((id_of ->> 'sofia')::uuid, (id_of ->> 'daniel')::uuid, 'Presenting to executives', 'I have my first presentation to a leadership team next month.', today + interval '9 days 16 hours', today + interval '9 days 16 hours 30 minutes', 'requested', null, '', null, now() - interval '5 hours');
  insert into exchange.incident_reports (reporter_id, subject_id, booking_id, kind, description, status, created_at)
  select learner_id, instructor_id, id, 'technical', 'The call dropped after 25 minutes and we could not reconnect.', 'open', now() - interval '20 hours' from exchange.bookings where status = 'disputed';
  insert into exchange.delivery_expenses (incurred_on, category, amount_cents, note) values (current_date - 20, 'Video meetings', 1500, 'Fictional monthly cost');
  insert into exchange.demo_requests (full_name, email, company, role, team_size, message) values ('Alex Moreau', 'alex@contoso.example', 'Contoso Instruments', 'HR director', '26 to 100', 'We would like to see how reporting works. (Fictional inquiry)');
  delete from exchange.notifications;
  insert into exchange.notifications (user_id, title, body, link, created_at)
  select (id_of ->> k)::uuid, t, x, l, now() - interval '5 hours' from (values
    ('maya', 'A professional brought you a problem', 'AI for Everyday Workplace Productivity', '/app/sessions'), ('daniel', 'Career conversation request', 'Presenting to executives', '/app/mentoring'),
    ('priya', 'Order received', 'LaunchPad will send an invoice for your Founding Corporate Pilot order.', '/app/company'), ('founder', 'A session needs a decision', 'AI for Everyday Workplace Productivity', '/admin/sessions')) v(k, t, x, l);
  return n || ' fictional sessions ready';
end $$;
revoke execute on function exchange_app.reset_demo() from public, anon, authenticated;
select exchange_app.reset_demo();

-- Visitors can change things, so put the demonstration back every night where the scheduler exists (hosted Supabase).
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('reset-exchange-demo', '0 9 * * *', 'select exchange_app.reset_demo()');
  end if;
end $$;
