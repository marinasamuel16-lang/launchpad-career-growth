-- Teaching their own way. A module is a set of learning objectives. Students show what they have built and how they would
-- teach it, and LaunchPad reviews each person's resume and projects first. The test, the two written exercises and the
-- scored practice lesson still come after that review.

alter table exchange.instructor_applications add column rules_version text, add column rules_agreed_at timestamptz;

create table exchange.instructor_projects (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  title text not null check (length(title) between 3 and 120),
  summary text not null check (length(summary) between 20 and 1000),
  link text not null default '' check (link = '' or (link ~ '^https://[^\s]+$' and length(link) <= 500)),
  sort int not null default 0
);
create index on exchange.instructor_projects (user_id);
create table exchange.teaching_approaches (
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  module_id uuid not null references exchange.modules (id) on delete cascade,
  title text not null check (length(title) between 5 and 120),
  approach text not null check (length(approach) between 40 and 1500),
  updated_at timestamptz not null default now(),
  primary key (user_id, module_id)
);
-- Personal information: only the applicant and LaunchPad can open it. Never shown to professionals or companies.
create table exchange.instructor_resumes (
  user_id uuid primary key references exchange.profiles (id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 160),
  content_base64 text not null check (length(content_base64) <= 4000000),
  uploaded_at timestamptz not null default now()
);
alter table exchange.instructor_projects enable row level security;
alter table exchange.teaching_approaches enable row level security;
alter table exchange.instructor_resumes enable row level security;
revoke all on exchange.instructor_projects, exchange.teaching_approaches, exchange.instructor_resumes from anon, authenticated;
grant select on exchange.instructor_projects, exchange.teaching_approaches, exchange.instructor_resumes to authenticated;
create policy "visible projects" on exchange.instructor_projects for select to authenticated using (exchange_app.can_view_profile(user_id));
create policy "visible approaches" on exchange.teaching_approaches for select to authenticated using (exchange_app.can_view_profile(user_id));
create policy "own resume" on exchange.instructor_resumes for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());

