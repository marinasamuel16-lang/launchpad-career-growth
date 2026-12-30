-- Who may read what. Members get no direct write access to anything that carries
-- money, status or trust: those go through the functions in the next migration.

-- ---------- helpers used by policies ----------
create function exchange_app.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.platform_admins a join exchange.profiles p on p.id = a.user_id
                 where a.user_id = auth.uid() and p.status = 'active') $$;
create function exchange_app.is_active() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.profiles where id = auth.uid() and status = 'active') $$;
create function exchange_app.is_org_admin(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_app.is_active() and exists (select 1 from exchange.organization_members
    where org_id = p_org and user_id = auth.uid() and active and role = 'admin') $$;
create function exchange_app.is_org_member(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_app.is_active() and exists (select 1 from exchange.organization_members
    where org_id = p_org and user_id = auth.uid() and active) $$;
create function exchange_app.is_approved_instructor(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.instructor_applications a join exchange.profiles p on p.id = a.user_id
    where a.user_id = p_user and a.status = 'approved' and p.status = 'active') $$;
create function exchange_app.blocked(p_other uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.user_blocks where (blocker_id = auth.uid() and blocked_id = p_other)
                                                     or (blocker_id = p_other and blocked_id = auth.uid())) $$;
create function exchange_app.can_view_profile(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_user = auth.uid() or exchange_app.is_admin() or (exchange_app.is_active() and (
    exists (select 1 from exchange.bookings b where (b.learner_id = auth.uid() and b.instructor_id = p_user)
                                               or (b.instructor_id = auth.uid() and b.learner_id = p_user))
    or exists (select 1 from exchange.mentorship_requests m where (m.mentee_id = auth.uid() and m.mentor_id = p_user)
                                                              or (m.mentor_id = auth.uid() and m.mentee_id = p_user))
    or exists (select 1 from exchange.organization_members me join exchange.organization_members them on them.org_id = me.org_id
               where me.user_id = auth.uid() and me.role = 'admin' and me.active and them.user_id = p_user)
    or (not exchange_app.blocked(p_user) and (
      exists (select 1 from exchange.instructor_qualifications q join exchange.profiles p on p.id = q.user_id
              where q.user_id = p_user and q.status = 'qualified' and p.status = 'active')
      or exists (select 1 from exchange.professional_profiles pp join exchange.profiles p on p.id = pp.user_id
                 where pp.user_id = p_user and pp.mentoring_enabled and p.status = 'active'))))) $$;
create function exchange_app.has_module_session(p_version uuid, p_after boolean default false) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange.bookings b join exchange.module_versions v on v.id = p_version
    where b.module_id = v.module_id and b.learner_id = auth.uid()
      and (b.status in ('delivered', 'completed', 'disputed') or (not p_after and b.status in ('confirmed', 'incomplete')))) $$;
create function exchange_app.can_read_material(p_material uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_app.is_admin() or (exchange_app.is_active() and exists (
    select 1 from exchange.module_materials m where m.id = p_material
      and (exchange_app.is_approved_instructor(auth.uid()) or (m.audience = 'learner' and exchange_app.has_module_session(m.version_id, m.after_session))))) $$;
create function exchange_app.can_take_assessment(p_assessment uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_app.is_admin() or (exchange_app.is_active() and exists (
    select 1 from exchange.assessments a where a.id = p_assessment
      and case when a.kind = 'qualification' then exchange_app.is_approved_instructor(auth.uid())
               else exchange_app.has_module_session(a.version_id, a.kind in ('post', 'practical')) end)) $$;

-- ---------- lock everything, then open what is needed ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'exchange' loop
    execute format('alter table exchange.%I enable row level security', t);
    execute format('revoke all on exchange.%I from anon, authenticated', t);
  end loop;
end $$;
revoke all on schema exchange_app from public;
grant usage on schema exchange_app to anon, authenticated, service_role;
revoke execute on all functions in schema exchange_app from public;
grant execute on function exchange_app.is_admin(), exchange_app.is_active(), exchange_app.is_org_admin(uuid), exchange_app.is_org_member(uuid),
  exchange_app.is_approved_instructor(uuid), exchange_app.blocked(uuid), exchange_app.can_view_profile(uuid), exchange_app.has_module_session(uuid, boolean),
  exchange_app.can_read_material(uuid), exchange_app.can_take_assessment(uuid) to authenticated, anon;

-- public pages: catalog and packages
grant select on exchange.modules, exchange.module_versions, exchange.credit_packages to anon, authenticated;
create policy "published modules" on exchange.modules for select using (status = 'published' or exchange_app.is_admin());
create policy "versions of published modules" on exchange.module_versions for select
  using (exchange_app.is_admin() or exists (select 1 from exchange.modules m where m.id = module_id and m.status = 'published'));
create policy "active packages" on exchange.credit_packages for select using (active or exchange_app.is_admin());

-- own profile, with only the harmless columns writable
grant select on exchange.profiles, exchange.eic_profiles, exchange.professional_profiles to authenticated;
grant update (full_name, headline, bio, timezone) on exchange.profiles to authenticated;
grant insert, update on exchange.eic_profiles, exchange.professional_profiles to authenticated;
create policy "visible people" on exchange.profiles for select to authenticated using (exchange_app.can_view_profile(id));
create policy "edit self" on exchange.profiles for update to authenticated
  using (id = auth.uid() and status = 'active') with check (id = auth.uid());
create policy "visible students" on exchange.eic_profiles for select to authenticated using (exchange_app.can_view_profile(user_id));
create policy "add own student profile" on exchange.eic_profiles for insert to authenticated with check (user_id = auth.uid() and exchange_app.is_active());
create policy "edit own student profile" on exchange.eic_profiles for update to authenticated
  using (user_id = auth.uid() and exchange_app.is_active()) with check (user_id = auth.uid());
create policy "visible professionals" on exchange.professional_profiles for select to authenticated using (exchange_app.can_view_profile(user_id));
create policy "add own professional profile" on exchange.professional_profiles for insert to authenticated
  with check (user_id = auth.uid() and exchange_app.is_active()
    and exists (select 1 from exchange.profiles p where p.id = auth.uid() and p.kind = 'professional'));
create policy "edit own professional profile" on exchange.professional_profiles for update to authenticated
  using (user_id = auth.uid() and exchange_app.is_active()) with check (user_id = auth.uid());
grant select on exchange.platform_admins to authenticated;
create policy "own admin flag" on exchange.platform_admins for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());
grant select, insert, delete on exchange.user_blocks to authenticated;
create policy "own blocks" on exchange.user_blocks for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- companies
grant select on exchange.organizations, exchange.organization_members, exchange.organization_invites, exchange.credit_accounts,
  exchange.credit_ledger, exchange.credit_purchases, exchange.module_suggestions to authenticated;
create policy "own company" on exchange.organizations for select to authenticated using (exchange_app.is_org_member(id) or exchange_app.is_admin());
create policy "company people" on exchange.organization_members for select to authenticated
  using (user_id = auth.uid() or exchange_app.is_org_admin(org_id) or exchange_app.is_admin());
create policy "company invites" on exchange.organization_invites for select to authenticated using (exchange_app.is_org_admin(org_id) or exchange_app.is_admin());
create policy "company balance" on exchange.credit_accounts for select to authenticated using (exchange_app.is_org_member(org_id) or exchange_app.is_admin());
create policy "company ledger" on exchange.credit_ledger for select to authenticated using (exchange_app.is_org_admin(org_id) or exchange_app.is_admin());
create policy "company purchases" on exchange.credit_purchases for select to authenticated using (exchange_app.is_org_admin(org_id) or exchange_app.is_admin());
create policy "company suggestions" on exchange.module_suggestions for select to authenticated using (exchange_app.is_org_admin(org_id) or exchange_app.is_admin());

-- curriculum: instructor material only for approved instructors, learner material only with a session
grant select on exchange.module_materials, exchange.material_files, exchange.assessments, exchange.assessment_questions to authenticated;
create policy "permitted materials" on exchange.module_materials for select to authenticated using (exchange_app.can_read_material(id));
create policy "permitted files" on exchange.material_files for select to authenticated using (exchange_app.can_read_material(material_id));
create policy "permitted assessments" on exchange.assessments for select to authenticated using (exchange_app.can_take_assessment(id));
create policy "permitted questions" on exchange.assessment_questions for select to authenticated using (exchange_app.can_take_assessment(assessment_id));
grant select on exchange.assessment_keys to authenticated;
create policy "keys are admin only" on exchange.assessment_keys for select to authenticated using (exchange_app.is_admin());

-- instructors
grant select on exchange.instructor_applications, exchange.instructor_qualifications, exchange.teaching_evaluations,
  exchange.compensation_entries, exchange.availability_windows to authenticated;
create policy "own application" on exchange.instructor_applications for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());
create policy "own qualifications" on exchange.instructor_qualifications for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());
create policy "own evaluations" on exchange.teaching_evaluations for select to authenticated using (instructor_id = auth.uid() or exchange_app.is_admin());
create policy "own pay" on exchange.compensation_entries for select to authenticated using (instructor_id = auth.uid() or exchange_app.is_admin());
create policy "own availability" on exchange.availability_windows for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());

