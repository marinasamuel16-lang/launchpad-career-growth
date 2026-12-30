-- Who may read what. Members get no direct write access to anything that carries
-- money, status or trust: those go through the functions in the next migration.

-- ---------- helpers used by policies ----------
create function app.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_admins a join public.profiles p on p.id = a.user_id
                 where a.user_id = auth.uid() and p.status = 'active') $$;
create function app.is_active() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid() and status = 'active') $$;
create function app.is_org_admin(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (select 1 from public.organization_members
    where org_id = p_org and user_id = auth.uid() and active and role = 'admin') $$;
create function app.is_org_member(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (select 1 from public.organization_members
    where org_id = p_org and user_id = auth.uid() and active) $$;
create function app.is_approved_instructor(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.instructor_applications a join public.profiles p on p.id = a.user_id
    where a.user_id = p_user and a.status = 'approved' and p.status = 'active') $$;
create function app.blocked(p_other uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.user_blocks where (blocker_id = auth.uid() and blocked_id = p_other)
                                                     or (blocker_id = p_other and blocked_id = auth.uid())) $$;
create function app.can_view_profile(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_user = auth.uid() or app.is_admin() or (app.is_active() and (
    exists (select 1 from public.bookings b where (b.learner_id = auth.uid() and b.instructor_id = p_user)
                                               or (b.instructor_id = auth.uid() and b.learner_id = p_user))
    or exists (select 1 from public.mentorship_requests m where (m.mentee_id = auth.uid() and m.mentor_id = p_user)
                                                              or (m.mentor_id = auth.uid() and m.mentee_id = p_user))
    or exists (select 1 from public.organization_members me join public.organization_members them on them.org_id = me.org_id
               where me.user_id = auth.uid() and me.role = 'admin' and me.active and them.user_id = p_user)
    or (not app.blocked(p_user) and (
      exists (select 1 from public.instructor_qualifications q join public.profiles p on p.id = q.user_id
              where q.user_id = p_user and q.status = 'qualified' and p.status = 'active')
      or exists (select 1 from public.professional_profiles pp join public.profiles p on p.id = pp.user_id
                 where pp.user_id = p_user and pp.mentoring_enabled and p.status = 'active'))))) $$;
create function app.has_module_session(p_version uuid, p_after boolean default false) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.bookings b join public.module_versions v on v.id = p_version
    where b.module_id = v.module_id and b.learner_id = auth.uid()
      and (b.status in ('delivered', 'completed', 'disputed') or (not p_after and b.status in ('confirmed', 'incomplete')))) $$;
create function app.can_read_material(p_material uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_admin() or (app.is_active() and exists (
    select 1 from public.module_materials m where m.id = p_material
      and (app.is_approved_instructor(auth.uid()) or (m.audience = 'learner' and app.has_module_session(m.version_id, m.after_session))))) $$;
create function app.can_take_assessment(p_assessment uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_admin() or (app.is_active() and exists (
    select 1 from public.assessments a where a.id = p_assessment
      and case when a.kind = 'qualification' then app.is_approved_instructor(auth.uid())
               else app.has_module_session(a.version_id, a.kind in ('post', 'practical')) end)) $$;

-- ---------- lock everything, then open what is needed ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
revoke all on schema app from public;
grant usage on schema app to anon, authenticated, service_role;
revoke execute on all functions in schema app from public;
grant execute on function app.is_admin(), app.is_active(), app.is_org_admin(uuid), app.is_org_member(uuid),
  app.is_approved_instructor(uuid), app.blocked(uuid), app.can_view_profile(uuid), app.has_module_session(uuid, boolean),
  app.can_read_material(uuid), app.can_take_assessment(uuid) to authenticated, anon;

-- public pages: catalog and packages
grant select on public.modules, public.module_versions, public.credit_packages to anon, authenticated;
create policy "published modules" on public.modules for select using (status = 'published' or app.is_admin());
create policy "versions of published modules" on public.module_versions for select
  using (app.is_admin() or exists (select 1 from public.modules m where m.id = module_id and m.status = 'published'));
create policy "active packages" on public.credit_packages for select using (active or app.is_admin());

-- own profile, with only the harmless columns writable
grant select on public.profiles, public.eic_profiles, public.professional_profiles to authenticated;
grant update (full_name, headline, bio, timezone) on public.profiles to authenticated;
grant insert, update on public.eic_profiles, public.professional_profiles to authenticated;
create policy "visible people" on public.profiles for select to authenticated using (app.can_view_profile(id));
create policy "edit self" on public.profiles for update to authenticated
  using (id = auth.uid() and status = 'active') with check (id = auth.uid());
create policy "visible students" on public.eic_profiles for select to authenticated using (app.can_view_profile(user_id));
create policy "add own student profile" on public.eic_profiles for insert to authenticated with check (user_id = auth.uid() and app.is_active());
create policy "edit own student profile" on public.eic_profiles for update to authenticated
  using (user_id = auth.uid() and app.is_active()) with check (user_id = auth.uid());
create policy "visible professionals" on public.professional_profiles for select to authenticated using (app.can_view_profile(user_id));
create policy "add own professional profile" on public.professional_profiles for insert to authenticated
  with check (user_id = auth.uid() and app.is_active()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.kind = 'professional'));
create policy "edit own professional profile" on public.professional_profiles for update to authenticated
  using (user_id = auth.uid() and app.is_active()) with check (user_id = auth.uid());
grant select on public.platform_admins to authenticated;
create policy "own admin flag" on public.platform_admins for select to authenticated using (user_id = auth.uid() or app.is_admin());
grant select, insert, delete on public.user_blocks to authenticated;
create policy "own blocks" on public.user_blocks for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- companies
grant select on public.organizations, public.organization_members, public.organization_invites, public.credit_accounts,
  public.credit_ledger, public.credit_purchases, public.module_suggestions to authenticated;
create policy "own company" on public.organizations for select to authenticated using (app.is_org_member(id) or app.is_admin());
create policy "company people" on public.organization_members for select to authenticated
  using (user_id = auth.uid() or app.is_org_admin(org_id) or app.is_admin());
create policy "company invites" on public.organization_invites for select to authenticated using (app.is_org_admin(org_id) or app.is_admin());
create policy "company balance" on public.credit_accounts for select to authenticated using (app.is_org_member(org_id) or app.is_admin());
create policy "company ledger" on public.credit_ledger for select to authenticated using (app.is_org_admin(org_id) or app.is_admin());
create policy "company purchases" on public.credit_purchases for select to authenticated using (app.is_org_admin(org_id) or app.is_admin());
create policy "company suggestions" on public.module_suggestions for select to authenticated using (app.is_org_admin(org_id) or app.is_admin());

-- curriculum: instructor material only for approved instructors, learner material only with a session
grant select on public.module_materials, public.material_files, public.assessments, public.assessment_questions to authenticated;
create policy "permitted materials" on public.module_materials for select to authenticated using (app.can_read_material(id));
create policy "permitted files" on public.material_files for select to authenticated using (app.can_read_material(material_id));
create policy "permitted assessments" on public.assessments for select to authenticated using (app.can_take_assessment(id));
create policy "permitted questions" on public.assessment_questions for select to authenticated using (app.can_take_assessment(assessment_id));
grant select on public.assessment_keys to authenticated;
create policy "keys are admin only" on public.assessment_keys for select to authenticated using (app.is_admin());

-- instructors
grant select on public.instructor_applications, public.instructor_qualifications, public.teaching_evaluations,
  public.compensation_entries, public.availability_windows to authenticated;
create policy "own application" on public.instructor_applications for select to authenticated using (user_id = auth.uid() or app.is_admin());
create policy "own qualifications" on public.instructor_qualifications for select to authenticated using (user_id = auth.uid() or app.is_admin());
create policy "own evaluations" on public.teaching_evaluations for select to authenticated using (instructor_id = auth.uid() or app.is_admin());
create policy "own pay" on public.compensation_entries for select to authenticated using (instructor_id = auth.uid() or app.is_admin());
create policy "own availability" on public.availability_windows for select to authenticated using (user_id = auth.uid() or app.is_admin());

-- sessions: the two participants and LaunchPad. Company admins only get the summaries in org_report().
grant select on public.bookings, public.booking_events, public.assessment_attempts, public.session_reviews, public.practical_reviews,
  public.data_rule_acknowledgments, public.custom_requests to authenticated;
create policy "own sessions" on public.bookings for select to authenticated
  using (learner_id = auth.uid() or instructor_id = auth.uid() or app.is_admin());
create policy "own session history" on public.booking_events for select to authenticated
  using (exists (select 1 from public.bookings b where b.id = booking_id));
create policy "own practical scores" on public.practical_reviews for select to authenticated
  using (exists (select 1 from public.bookings b where b.id = booking_id));
create policy "own attempts" on public.assessment_attempts for select to authenticated using (user_id = auth.uid() or app.is_admin());
create policy "own or received reviews" on public.session_reviews for select to authenticated using (
  author_id = auth.uid() or app.is_admin() or (author_role = 'learner' and exists (
    select 1 from public.bookings b where b.id = booking_id and b.instructor_id = auth.uid())));
create policy "own acknowledgments" on public.data_rule_acknowledgments for select to authenticated using (user_id = auth.uid() or app.is_admin());
create policy "own custom requests" on public.custom_requests for select to authenticated
  using (user_id = auth.uid() or instructor_id = auth.uid() or app.is_admin());

-- network and operations
grant select on public.mentorship_requests, public.incident_reports, public.notifications, public.demo_requests,
  public.delivery_expenses, public.audit_log, public.platform_settings to authenticated;
grant update (read_at) on public.notifications to authenticated;
create policy "own conversations" on public.mentorship_requests for select to authenticated
  using (mentee_id = auth.uid() or mentor_id = auth.uid() or app.is_admin());
create policy "own reports" on public.incident_reports for select to authenticated using (reporter_id = auth.uid() or app.is_admin());
create policy "own notifications" on public.notifications for select to authenticated using (user_id = auth.uid());
create policy "mark own read" on public.notifications for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "admin leads" on public.demo_requests for select to authenticated using (app.is_admin());
create policy "admin expenses" on public.delivery_expenses for select to authenticated using (app.is_admin());
create policy "admin audit" on public.audit_log for select to authenticated using (app.is_admin());
create policy "admin settings" on public.platform_settings for select to authenticated using (app.is_admin());