-- Someone whose approval was withdrawn is no longer listed, so their profile closes too.
create or replace function exchange_app.can_view_profile(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_user = auth.uid() or exchange_app.is_admin() or (exchange_app.is_active() and (
    exists (select 1 from exchange.bookings b where (b.learner_id = auth.uid() and b.instructor_id = p_user)
                                               or (b.instructor_id = auth.uid() and b.learner_id = p_user))
    or exists (select 1 from exchange.mentorship_requests m where (m.mentee_id = auth.uid() and m.mentor_id = p_user)
                                                              or (m.mentor_id = auth.uid() and m.mentee_id = p_user))
    or exists (select 1 from exchange.organization_members me join exchange.organization_members them on them.org_id = me.org_id
               where me.user_id = auth.uid() and me.role = 'admin' and me.active and them.user_id = p_user)
    or (not exchange_app.blocked(p_user) and (
      (exchange_app.is_approved_instructor(p_user) and exists (select 1 from exchange.instructor_qualifications q
              where q.user_id = p_user and q.status = 'qualified'))
      or exists (select 1 from exchange.professional_profiles pp join exchange.profiles p on p.id = pp.user_id
                 where pp.user_id = p_user and pp.mentoring_enabled and p.status = 'active'))))) $$;

-- The demonstration never accepts a real resume. It stores this fictional one instead.
create function exchange_app.sample_resume() returns text language sql immutable set search_path = '' as $$
  select 'JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUl0gL0NvdW50IDEgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvQ29udGVudHMgNCAwIFIgL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgNSAwIFIgPj4gPj4gPj4KZW5kb2JqCjQgMCBvYmoKPDwgL0xlbmd0aCAzNzggPj4Kc3RyZWFtCkJUIDcyIDcyMCBUZAovRjEgMjAgVGYgKFNhbXBsZSByZXN1bWUpIFRqIDAgLTI4IFRkCi9GMSAxMSBUZiAoVGhpcyBpcyBhIGZpY3Rpb25hbCBkb2N1bWVudCBmb3IgdGhlIExhdW5jaFBhZCBFeGNoYW5nZSBkZW1vbnN0cmF0aW9uLikgVGogMCAtMjggVGQKL0YxIDExIFRmIChFZHVjYXRpb246IEV4YW1wbGUgU3RhdGUgVW5pdmVyc2l0eSwgY2xhc3Mgb2YgbmV4dCB5ZWFyKSBUaiAwIC0yOCBUZAovRjEgMTEgVGYgKFByb2plY3RzOiBsYWIgZGF0YSBjbGVhbnVwIHdvcmtib29rLCBjYW1wdXMgY2x1YiByZXBvcnRpbmcgdGVtcGxhdGUpIFRqIDAgLTI4IFRkCi9GMSAxMSBUZiAoRXhwZXJpZW5jZTogcGVlciB0dXRvciwgdHdvIHllYXJzKSBUaiAwIC0yOCBUZApFVAplbmRzdHJlYW0KZW5kb2JqCjUgMCBvYmoKPDwgL1R5cGUgL0ZvbnQgL1N1YnR5cGUgL1R5cGUxIC9CYXNlRm9udCAvSGVsdmV0aWNhID4+CmVuZG9iagp4cmVmCjAgNgowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMDkgMDAwMDAgbiAKMDAwMDAwMDA1OCAwMDAwMCBuIAowMDAwMDAwMTE1IDAwMDAwIG4gCjAwMDAwMDAyNDEgMDAwMDAgbiAKMDAwMDAwMDY3MCAwMDAwMCBuIAp0cmFpbGVyCjw8IC9TaXplIDYgL1Jvb3QgMSAwIFIgPj4Kc3RhcnR4cmVmCjc0MAolJUVPRgo=' $$;

create function exchange_app.store_showcase(p_user uuid, p_projects jsonb, p_approaches jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare x jsonb;
begin
  if jsonb_typeof(p_projects) is distinct from 'array' or jsonb_array_length(p_projects) not between 1 and 5 then perform exchange_app.fail('Add between one and five projects.'); end if;
  if jsonb_typeof(p_approaches) is distinct from 'array' or jsonb_array_length(p_approaches) not between 1 and 20 then perform exchange_app.fail('Choose at least one module to teach.'); end if;
  for x in select value from jsonb_array_elements(p_projects) loop
    if length(trim(coalesce(x ->> 'title', ''))) not between 3 and 120 or length(trim(coalesce(x ->> 'summary', ''))) not between 20 and 1000 then
      perform exchange_app.fail('Give each project a name and a sentence or two about what you did.'); end if;
    if trim(coalesce(x ->> 'link', '')) <> '' and (trim(x ->> 'link') !~ '^https://[^\s]+$' or length(trim(x ->> 'link')) > 500) then perform exchange_app.fail('Project links need to start with https:// and be under 500 characters.'); end if;
  end loop;
  for x in select value from jsonb_array_elements(p_approaches) loop
    if not exists (select 1 from exchange.modules m where m.id = (x ->> 'module_id')::uuid and m.status = 'published') then perform exchange_app.fail('That module is not available.'); end if;
    if length(trim(coalesce(x ->> 'title', ''))) not between 5 and 120 or length(trim(coalesce(x ->> 'approach', ''))) not between 40 and 1500 then
      perform exchange_app.fail('For each module, name your session and describe how you would teach it in a few sentences.'); end if;
  end loop;
  delete from exchange.instructor_projects where user_id = p_user;
  insert into exchange.instructor_projects (user_id, title, summary, link, sort)
  select p_user, trim(value ->> 'title'), trim(value ->> 'summary'), trim(coalesce(value ->> 'link', '')), ordinality from jsonb_array_elements(p_projects) with ordinality;
  insert into exchange.teaching_approaches (user_id, module_id, title, approach)
  select distinct on (1, 2) p_user, (value ->> 'module_id')::uuid, trim(value ->> 'title'), trim(value ->> 'approach') from jsonb_array_elements(p_approaches)
  on conflict (user_id, module_id) do update set title = excluded.title, approach = excluded.approach, updated_at = now();
end $$;

drop function exchange.apply_to_teach(text, text, uuid[]);
create function exchange.apply_to_teach(p_motivation text, p_experience text, p_projects jsonb, p_approaches jsonb, p_agreed boolean, p_resume_name text, p_resume text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active(); s exchange.platform_settings;
begin
  select * into s from exchange.platform_settings;
  if (select kind from exchange.profiles where id = me) <> 'eic' then perform exchange_app.fail('Teaching is open to students and early-career accounts.'); end if;
  if p_agreed is not true then perform exchange_app.fail('Please agree to the data-sharing rules.', 'rules'); end if;
  if length(trim(coalesce(p_motivation, ''))) < 20 or length(trim(coalesce(p_experience, ''))) < 20 then perform exchange_app.fail('Please write at least a sentence or two for each answer.'); end if;
  if s.environment = 'demo' then
    if coalesce(p_resume, '') <> '' then perform exchange_app.fail('This is the demonstration, so it does not accept real resumes.', 'demo'); end if;
    p_resume_name := 'sample-resume.pdf'; p_resume := exchange_app.sample_resume();
  end if;
  if coalesce(p_resume, '') = '' then perform exchange_app.fail('Please attach your resume.'); end if;
  if left(p_resume, 6) <> 'JVBERi' or p_resume !~ '^[A-Za-z0-9+/]+=*$' then perform exchange_app.fail('Please attach your resume as a PDF.'); end if;
  if length(p_resume) > 4000000 then perform exchange_app.fail('That file is too large. Please use a PDF under 3 MB.'); end if;
  insert into exchange.instructor_applications (user_id, motivation, experience, module_ids, rules_version, rules_agreed_at)
  values (me, trim(p_motivation), trim(p_experience), '{}', s.data_rules_version, now())
  on conflict (user_id) do update set motivation = excluded.motivation, experience = excluded.experience, rules_version = excluded.rules_version, rules_agreed_at = excluded.rules_agreed_at,
    status = 'submitted', created_at = now(), review_note = '' where exchange.instructor_applications.status = 'rejected';
  if not found then perform exchange_app.fail('Your application is already with us.'); end if;
  delete from exchange.teaching_approaches where user_id = me;
  perform exchange_app.store_showcase(me, p_projects, p_approaches);
  update exchange.instructor_applications set module_ids = (select array_agg(module_id) from exchange.teaching_approaches where user_id = me) where user_id = me;
  insert into exchange.instructor_resumes (user_id, file_name, content_base64) values (me, left(coalesce(nullif(trim(p_resume_name), ''), 'resume.pdf'), 160), p_resume)
  on conflict (user_id) do update set file_name = excluded.file_name, content_base64 = excluded.content_base64, uploaded_at = now();
  perform exchange_app.notify_admins('New instructor application', (select full_name from exchange.profiles where id = me), '/admin/instructors');
end $$;

-- An approved instructor keeps their projects and approach current. A module they add still needs its test and practice lesson.
create function exchange.save_showcase(p_projects jsonb, p_approaches jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  if not exchange_app.is_approved_instructor(me) then perform exchange_app.fail('LaunchPad approves instructors first.'); end if;
  perform exchange_app.store_showcase(me, p_projects, p_approaches);
end $$;
create function exchange.delete_resume() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_app.need_active();
begin
  if exists (select 1 from exchange.instructor_applications where user_id = me and status = 'submitted') then perform exchange_app.fail('You can delete it once LaunchPad has decided on your application.'); end if;
  delete from exchange.instructor_resumes where user_id = me;
end $$;

-- Each module version carries its own practice lesson standard, because the modules are scored on different things.
-- The first score is always the one about data rules, which needs at least a 3.
alter table exchange.module_versions add column lesson_standard jsonb not null default
  '{"scores": ["Data protection", "Accuracy", "Clear explanation", "Demonstration", "Coaching", "Active practice", "Critical review", "Time and close"], "exercises": ["Finding mistakes", "Practical test"]}'
  check (jsonb_typeof(lesson_standard -> 'scores') = 'array' and jsonb_array_length(lesson_standard -> 'scores') between 1 and 12 and jsonb_typeof(lesson_standard -> 'exercises') = 'array');
create or replace function exchange.admin_review_qualification(p_qualification uuid, p_action text, p_scores jsonb, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare q exchange.instructor_qualifications; pct int; low int; std jsonb; rubric text[]; ex text;
begin
  perform exchange_app.need_admin();
  select * into q from exchange.instructor_qualifications where id = p_qualification for update;
  if q.id is null then perform exchange_app.fail('Qualification not found.'); end if;
  if p_action in ('qualify', 'retry') then
    if q.status <> 'pending_review' then perform exchange_app.fail('The instructor needs to pass the qualification test first.'); end if;
    if exists (select 1 from exchange.teaching_evaluations where instructor_id = q.user_id and module_id = q.module_id and created_at > now() - interval '7 days') then
      perform exchange_app.fail('This instructor was scored in the last 7 days. They can try again after that.'); end if;
    -- The written standard that came with this version of the module.
    select lesson_standard into std from exchange.module_versions where id = q.version_id;
    select array_agg(value order by ordinality) into rubric from jsonb_array_elements_text(std -> 'scores') with ordinality;
    if exists (select 1 from unnest(rubric) r where coalesce(p_scores ->> r, '') !~ '^[1-4]$') then perform exchange_app.fail('Score every part of the practice lesson from 1 to 4.'); end if;
    select round(100.0 * sum((p_scores ->> r)::int) / (4 * cardinality(rubric))), min((p_scores ->> r)::int) into pct, low from unnest(rubric) r;
    if p_action = 'qualify' then
      for ex in select value from jsonb_array_elements_text(std -> 'exercises') loop
        if (p_scores -> ex) is distinct from 'true'::jsonb then perform exchange_app.fail('Confirm that the instructor passed every written exercise.'); end if;
      end loop;
      if (p_scores ->> rubric[1])::int < 3 then perform exchange_app.fail(rubric[1] || ' needs a score of at least 3.'); end if;
      if low < 2 then perform exchange_app.fail('A score of 1 on any part means the instructor cannot be approved yet.'); end if;
      if (select avg((p_scores ->> r)::int) from unnest(rubric) r) < 3 then perform exchange_app.fail('The practice lesson needs an average of at least 3.'); end if;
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
drop function exchange.module_instructors(uuid);
create function exchange.module_instructors(p_module uuid) returns table (user_id uuid, full_name text, headline text, bio text, university text, major text,
  graduation_year int, rating numeric, reviews bigint, sessions bigint, session_title text, approach text, projects jsonb) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, e.university, e.major, e.graduation_year,
    (select round(avg(r.rating), 1) from exchange.session_reviews r join exchange.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange.session_reviews r join exchange.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange.bookings b where b.instructor_id = p.id and b.status = 'completed'), t.title, t.approach,
    (select coalesce(jsonb_agg(jsonb_build_object('title', j.title, 'summary', j.summary, 'link', j.link) order by j.sort), '[]') from exchange.instructor_projects j where j.user_id = p.id)
  from exchange.instructor_qualifications q join exchange.profiles p on p.id = q.user_id left join exchange.eic_profiles e on e.user_id = p.id
    left join exchange.teaching_approaches t on t.user_id = p.id and t.module_id = p_module
  where q.module_id = p_module and q.status = 'qualified' and exchange_app.is_approved_instructor(p.id) and not exchange_app.blocked(p.id) and p.id <> auth.uid()
  order by p.full_name;
end $$;

-- Resumes and showcases leave with the person. Declined applicants' resumes follow the free-text retention period.
create function exchange_app.forget_showcase() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from exchange.instructor_projects where user_id = old.user_id;
  delete from exchange.teaching_approaches where user_id = old.user_id;
  delete from exchange.instructor_resumes where user_id = old.user_id;
  return old;
end $$;
create trigger forget_showcase after delete on exchange.eic_profiles for each row execute function exchange_app.forget_showcase();
create or replace function exchange.admin_run_retention() returns jsonb language plpgsql security definer set search_path = '' as $$
declare s exchange.platform_settings; a int; b int; c int; d int; e int;
begin
  perform exchange_app.need_admin(); select * into s from exchange.platform_settings;
  delete from exchange.notifications where created_at < now() - make_interval(days => s.retain_notifications_days); get diagnostics a = row_count;
  delete from exchange.demo_requests where created_at < now() - make_interval(days => s.retain_leads_days) and status in ('won', 'closed'); get diagnostics b = row_count;
  update exchange.bookings set objective = '' where closed_at < now() - make_interval(days => s.retain_free_text_days) and objective <> ''; get diagnostics c = row_count;
  update exchange.mentorship_requests set message = '' where ends_at < now() - make_interval(days => s.retain_free_text_days) and message <> ''; get diagnostics d = row_count;
  delete from exchange.instructor_resumes r using exchange.instructor_applications p where p.user_id = r.user_id and p.status = 'rejected'
    and p.reviewed_at < now() - make_interval(days => s.retain_free_text_days); get diagnostics e = row_count;
  perform exchange_app.audit('retention.run', 'settings', '1', jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d, 'resumes', e));
  return jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d, 'resumes', e);
end $$;

revoke execute on function exchange_app.sample_resume(), exchange_app.store_showcase(uuid, jsonb, jsonb), exchange_app.forget_showcase() from public, anon, authenticated;
revoke execute on function exchange.apply_to_teach(text, text, jsonb, jsonb, boolean, text, text), exchange.save_showcase(jsonb, jsonb), exchange.delete_resume(), exchange.module_instructors(uuid) from public, anon;
grant execute on function exchange.apply_to_teach(text, text, jsonb, jsonb, boolean, text, text), exchange.save_showcase(jsonb, jsonb), exchange.delete_resume(), exchange.module_instructors(uuid) to authenticated;