-- sessions: the two participants and LaunchPad. Company admins only get the summaries in org_report().
grant select on exchange.bookings, exchange.booking_events, exchange.assessment_attempts, exchange.session_reviews, exchange.practical_reviews,
  exchange.data_rule_acknowledgments, exchange.custom_requests to authenticated;
create policy "own sessions" on exchange.bookings for select to authenticated
  using (learner_id = auth.uid() or instructor_id = auth.uid() or exchange_app.is_admin());
create policy "own session history" on exchange.booking_events for select to authenticated
  using (exists (select 1 from exchange.bookings b where b.id = booking_id));
create policy "own practical scores" on exchange.practical_reviews for select to authenticated
  using (exists (select 1 from exchange.bookings b where b.id = booking_id));
create policy "own attempts" on exchange.assessment_attempts for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());
create policy "own or received reviews" on exchange.session_reviews for select to authenticated using (
  author_id = auth.uid() or exchange_app.is_admin() or (author_role = 'learner' and exists (
    select 1 from exchange.bookings b where b.id = booking_id and b.instructor_id = auth.uid())));
create policy "own acknowledgments" on exchange.data_rule_acknowledgments for select to authenticated using (user_id = auth.uid() or exchange_app.is_admin());
create policy "own custom requests" on exchange.custom_requests for select to authenticated
  using (user_id = auth.uid() or instructor_id = auth.uid() or exchange_app.is_admin());

-- network and operations
grant select on exchange.mentorship_requests, exchange.incident_reports, exchange.notifications, exchange.demo_requests,
  exchange.delivery_expenses, exchange.audit_log, exchange.platform_settings to authenticated;
grant update (read_at) on exchange.notifications to authenticated;
create policy "own conversations" on exchange.mentorship_requests for select to authenticated
  using (mentee_id = auth.uid() or mentor_id = auth.uid() or exchange_app.is_admin());
create policy "own reports" on exchange.incident_reports for select to authenticated using (reporter_id = auth.uid() or exchange_app.is_admin());
create policy "own notifications" on exchange.notifications for select to authenticated using (user_id = auth.uid());
create policy "mark own read" on exchange.notifications for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "admin leads" on exchange.demo_requests for select to authenticated using (exchange_app.is_admin());
create policy "admin expenses" on exchange.delivery_expenses for select to authenticated using (exchange_app.is_admin());
create policy "admin audit" on exchange.audit_log for select to authenticated using (exchange_app.is_admin());
create policy "admin settings" on exchange.platform_settings for select to authenticated using (exchange_app.is_admin());
