do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'exchange_demo_member') then create role exchange_demo_member nologin; end if;
end $$;
grant exchange_demo_member to authenticator;
-- LaunchPad Exchange: tables, constraints and the append-only credit ledger.
-- Everything lives in two schemas of its own, exchange_demo and exchange_demo_app. Nothing in "public" is read, changed or
-- granted, so Exchange can share a Supabase project with the Career Hub and the podcast site.
create schema exchange_demo;
grant usage on schema exchange_demo to anon, exchange_demo_member, service_role;

create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;
create extension if not exists pgcrypto with schema extensions;
create schema exchange_demo_app;

create type exchange_demo.account_kind as enum ('eic', 'professional');
create type exchange_demo.account_status as enum ('active', 'suspended');
create type exchange_demo.org_status as enum ('pending', 'approved', 'suspended');
create type exchange_demo.org_role as enum ('admin', 'employee');
create type exchange_demo.skill_level as enum ('beginner', 'intermediate', 'advanced');
create type exchange_demo.publish_status as enum ('draft', 'published', 'retired');
create type exchange_demo.application_status as enum ('submitted', 'approved', 'rejected');
create type exchange_demo.qualification_status as enum ('in_progress', 'pending_review', 'qualified', 'revoked');
create type exchange_demo.availability_purpose as enum ('teaching', 'mentoring');
create type exchange_demo.booking_status as enum (
  'requested', 'confirmed', 'delivered', 'completed', 'declined', 'cancelled', 'expired',
  'no_show_learner', 'no_show_instructor', 'incomplete', 'disputed');
create type exchange_demo.ledger_kind as enum ('purchase', 'adjustment', 'reserve', 'release', 'redeem', 'refund');
create type exchange_demo.purchase_status as enum ('requested', 'invoiced', 'paid', 'cancelled');
create type exchange_demo.pay_kind as enum ('teaching', 'preparation', 'adjustment');
create type exchange_demo.pay_status as enum ('estimated', 'approved', 'paid', 'void');
create type exchange_demo.assessment_kind as enum ('pre', 'post', 'practical', 'qualification');
create type exchange_demo.request_status as enum ('submitted', 'approved', 'declined', 'booked', 'withdrawn');
create type exchange_demo.mentorship_status as enum ('requested', 'accepted', 'declined', 'cancelled', 'completed');
create type exchange_demo.incident_status as enum ('open', 'reviewing', 'resolved');

-- ---------- configuration (one row) ----------
create table exchange_demo.platform_settings (
  id int primary key default 1 check (id = 1),
  environment text not null default 'production' check (environment in ('production', 'demo')),
  minutes_per_credit int not null default 30 check (minutes_per_credit > 0),
  instructor_rate_cents int not null default 2000 check (instructor_rate_cents >= 0),
  preparation_rate_cents int not null default 2000 check (preparation_rate_cents >= 0),
  cancel_free_hours int not null default 24 check (cancel_free_hours >= 0),
  late_cancel_charge_pct int not null default 50 check (late_cancel_charge_pct between 0 and 100),
  no_show_charge_pct int not null default 100 check (no_show_charge_pct between 0 and 100),
  min_notice_hours int not null default 12 check (min_notice_hours >= 0),
  max_advance_days int not null default 60 check (max_advance_days between 1 and 365),
  auto_complete_hours int not null default 72 check (auto_complete_hours >= 1),
  admin_cost_per_session_cents int not null default 0 check (admin_cost_per_session_cents >= 0),
  min_group_size int not null default 3 check (min_group_size >= 3),
  data_rules_version text not null default '2026-12-draft',
  retain_notifications_days int not null default 180 check (retain_notifications_days >= 30),
  retain_leads_days int not null default 365 check (retain_leads_days >= 30),
  retain_free_text_days int not null default 365 check (retain_free_text_days >= 30),
  updated_at timestamptz not null default now()
);
insert into exchange_demo.platform_settings (id, environment) values (1, 'demo');

-- ---------- people ----------
create table exchange_demo.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  kind exchange_demo.account_kind not null,
  status exchange_demo.account_status not null default 'active',
  full_name text not null default '' check (length(full_name) <= 120),
  headline text not null default '' check (length(headline) <= 160),
  bio text not null default '' check (length(bio) <= 1500),
  timezone text not null default 'America/New_York' check (length(timezone) <= 64),
  terms_version text,
  onboarded_at timestamptz,
  deletion_requested_at timestamptz,
  created_at timestamptz not null default now()
);
create table exchange_demo.eic_profiles (
  user_id uuid primary key references exchange_demo.profiles (id) on delete cascade,
  university text not null default '' check (length(university) <= 160),
  major text not null default '' check (length(major) <= 160),
  graduation_year int check (graduation_year between 1990 and 2045),
  interests text[] not null default '{}',
  career_aspirations text not null default '' check (length(career_aspirations) <= 1000),
  can_teach text[] not null default '{}',
  wants_to_learn text[] not null default '{}'
);
create table exchange_demo.professional_profiles (
  user_id uuid primary key references exchange_demo.profiles (id) on delete cascade,
  job_title text not null default '' check (length(job_title) <= 160),
  industry text not null default '' check (length(industry) <= 80),
  job_function text not null default '' check (length(job_function) <= 80),
  education text not null default '' check (length(education) <= 200),
  leadership text not null default '' check (length(leadership) <= 80),
  expertise text[] not null default '{}',
  can_teach text[] not null default '{}',
  wants_to_learn text[] not null default '{}',
  mentoring_enabled boolean not null default false,
  mentoring_topics text[] not null default '{}'
);
create table exchange_demo.platform_admins (
  user_id uuid primary key references exchange_demo.profiles (id) on delete cascade,
  granted_at timestamptz not null default now()
);
create table exchange_demo.user_blocks (
  blocker_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  blocked_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id), check (blocker_id <> blocked_id)
);

-- ---------- companies ----------
create table exchange_demo.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 160),
  industry text not null default '' check (length(industry) <= 80),
  status exchange_demo.org_status not null default 'pending',
  approved_software text[] not null default '{}',
  created_by uuid references exchange_demo.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create table exchange_demo.organization_members (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange_demo.organizations (id) on delete cascade,
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  role exchange_demo.org_role not null default 'employee',
  active boolean not null default true,
  credit_limit int check (credit_limit >= 0),
  joined_at timestamptz not null default now(),
  unique (org_id, user_id)
);
create unique index one_active_org_per_person on exchange_demo.organization_members (user_id) where active;
create table exchange_demo.organization_invites (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange_demo.organizations (id) on delete cascade,
  email text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 254),
  role exchange_demo.org_role not null default 'employee',
  token text not null unique default encode(extensions.gen_random_bytes(24), 'hex'),
  invited_by uuid references exchange_demo.profiles (id) on delete set null,
  expires_at timestamptz not null default now() + interval '14 days',
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index one_open_invite on exchange_demo.organization_invites (org_id, lower(email))
  where accepted_at is null and revoked_at is null;

-- ---------- curriculum ----------
create table exchange_demo.modules (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{3,80}$'),
  title text not null check (length(title) between 3 and 160),
  summary text not null default '',
  audience text not null default '',
  duration_minutes int not null default 60 check (duration_minutes between 15 and 480),
  credits int not null default 2 check (credits between 1 and 32),
  skill_level text not null default 'Beginner to intermediate',
  objectives text[] not null default '{}',
  software_options text[] not null default '{}',
  status exchange_demo.publish_status not null default 'draft',
  sort int not null default 0,
  created_at timestamptz not null default now()
);
create table exchange_demo.module_versions (
  id uuid primary key default gen_random_uuid(),
  module_id uuid not null references exchange_demo.modules (id) on delete cascade,
  version text not null check (length(version) <= 20),
  notes text not null default '',
  is_current boolean not null default false,
  created_at timestamptz not null default now(),
  unique (module_id, version)
);
create unique index one_current_version on exchange_demo.module_versions (module_id) where is_current;
create table exchange_demo.module_materials (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references exchange_demo.module_versions (id) on delete cascade,
  kind text not null,
  title text not null,
  audience text not null default 'instructor' check (audience in ('learner', 'instructor')),
  body_md text,
  file_name text,
  mime text,
  after_session boolean not null default false, -- learners see it only once the session has taken place
  sort int not null default 0
);
-- File bytes live apart from the listing so that reading a list never loads them.
create table exchange_demo.material_files (
  material_id uuid primary key references exchange_demo.module_materials (id) on delete cascade,
  content_base64 text not null check (length(content_base64) <= 14000000)
);
create table exchange_demo.assessments (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references exchange_demo.module_versions (id) on delete cascade,
  kind exchange_demo.assessment_kind not null,
  title text not null,
  instructions text not null default '',
  pass_percent int not null default 80 check (pass_percent between 0 and 100),
  unique (version_id, kind)
);
create table exchange_demo.assessment_questions (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references exchange_demo.assessments (id) on delete cascade,
  position int not null,
  prompt text not null,
  type text not null check (type in ('single', 'multi', 'short')),
  options jsonb not null default '[]',
  must_be_correct boolean not null default false,
  unique (assessment_id, position)
);
-- Never readable by members. Grading happens inside the database.
create table exchange_demo.assessment_keys (
  question_id uuid primary key references exchange_demo.assessment_questions (id) on delete cascade,
  correct jsonb not null,
  explanation text not null default ''
);

-- ---------- instructors ----------
create table exchange_demo.instructor_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references exchange_demo.profiles (id) on delete cascade,
  motivation text not null check (length(motivation) between 20 and 2000),
  experience text not null check (length(experience) between 20 and 2000),
  module_ids uuid[] not null default '{}',
  status exchange_demo.application_status not null default 'submitted',
  review_note text not null default '',
  reviewed_by uuid references exchange_demo.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create table exchange_demo.instructor_qualifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  module_id uuid not null references exchange_demo.modules (id) on delete cascade,
  version_id uuid not null references exchange_demo.module_versions (id) on delete cascade,
  status exchange_demo.qualification_status not null default 'in_progress',
  test_score int,
  rubric_score int check (rubric_score between 0 and 100),
  review_note text not null default '',
  verified_by uuid references exchange_demo.profiles (id) on delete set null,
  verified_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (user_id, module_id)
);
create table exchange_demo.teaching_evaluations (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  module_id uuid references exchange_demo.modules (id) on delete set null,
  evaluator_id uuid references exchange_demo.profiles (id) on delete set null,
  scores jsonb not null,
  percent int not null check (percent between 0 and 100),
  notes text not null default '',
  created_at timestamptz not null default now()
);
create table exchange_demo.availability_windows (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  purpose exchange_demo.availability_purpose not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  check (ends_at > starts_at and ends_at - starts_at <= interval '16 hours'),
  constraint no_overlapping_windows exclude using gist
    (user_id with =, purpose with =, tstzrange(starts_at, ends_at) with &&)
);

-- ---------- custom learning requests ----------
create table exchange_demo.custom_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  org_id uuid not null references exchange_demo.organizations (id) on delete cascade,
  skill text not null check (length(skill) between 3 and 200),
  software text not null check (length(software) between 2 and 200),
  level exchange_demo.skill_level not null,
  process text not null check (length(process) between 10 and 1500),
  outcome text not null check (length(outcome) between 10 and 1500),
  status exchange_demo.request_status not null default 'submitted',
  instructor_id uuid references exchange_demo.profiles (id) on delete set null,
  credits int check (credits between 1 and 32),
  review_note text not null default '',
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create table exchange_demo.module_suggestions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange_demo.organizations (id) on delete cascade,
  requested_by uuid references exchange_demo.profiles (id) on delete set null,
  title text not null check (length(title) between 3 and 160),
  reason text not null default '' check (length(reason) <= 1500),
  status text not null default 'open' check (status in ('open', 'planned', 'declined', 'delivered')),
  created_at timestamptz not null default now()
);

-- ---------- sessions ----------
create table exchange_demo.bookings (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange_demo.organizations (id),
  learner_id uuid not null references exchange_demo.profiles (id),
  instructor_id uuid not null references exchange_demo.profiles (id),
  module_id uuid references exchange_demo.modules (id),
  version_id uuid references exchange_demo.module_versions (id),
  custom_request_id uuid references exchange_demo.custom_requests (id),
  title text not null,
  software text not null check (length(software) between 2 and 120),
  level exchange_demo.skill_level not null,
  objective text not null check (length(objective) <= 1000),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  credits int not null check (credits > 0),
  status exchange_demo.booking_status not null default 'requested',
  needs_resolution boolean not null default false,
  meeting_url text check (meeting_url ~ '^https://[^\s]+$' and length(meeting_url) <= 500),
  proposed_start timestamptz,
  proposed_by uuid references exchange_demo.profiles (id),
  status_note text not null default '' check (length(status_note) <= 1000),
  settlement_no int not null default 0,
  delivered_at timestamptz,
  closed_at timestamptz,
  client_key text,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at), check (learner_id <> instructor_id),
  check ((module_id is null) <> (custom_request_id is null)),
  unique (learner_id, client_key),
  constraint instructor_not_double_booked exclude using gist
    (instructor_id with =, tstzrange(starts_at, ends_at) with &&) where (status in ('requested', 'confirmed')),
  constraint learner_not_double_booked exclude using gist
    (learner_id with =, tstzrange(starts_at, ends_at) with &&) where (status in ('requested', 'confirmed'))
);
create index on exchange_demo.bookings (org_id, status);
create index on exchange_demo.bookings (starts_at);
create table exchange_demo.booking_events (
  id bigint generated always as identity primary key,
  booking_id uuid not null references exchange_demo.bookings (id) on delete cascade,
  actor_id uuid references exchange_demo.profiles (id) on delete set null,
  event text not null,
  detail text not null default '',
  created_at timestamptz not null default now()
);
create index on exchange_demo.booking_events (booking_id);
create table exchange_demo.data_rule_acknowledgments (
  id bigint generated always as identity primary key,
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  booking_id uuid references exchange_demo.bookings (id) on delete cascade,
  mentorship_id uuid,
  version text not null,
  created_at timestamptz not null default now()
);
create table exchange_demo.assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  assessment_id uuid not null references exchange_demo.assessments (id) on delete cascade,
  booking_id uuid references exchange_demo.bookings (id) on delete cascade,
  answers jsonb not null,
  score int not null, max_score int not null, percent int not null, passed boolean not null,
  created_at timestamptz not null default now()
);
create index on exchange_demo.assessment_attempts (user_id, assessment_id);
-- The part of the practical test a person marks: the learner's own prompt, draft and template.
-- Only the score is stored, never the learner's work.
create table exchange_demo.practical_reviews (
  booking_id uuid primary key references exchange_demo.bookings (id) on delete cascade,
  reviewer_id uuid references exchange_demo.profiles (id) on delete set null,
  score int not null, max_score int not null check (max_score > 0), passed boolean not null,
  note text not null default '' check (length(note) <= 1000),
  created_at timestamptz not null default now(),
  check (score between 0 and max_score)
);
create table exchange_demo.session_reviews (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references exchange_demo.bookings (id) on delete cascade,
  author_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  author_role text not null check (author_role in ('learner', 'instructor')),
  rating int not null check (rating between 1 and 5),
  confidence_before int check (confidence_before between 1 and 5),
  confidence_after int check (confidence_after between 1 and 5),
  minutes_saved_weekly int check (minutes_saved_weekly between 0 and 2400),
  feedback text not null default '' check (length(feedback) <= 1500),
  created_at timestamptz not null default now(),
  unique (booking_id, author_role)
);

-- ---------- credits ----------
create table exchange_demo.credit_packages (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  price_cents int not null check (price_cents >= 0),
  credits int not null check (credits > 0),
  active boolean not null default true,
  sort int not null default 0
);
create table exchange_demo.credit_purchases (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange_demo.organizations (id),
  package_id uuid references exchange_demo.credit_packages (id),
  package_name text not null,
  credits int not null check (credits > 0),
  amount_cents int not null check (amount_cents >= 0),
  status exchange_demo.purchase_status not null default 'requested',
  invoice_number text unique,
  requested_by uuid references exchange_demo.profiles (id) on delete set null,
  allocated_at timestamptz,
  paid_at timestamptz,
  note text not null default '',
  created_at timestamptz not null default now()
);
create table exchange_demo.credit_accounts (
  org_id uuid primary key references exchange_demo.organizations (id) on delete cascade,
  available int not null default 0 check (available >= 0),
  reserved int not null default 0 check (reserved >= 0),
  redeemed int not null default 0 check (redeemed >= 0),
  purchased int not null default 0 check (purchased >= 0)
);
create table exchange_demo.credit_ledger (
  id bigint generated always as identity primary key,
  org_id uuid not null references exchange_demo.organizations (id),
  kind exchange_demo.ledger_kind not null,
  amount int not null check (amount <> 0),
  booking_id uuid references exchange_demo.bookings (id),
  purchase_id uuid references exchange_demo.credit_purchases (id),
  idempotency_key text not null unique,
  note text not null default '',
  created_by uuid references exchange_demo.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check (kind = 'adjustment' or amount > 0)
);
create index on exchange_demo.credit_ledger (org_id, id);
create index on exchange_demo.credit_ledger (booking_id);

-- The balance row is only ever moved by a ledger entry, and the ledger is append-only.
create function exchange_demo_app.ledger_apply() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into exchange_demo.credit_accounts (org_id) values (new.org_id) on conflict do nothing;
  perform 1 from exchange_demo.credit_accounts where org_id = new.org_id for update;
  update exchange_demo.credit_accounts set
    available = available + case new.kind
      when 'purchase' then new.amount when 'adjustment' then new.amount
      when 'release' then new.amount when 'refund' then new.amount
      when 'reserve' then -new.amount else 0 end,
    reserved = reserved + case new.kind
      when 'reserve' then new.amount when 'release' then -new.amount when 'redeem' then -new.amount else 0 end,
    redeemed = redeemed + case new.kind when 'redeem' then new.amount when 'refund' then -new.amount else 0 end,
    purchased = purchased + case new.kind when 'purchase' then new.amount else 0 end
  where org_id = new.org_id;
  return new;
exception when check_violation then
  raise exception 'Not enough credits available for this action.' using errcode = 'P0001', hint = 'insufficient_credits';
end $$;
create trigger ledger_apply after insert on exchange_demo.credit_ledger for each row execute function exchange_demo_app.ledger_apply();
create function exchange_demo_app.refuse_change() returns trigger language plpgsql set search_path = '' as $$
begin raise exception 'This record is append-only.'; end $$;
create trigger ledger_append_only before update or delete on exchange_demo.credit_ledger
  for each row execute function exchange_demo_app.refuse_change();

-- ---------- instructor pay ----------
create table exchange_demo.compensation_entries (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references exchange_demo.profiles (id),
  booking_id uuid references exchange_demo.bookings (id),
  kind exchange_demo.pay_kind not null,
  minutes int not null,
  rate_cents int not null check (rate_cents >= 0),
  amount_cents int not null,
  status exchange_demo.pay_status not null default 'estimated',
  note text not null default '' check (length(note) <= 500),
  payment_reference text,
  approved_by uuid references exchange_demo.profiles (id) on delete set null,
  approved_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  check (kind = 'adjustment' or (minutes >= 0 and amount_cents >= 0))
);
create unique index one_teaching_entry_per_booking on exchange_demo.compensation_entries (booking_id) where kind = 'teaching';
create index on exchange_demo.compensation_entries (instructor_id);

-- ---------- mentorship ----------
create table exchange_demo.mentorship_requests (
  id uuid primary key default gen_random_uuid(),
  mentee_id uuid not null references exchange_demo.profiles (id),
  mentor_id uuid not null references exchange_demo.profiles (id),
  topic text not null check (length(topic) between 3 and 160),
  message text not null default '' check (length(message) <= 1000),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status exchange_demo.mentorship_status not null default 'requested',
  meeting_url text check (meeting_url ~ '^https://[^\s]+$' and length(meeting_url) <= 500),
  response_note text not null default '' check (length(response_note) <= 1000),
  mentee_rating int check (mentee_rating between 1 and 5),
  created_at timestamptz not null default now(),
  check (mentee_id <> mentor_id),
  constraint mentor_not_double_booked exclude using gist
    (mentor_id with =, tstzrange(starts_at, ends_at) with &&) where (status in ('requested', 'accepted'))
);
alter table exchange_demo.data_rule_acknowledgments add foreign key (mentorship_id)
  references exchange_demo.mentorship_requests (id) on delete cascade;

-- ---------- trust, operations ----------
create table exchange_demo.incident_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references exchange_demo.profiles (id) on delete set null,
  subject_id uuid references exchange_demo.profiles (id) on delete set null,
  booking_id uuid references exchange_demo.bookings (id) on delete set null,
  mentorship_id uuid references exchange_demo.mentorship_requests (id) on delete set null,
  kind text not null check (kind in ('data_disclosure', 'conduct', 'technical', 'other')),
  description text not null check (length(description) between 10 and 2000),
  session_stopped boolean not null default false,
  status exchange_demo.incident_status not null default 'open',
  resolution text not null default '',
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create table exchange_demo.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  title text not null,
  body text not null default '',
  link text not null default '',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index on exchange_demo.notifications (user_id, id desc);
create table exchange_demo.demo_requests (
  id uuid primary key default gen_random_uuid(),
  full_name text not null check (length(full_name) between 2 and 120),
  email text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 254),
  company text not null check (length(company) between 2 and 160),
  role text not null default '' check (length(role) <= 120),
  team_size text not null default '' check (length(team_size) <= 40),
  message text not null default '' check (length(message) <= 1500),
  status text not null default 'new' check (status in ('new', 'contacted', 'won', 'closed')),
  created_at timestamptz not null default now()
);
create table exchange_demo.delivery_expenses (
  id uuid primary key default gen_random_uuid(),
  incurred_on date not null,
  category text not null check (length(category) between 2 and 80),
  amount_cents int not null check (amount_cents > 0),
  note text not null default '' check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create table exchange_demo.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references exchange_demo.profiles (id) on delete set null,
  action text not null,
  entity text not null,
  entity_id text,
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create trigger audit_append_only before delete on exchange_demo.audit_log for each row execute function exchange_demo_app.refuse_change();

-- Who may read what. Members get no direct write access to anything that carries
-- money, status or trust: those go through the functions in the next migration.

-- ---------- helpers used by policies ----------
create function exchange_demo_app.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.platform_admins a join exchange_demo.profiles p on p.id = a.user_id
                 where a.user_id = auth.uid() and p.status = 'active') $$;
create function exchange_demo_app.is_active() returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.profiles where id = auth.uid() and status = 'active') $$;
create function exchange_demo_app.is_org_admin(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_demo_app.is_active() and exists (select 1 from exchange_demo.organization_members
    where org_id = p_org and user_id = auth.uid() and active and role = 'admin') $$;
create function exchange_demo_app.is_org_member(p_org uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_demo_app.is_active() and exists (select 1 from exchange_demo.organization_members
    where org_id = p_org and user_id = auth.uid() and active) $$;
create function exchange_demo_app.is_approved_instructor(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.instructor_applications a join exchange_demo.profiles p on p.id = a.user_id
    where a.user_id = p_user and a.status = 'approved' and p.status = 'active') $$;
create function exchange_demo_app.blocked(p_other uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.user_blocks where (blocker_id = auth.uid() and blocked_id = p_other)
                                                     or (blocker_id = p_other and blocked_id = auth.uid())) $$;
create function exchange_demo_app.can_view_profile(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_user = auth.uid() or exchange_demo_app.is_admin() or (exchange_demo_app.is_active() and (
    exists (select 1 from exchange_demo.bookings b where (b.learner_id = auth.uid() and b.instructor_id = p_user)
                                               or (b.instructor_id = auth.uid() and b.learner_id = p_user))
    or exists (select 1 from exchange_demo.mentorship_requests m where (m.mentee_id = auth.uid() and m.mentor_id = p_user)
                                                              or (m.mentor_id = auth.uid() and m.mentee_id = p_user))
    or exists (select 1 from exchange_demo.organization_members me join exchange_demo.organization_members them on them.org_id = me.org_id
               where me.user_id = auth.uid() and me.role = 'admin' and me.active and them.user_id = p_user)
    or (not exchange_demo_app.blocked(p_user) and (
      exists (select 1 from exchange_demo.instructor_qualifications q join exchange_demo.profiles p on p.id = q.user_id
              where q.user_id = p_user and q.status = 'qualified' and p.status = 'active')
      or exists (select 1 from exchange_demo.professional_profiles pp join exchange_demo.profiles p on p.id = pp.user_id
                 where pp.user_id = p_user and pp.mentoring_enabled and p.status = 'active'))))) $$;
create function exchange_demo_app.has_module_session(p_version uuid, p_after boolean default false) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.bookings b join exchange_demo.module_versions v on v.id = p_version
    where b.module_id = v.module_id and b.learner_id = auth.uid()
      and (b.status in ('delivered', 'completed', 'disputed') or (not p_after and b.status in ('confirmed', 'incomplete')))) $$;
create function exchange_demo_app.can_read_material(p_material uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_demo_app.is_admin() or (exchange_demo_app.is_active() and exists (
    select 1 from exchange_demo.module_materials m where m.id = p_material
      and (exchange_demo_app.is_approved_instructor(auth.uid()) or (m.audience = 'learner' and exchange_demo_app.has_module_session(m.version_id, m.after_session))))) $$;
create function exchange_demo_app.can_take_assessment(p_assessment uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exchange_demo_app.is_admin() or (exchange_demo_app.is_active() and exists (
    select 1 from exchange_demo.assessments a where a.id = p_assessment
      and case when a.kind = 'qualification' then exchange_demo_app.is_approved_instructor(auth.uid())
               else exchange_demo_app.has_module_session(a.version_id, a.kind in ('post', 'practical')) end)) $$;

-- ---------- lock everything, then open what is needed ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'exchange_demo' loop
    execute format('alter table exchange_demo.%I enable row level security', t);
    execute format('revoke all on exchange_demo.%I from anon, exchange_demo_member', t);
  end loop;
end $$;
revoke all on schema exchange_demo_app from public;
grant usage on schema exchange_demo_app to anon, exchange_demo_member, service_role;
revoke execute on all functions in schema exchange_demo_app from public;
grant execute on function exchange_demo_app.is_admin(), exchange_demo_app.is_active(), exchange_demo_app.is_org_admin(uuid), exchange_demo_app.is_org_member(uuid),
  exchange_demo_app.is_approved_instructor(uuid), exchange_demo_app.blocked(uuid), exchange_demo_app.can_view_profile(uuid), exchange_demo_app.has_module_session(uuid, boolean),
  exchange_demo_app.can_read_material(uuid), exchange_demo_app.can_take_assessment(uuid) to exchange_demo_member, anon;

-- public pages: catalog and packages
grant select on exchange_demo.modules, exchange_demo.module_versions, exchange_demo.credit_packages to anon, exchange_demo_member;
create policy "published modules" on exchange_demo.modules for select using (status = 'published' or exchange_demo_app.is_admin());
create policy "versions of published modules" on exchange_demo.module_versions for select
  using (exchange_demo_app.is_admin() or exists (select 1 from exchange_demo.modules m where m.id = module_id and m.status = 'published'));
create policy "active packages" on exchange_demo.credit_packages for select using (active or exchange_demo_app.is_admin());

-- own profile, with only the harmless columns writable
grant select on exchange_demo.profiles, exchange_demo.eic_profiles, exchange_demo.professional_profiles to exchange_demo_member;
grant update (full_name, headline, bio, timezone) on exchange_demo.profiles to exchange_demo_member;
grant insert, update on exchange_demo.eic_profiles, exchange_demo.professional_profiles to exchange_demo_member;
create policy "visible people" on exchange_demo.profiles for select to exchange_demo_member using (exchange_demo_app.can_view_profile(id));
create policy "edit self" on exchange_demo.profiles for update to exchange_demo_member
  using (id = auth.uid() and status = 'active') with check (id = auth.uid());
create policy "visible students" on exchange_demo.eic_profiles for select to exchange_demo_member using (exchange_demo_app.can_view_profile(user_id));
create policy "add own student profile" on exchange_demo.eic_profiles for insert to exchange_demo_member with check (user_id = auth.uid() and exchange_demo_app.is_active());
create policy "edit own student profile" on exchange_demo.eic_profiles for update to exchange_demo_member
  using (user_id = auth.uid() and exchange_demo_app.is_active()) with check (user_id = auth.uid());
create policy "visible professionals" on exchange_demo.professional_profiles for select to exchange_demo_member using (exchange_demo_app.can_view_profile(user_id));
create policy "add own professional profile" on exchange_demo.professional_profiles for insert to exchange_demo_member
  with check (user_id = auth.uid() and exchange_demo_app.is_active()
    and exists (select 1 from exchange_demo.profiles p where p.id = auth.uid() and p.kind = 'professional'));
create policy "edit own professional profile" on exchange_demo.professional_profiles for update to exchange_demo_member
  using (user_id = auth.uid() and exchange_demo_app.is_active()) with check (user_id = auth.uid());
grant select on exchange_demo.platform_admins to exchange_demo_member;
create policy "own admin flag" on exchange_demo.platform_admins for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
grant select, insert, delete on exchange_demo.user_blocks to exchange_demo_member;
create policy "own blocks" on exchange_demo.user_blocks for all to exchange_demo_member
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- companies
grant select on exchange_demo.organizations, exchange_demo.organization_members, exchange_demo.organization_invites, exchange_demo.credit_accounts,
  exchange_demo.credit_ledger, exchange_demo.credit_purchases, exchange_demo.module_suggestions to exchange_demo_member;
create policy "own company" on exchange_demo.organizations for select to exchange_demo_member using (exchange_demo_app.is_org_member(id) or exchange_demo_app.is_admin());
create policy "company people" on exchange_demo.organization_members for select to exchange_demo_member
  using (user_id = auth.uid() or exchange_demo_app.is_org_admin(org_id) or exchange_demo_app.is_admin());
create policy "company invites" on exchange_demo.organization_invites for select to exchange_demo_member using (exchange_demo_app.is_org_admin(org_id) or exchange_demo_app.is_admin());
create policy "company balance" on exchange_demo.credit_accounts for select to exchange_demo_member using (exchange_demo_app.is_org_member(org_id) or exchange_demo_app.is_admin());
create policy "company ledger" on exchange_demo.credit_ledger for select to exchange_demo_member using (exchange_demo_app.is_org_admin(org_id) or exchange_demo_app.is_admin());
create policy "company purchases" on exchange_demo.credit_purchases for select to exchange_demo_member using (exchange_demo_app.is_org_admin(org_id) or exchange_demo_app.is_admin());
create policy "company suggestions" on exchange_demo.module_suggestions for select to exchange_demo_member using (exchange_demo_app.is_org_admin(org_id) or exchange_demo_app.is_admin());

-- curriculum: instructor material only for approved instructors, learner material only with a session
grant select on exchange_demo.module_materials, exchange_demo.material_files, exchange_demo.assessments, exchange_demo.assessment_questions to exchange_demo_member;
create policy "permitted materials" on exchange_demo.module_materials for select to exchange_demo_member using (exchange_demo_app.can_read_material(id));
create policy "permitted files" on exchange_demo.material_files for select to exchange_demo_member using (exchange_demo_app.can_read_material(material_id));
create policy "permitted assessments" on exchange_demo.assessments for select to exchange_demo_member using (exchange_demo_app.can_take_assessment(id));
create policy "permitted questions" on exchange_demo.assessment_questions for select to exchange_demo_member using (exchange_demo_app.can_take_assessment(assessment_id));
grant select on exchange_demo.assessment_keys to exchange_demo_member;
create policy "keys are admin only" on exchange_demo.assessment_keys for select to exchange_demo_member using (exchange_demo_app.is_admin());

-- instructors
grant select on exchange_demo.instructor_applications, exchange_demo.instructor_qualifications, exchange_demo.teaching_evaluations,
  exchange_demo.compensation_entries, exchange_demo.availability_windows to exchange_demo_member;
create policy "own application" on exchange_demo.instructor_applications for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own qualifications" on exchange_demo.instructor_qualifications for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own evaluations" on exchange_demo.teaching_evaluations for select to exchange_demo_member using (instructor_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own pay" on exchange_demo.compensation_entries for select to exchange_demo_member using (instructor_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own availability" on exchange_demo.availability_windows for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());

-- sessions: the two participants and LaunchPad. Company admins only get the summaries in org_report().
grant select on exchange_demo.bookings, exchange_demo.booking_events, exchange_demo.assessment_attempts, exchange_demo.session_reviews, exchange_demo.practical_reviews,
  exchange_demo.data_rule_acknowledgments, exchange_demo.custom_requests to exchange_demo_member;
create policy "own sessions" on exchange_demo.bookings for select to exchange_demo_member
  using (learner_id = auth.uid() or instructor_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own session history" on exchange_demo.booking_events for select to exchange_demo_member
  using (exists (select 1 from exchange_demo.bookings b where b.id = booking_id));
create policy "own practical scores" on exchange_demo.practical_reviews for select to exchange_demo_member
  using (exists (select 1 from exchange_demo.bookings b where b.id = booking_id));
create policy "own attempts" on exchange_demo.assessment_attempts for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own or received reviews" on exchange_demo.session_reviews for select to exchange_demo_member using (
  author_id = auth.uid() or exchange_demo_app.is_admin() or (author_role = 'learner' and exists (
    select 1 from exchange_demo.bookings b where b.id = booking_id and b.instructor_id = auth.uid())));
create policy "own acknowledgments" on exchange_demo.data_rule_acknowledgments for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own custom requests" on exchange_demo.custom_requests for select to exchange_demo_member
  using (user_id = auth.uid() or instructor_id = auth.uid() or exchange_demo_app.is_admin());

-- network and operations
grant select on exchange_demo.mentorship_requests, exchange_demo.incident_reports, exchange_demo.notifications, exchange_demo.demo_requests,
  exchange_demo.delivery_expenses, exchange_demo.audit_log, exchange_demo.platform_settings to exchange_demo_member;
grant update (read_at) on exchange_demo.notifications to exchange_demo_member;
create policy "own conversations" on exchange_demo.mentorship_requests for select to exchange_demo_member
  using (mentee_id = auth.uid() or mentor_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own reports" on exchange_demo.incident_reports for select to exchange_demo_member using (reporter_id = auth.uid() or exchange_demo_app.is_admin());
create policy "own notifications" on exchange_demo.notifications for select to exchange_demo_member using (user_id = auth.uid());
create policy "mark own read" on exchange_demo.notifications for update to exchange_demo_member using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "admin leads" on exchange_demo.demo_requests for select to exchange_demo_member using (exchange_demo_app.is_admin());
create policy "admin expenses" on exchange_demo.delivery_expenses for select to exchange_demo_member using (exchange_demo_app.is_admin());
create policy "admin audit" on exchange_demo.audit_log for select to exchange_demo_member using (exchange_demo_app.is_admin());
create policy "admin settings" on exchange_demo.platform_settings for select to exchange_demo_member using (exchange_demo_app.is_admin());

-- Every state change in Exchange. Each function checks who is asking, then does the whole step in one transaction.

-- ---------- internal helpers ----------
create function exchange_demo_app.fail(p_message text, p_hint text default 'invalid') returns void language plpgsql set search_path = '' as $$
begin raise exception '%', p_message using errcode = 'P0001', hint = p_hint; end $$;
create function exchange_demo_app.need_active() returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Please sign in.' using errcode = 'P0001', hint = 'auth'; end if;
  if not exchange_demo_app.is_active() then raise exception 'This account is suspended. Contact LaunchPad for help.' using errcode = 'P0001', hint = 'suspended'; end if;
  return auth.uid();
end $$;
create function exchange_demo_app.need_admin() returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if not exchange_demo_app.is_admin() then raise exception 'Only a LaunchPad administrator can do this.' using errcode = 'P0001', hint = 'forbidden'; end if;
  return auth.uid();
end $$;
create function exchange_demo_app.audit(p_action text, p_entity text, p_id text, p_detail jsonb default '{}') returns void
language sql security definer set search_path = '' as $$
  insert into exchange_demo.audit_log (actor_id, action, entity, entity_id, detail) values (auth.uid(), p_action, p_entity, p_id, p_detail) $$;
create function exchange_demo_app.notify(p_user uuid, p_title text, p_body text, p_link text) returns void
language sql security definer set search_path = '' as $$
  insert into exchange_demo.notifications (user_id, title, body, link) values (p_user, p_title, p_body, p_link) $$;
create function exchange_demo_app.notify_admins(p_title text, p_body text, p_link text) returns void
language sql security definer set search_path = '' as $$
  insert into exchange_demo.notifications (user_id, title, body, link) select user_id, p_title, p_body, p_link from exchange_demo.platform_admins $$;
create function exchange_demo_app.event(p_booking uuid, p_event text, p_detail text default '') returns void
language sql security definer set search_path = '' as $$
  insert into exchange_demo.booking_events (booking_id, actor_id, event, detail) values (p_booking, auth.uid(), p_event, coalesce(p_detail, '')) $$;
create function exchange_demo_app.ledger(p_org uuid, p_kind exchange_demo.ledger_kind, p_amount int, p_key text, p_booking uuid default null,
  p_purchase uuid default null, p_note text default '') returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_amount = 0 then return; end if;
  insert into exchange_demo.credit_ledger (org_id, kind, amount, idempotency_key, booking_id, purchase_id, note, created_by)
  values (p_org, p_kind, p_amount, p_key, p_booking, p_purchase, p_note, auth.uid());
end $$;
create function exchange_demo_app.clean_url(p_url text) returns text language plpgsql immutable set search_path = '' as $$
begin
  if nullif(trim(p_url), '') is null then return null; end if;
  if trim(p_url) !~ '^https://[^\s]+$' then raise exception 'Meeting links must start with https://' using errcode = 'P0001', hint = 'invalid'; end if;
  return trim(p_url);
end $$;

-- ---------- registration ----------
create function exchange_demo_app.on_signup() returns trigger language plpgsql security definer set search_path = '' as $$
declare k exchange_demo.account_kind := case when new.raw_user_meta_data ->> 'kind' = 'eic' then 'eic' else 'professional' end;
begin
  -- The demonstration holds only its own fictional people, and they never get a profile anywhere else.
  if ((select environment from exchange_demo.platform_settings) = 'demo') <> coalesce(new.email like '%@demo.launchpad.example', false) then
    return new; end if;
  insert into exchange_demo.profiles (id, kind, full_name, terms_version, timezone)
  values (new.id, k, left(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''), 120),
          left(new.raw_user_meta_data ->> 'terms_version', 40),
          left(coalesce(nullif(new.raw_user_meta_data ->> 'timezone', ''), 'America/New_York'), 64));
  if k = 'eic' then insert into exchange_demo.eic_profiles (user_id) values (new.id);
  else insert into exchange_demo.professional_profiles (user_id) values (new.id); end if;
  return new;
end $$;
create trigger exchange_demo_on_signup after insert on auth.users for each row execute function exchange_demo_app.on_signup();

create function exchange_demo.finish_onboarding() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  if (select length(trim(full_name)) from exchange_demo.profiles where id = me) < 2 then perform exchange_demo_app.fail('Add your full name first.'); end if;
  update exchange_demo.profiles set onboarded_at = coalesce(onboarded_at, now()) where id = me;
end $$;
create function exchange_demo.request_account_deletion() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  update exchange_demo.profiles set deletion_requested_at = now() where id = me;
  perform exchange_demo_app.notify_admins('Account deletion requested', 'A member asked for their account to be deleted.', '/admin/people');
end $$;
-- What the signed-in person is, in one call.
create function exchange_demo.whoami() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'kind', p.kind, 'status', p.status, 'full_name', p.full_name, 'timezone', p.timezone,
    'onboarded', p.onboarded_at is not null, 'is_admin', exchange_demo_app.is_admin(),
    'instructor', coalesce((select a.status::text from exchange_demo.instructor_applications a where a.user_id = p.id), 'none'),
    'org', (select jsonb_build_object('id', o.id, 'name', o.name, 'status', o.status, 'role', m.role, 'member_id', m.id,
              'credit_limit', m.credit_limit, 'approved_software', o.approved_software)
            from exchange_demo.organization_members m join exchange_demo.organizations o on o.id = m.org_id where m.user_id = p.id and m.active),
    'unread', (select count(*) from exchange_demo.notifications n where n.user_id = p.id and n.read_at is null))
  from exchange_demo.profiles p where p.id = auth.uid() $$;
create function exchange_demo.public_settings() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('environment', environment, 'minutes_per_credit', minutes_per_credit, 'instructor_rate_cents', instructor_rate_cents,
    'cancel_free_hours', cancel_free_hours, 'late_cancel_charge_pct', late_cancel_charge_pct, 'no_show_charge_pct', no_show_charge_pct,
    'min_notice_hours', min_notice_hours, 'max_advance_days', max_advance_days, 'auto_complete_hours', auto_complete_hours,
    'data_rules_version', data_rules_version, 'min_group_size', min_group_size) from exchange_demo.platform_settings $$;
create function exchange_demo.submit_demo_request(p_name text, p_email text, p_company text, p_role text, p_size text, p_message text, p_website text default '')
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

-- ---------- companies ----------
create function exchange_demo.create_organization(p_name text, p_industry text, p_software text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); v uuid;
begin
  if (select kind from exchange_demo.profiles where id = me) <> 'professional' then perform exchange_demo_app.fail('Company workspaces are created from a professional account.'); end if;
  if exists (select 1 from exchange_demo.organization_members where user_id = me and active) then perform exchange_demo_app.fail('You already belong to a company workspace.'); end if;
  insert into exchange_demo.organizations (name, industry, approved_software, created_by)
  values (trim(p_name), coalesce(p_industry, ''), coalesce(p_software, '{}'), me) returning id into v;
  insert into exchange_demo.organization_members (org_id, user_id, role) values (v, me, 'admin');
  insert into exchange_demo.credit_accounts (org_id) values (v);
  perform exchange_demo_app.audit('organization.created', 'organization', v::text, jsonb_build_object('name', p_name));
  perform exchange_demo_app.notify_admins('Company waiting for approval', p_name, '/admin/companies');
  return v;
end $$;
create function exchange_demo.update_organization(p_org uuid, p_name text, p_industry text, p_software text[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  update exchange_demo.organizations set name = trim(p_name), industry = coalesce(p_industry, ''), approved_software = coalesce(p_software, '{}') where id = p_org;
  perform exchange_demo_app.audit('organization.updated', 'organization', p_org::text);
end $$;
create function exchange_demo.invite_member(p_org uuid, p_email text, p_role exchange_demo.org_role default 'employee') returns text
language plpgsql security definer set search_path = '' as $$
declare t text;
begin
  perform exchange_demo_app.need_active();
  if not exchange_demo_app.is_org_admin(p_org) then perform exchange_demo_app.fail('Only a company administrator can invite people.', 'forbidden'); end if;
  if (select status from exchange_demo.organizations where id = p_org) <> 'approved' then perform exchange_demo_app.fail('LaunchPad needs to approve your company before you invite people.'); end if;
  if exists (select 1 from exchange_demo.organization_members m join auth.users u on u.id = m.user_id
             where m.org_id = p_org and m.active and lower(u.email) = lower(trim(p_email))) then perform exchange_demo_app.fail('That person is already in your workspace.'); end if;
  update exchange_demo.organization_invites set revoked_at = now()
    where org_id = p_org and lower(email) = lower(trim(p_email)) and accepted_at is null and revoked_at is null;
  insert into exchange_demo.organization_invites (org_id, email, role, invited_by) values (p_org, trim(p_email), p_role, auth.uid()) returning token into t;
  perform exchange_demo_app.audit('organization.invited', 'organization', p_org::text, jsonb_build_object('role', p_role));
  return t;
end $$;
create function exchange_demo.revoke_invite(p_invite uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  update exchange_demo.organization_invites set revoked_at = now() where id = p_invite and accepted_at is null and exchange_demo_app.is_org_admin(org_id);
  if not found then perform exchange_demo_app.fail('That invitation can no longer be changed.'); end if;
end $$;
create function exchange_demo.preview_invite(p_token text) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('company', o.name, 'role', i.role) from exchange_demo.organization_invites i join exchange_demo.organizations o on o.id = i.org_id
  where i.token = p_token and i.accepted_at is null and i.revoked_at is null and i.expires_at > now() $$;
create function exchange_demo.accept_invite(p_token text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); i exchange_demo.organization_invites;
begin
  select * into i from exchange_demo.organization_invites where token = p_token for update;
  if i.id is null or i.revoked_at is not null or i.accepted_at is not null or i.expires_at < now() then
    perform exchange_demo_app.fail('This invitation has expired or was already used. Ask your administrator for a new link.'); end if;
  if lower(i.email) <> lower((select email from auth.users where id = me)) then
    perform exchange_demo_app.fail('This invitation was sent to a different email address. Sign in with that address to accept it.'); end if;
  if (select kind from exchange_demo.profiles where id = me) <> 'professional' then perform exchange_demo_app.fail('Company learning is for professional accounts.'); end if;
  if exists (select 1 from exchange_demo.organization_members where user_id = me and active and org_id <> i.org_id) then perform exchange_demo_app.fail('You already belong to another company workspace.'); end if;
  insert into exchange_demo.organization_members (org_id, user_id, role) values (i.org_id, me, i.role)
    on conflict (org_id, user_id) do update set active = true, role = excluded.role;
  update exchange_demo.organization_invites set accepted_at = now() where id = i.id;
  perform exchange_demo_app.audit('organization.joined', 'organization', i.org_id::text);
end $$;
create function exchange_demo.update_member(p_member uuid, p_role exchange_demo.org_role, p_active boolean, p_limit int) returns void
language plpgsql security definer set search_path = '' as $$
declare m exchange_demo.organization_members;
begin
  perform exchange_demo_app.need_active();
  select * into m from exchange_demo.organization_members where id = p_member for update;
  if m.id is null or not (exchange_demo_app.is_org_admin(m.org_id) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  if m.role = 'admin' and m.active and (p_role <> 'admin' or not p_active) and not exists (
     select 1 from exchange_demo.organization_members where org_id = m.org_id and role = 'admin' and active and id <> m.id) then
    perform exchange_demo_app.fail('A workspace needs at least one administrator.'); end if;
  if not p_active and exists (select 1 from exchange_demo.bookings where learner_id = m.user_id and org_id = m.org_id and status in ('requested', 'confirmed')) then
    perform exchange_demo_app.fail('This person has upcoming sessions. Those need to be cancelled first.'); end if;
  update exchange_demo.organization_members set role = p_role, active = p_active, credit_limit = p_limit where id = p_member;
  perform exchange_demo_app.audit('organization.member_updated', 'organization', m.org_id::text,
    jsonb_build_object('member', m.user_id, 'role', p_role, 'active', p_active, 'credit_limit', p_limit));
end $$;
create function exchange_demo.suggest_module(p_org uuid, p_title text, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  if not exchange_demo_app.is_org_admin(p_org) then perform exchange_demo_app.fail('Only a company administrator can do this.', 'forbidden'); end if;
  insert into exchange_demo.module_suggestions (org_id, requested_by, title, reason) values (p_org, auth.uid(), trim(p_title), coalesce(p_reason, ''));
  perform exchange_demo_app.notify_admins('New module suggested', p_title, '/admin/requests');
end $$;

-- ---------- credits ----------
create function exchange_demo.request_purchase(p_org uuid, p_package uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare k exchange_demo.credit_packages; v uuid;
begin
  perform exchange_demo_app.need_active();
  if not exchange_demo_app.is_org_admin(p_org) then perform exchange_demo_app.fail('Only a company administrator can request credits.', 'forbidden'); end if;
  if (select status from exchange_demo.organizations where id = p_org) <> 'approved' then perform exchange_demo_app.fail('LaunchPad needs to approve your company first.'); end if;
  select * into k from exchange_demo.credit_packages where id = p_package and active;
  if k.id is null then perform exchange_demo_app.fail('That package is no longer offered.'); end if;
  if exists (select 1 from exchange_demo.credit_purchases where org_id = p_org and package_id = p_package and status = 'requested') then
    perform exchange_demo_app.fail('You already have a request for this package waiting for an invoice.'); end if;
  insert into exchange_demo.credit_purchases (org_id, package_id, package_name, credits, amount_cents, requested_by)
  values (p_org, k.id, k.name, k.credits, k.price_cents, auth.uid()) returning id into v;
  perform exchange_demo_app.notify_admins('Credit package requested', k.name, '/admin/credits');
  return v;
end $$;
create function exchange_demo.admin_record_purchase(p_org uuid, p_name text, p_credits int, p_amount_cents int, p_invoice text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  perform exchange_demo_app.need_admin();
  insert into exchange_demo.credit_purchases (org_id, package_name, credits, amount_cents, status, invoice_number, requested_by)
  values (p_org, trim(p_name), p_credits, p_amount_cents, 'invoiced', nullif(trim(p_invoice), ''), auth.uid()) returning id into v;
  perform exchange_demo_app.audit('purchase.recorded', 'purchase', v::text, jsonb_build_object('credits', p_credits, 'amount_cents', p_amount_cents));
  return v;
exception when unique_violation then perform exchange_demo_app.fail('That invoice number is already used.'); return null;
end $$;
-- action: invoice | allocate | paid | cancel
create function exchange_demo.admin_update_purchase(p_purchase uuid, p_action text, p_invoice text default null) returns void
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
create function exchange_demo.admin_adjust_credits(p_org uuid, p_amount int, p_note text, p_key text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_demo_app.fail('Add a short reason for the adjustment.'); end if;
  if coalesce(p_amount, 0) = 0 then perform exchange_demo_app.fail('Enter a number of credits other than zero.'); end if;
  if exists (select 1 from exchange_demo.credit_ledger where idempotency_key = 'adjust:' || p_key) then return; end if;
  perform exchange_demo_app.ledger(p_org, 'adjustment', p_amount, 'adjust:' || p_key, null, null, trim(p_note));
  perform exchange_demo_app.audit('credits.adjusted', 'organization', p_org::text, jsonb_build_object('amount', p_amount, 'note', p_note));
end $$;

-- ---------- availability ----------
create function exchange_demo.add_availability(p_purpose exchange_demo.availability_purpose, p_windows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); w jsonb; n int := 0;
begin
  if p_purpose = 'teaching' and not exchange_demo_app.is_approved_instructor(me) then perform exchange_demo_app.fail('You can add teaching times once LaunchPad approves your application.'); end if;
  if p_purpose = 'mentoring' and (select kind from exchange_demo.profiles where id = me) <> 'professional' then perform exchange_demo_app.fail('Career conversations are offered by professionals.'); end if;
  if jsonb_array_length(p_windows) not between 1 and 60 then perform exchange_demo_app.fail('Add between 1 and 60 times at once.'); end if;
  for w in select * from jsonb_array_elements(p_windows) loop
    if (w ->> 'start')::timestamptz < now() or (w ->> 'start')::timestamptz > now() + interval '1 year' then perform exchange_demo_app.fail('Choose times in the next year.'); end if;
    insert into exchange_demo.availability_windows (user_id, purpose, starts_at, ends_at)
    values (me, p_purpose, (w ->> 'start')::timestamptz, (w ->> 'end')::timestamptz);
    n := n + 1;
  end loop;
  return n;
exception
  when exclusion_violation then perform exchange_demo_app.fail('One of those times overlaps availability you already added.'); return 0;
  when check_violation then perform exchange_demo_app.fail('Each time needs an end after its start, and at most 16 hours.'); return 0;
end $$;
create function exchange_demo.remove_availability(p_window uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  delete from exchange_demo.availability_windows where id = p_window and user_id = auth.uid();
end $$;
create function exchange_demo.set_mentoring(p_enabled boolean, p_topics text[]) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  if (select kind from exchange_demo.profiles where id = me) <> 'professional' then perform exchange_demo_app.fail('Career conversations are offered by professionals.'); end if;
  update exchange_demo.professional_profiles set mentoring_enabled = p_enabled, mentoring_topics = coalesce(p_topics, '{}') where user_id = me;
end $$;
-- Free start times inside someone's availability, on the half hour, already excluding what is booked.
create function exchange_demo.open_slots(p_user uuid, p_purpose exchange_demo.availability_purpose, p_minutes int, p_from timestamptz default now(), p_to timestamptz default null)
returns setof timestamptz language plpgsql stable security definer set search_path = '' as $$
declare s exchange_demo.platform_settings;
begin
  perform exchange_demo_app.need_active();
  if exchange_demo_app.blocked(p_user) then return; end if;
  select * into s from exchange_demo.platform_settings;
  return query
  select g from exchange_demo.availability_windows w
    cross join lateral generate_series(w.starts_at, w.ends_at - make_interval(mins => p_minutes), interval '30 minutes') g
  where w.user_id = p_user and w.purpose = p_purpose
    and g >= greatest(p_from, now() + make_interval(hours => s.min_notice_hours))
    and g <= least(coalesce(p_to, 'infinity'), now() + make_interval(days => s.max_advance_days))
    and not exists (select 1 from exchange_demo.bookings b where (b.instructor_id = p_user or b.learner_id = p_user) and b.status in ('requested', 'confirmed')
                    and tstzrange(b.starts_at, b.ends_at) && tstzrange(g, g + make_interval(mins => p_minutes)))
    and not exists (select 1 from exchange_demo.mentorship_requests m where (m.mentor_id = p_user or m.mentee_id = p_user) and m.status in ('requested', 'accepted')
                    and tstzrange(m.starts_at, m.ends_at) && tstzrange(g, g + make_interval(mins => p_minutes)))
  order by g limit 400;
end $$;

-- ---------- instructor applications and qualification ----------
create function exchange_demo.apply_to_teach(p_motivation text, p_experience text, p_modules uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  if (select kind from exchange_demo.profiles where id = me) <> 'eic' then perform exchange_demo_app.fail('Teaching is open to students and early-career accounts.'); end if;
  if length(trim(p_motivation)) < 20 or length(trim(p_experience)) < 20 then perform exchange_demo_app.fail('Please write at least a sentence or two for each answer.'); end if;
  insert into exchange_demo.instructor_applications (user_id, motivation, experience, module_ids)
  values (me, trim(p_motivation), trim(p_experience), coalesce(p_modules, '{}'))
  on conflict (user_id) do update set motivation = excluded.motivation, experience = excluded.experience, module_ids = excluded.module_ids,
    status = 'submitted', created_at = now(), review_note = '' where exchange_demo.instructor_applications.status = 'rejected';
  if not found then perform exchange_demo_app.fail('Your application is already with us.'); end if;
  perform exchange_demo_app.notify_admins('New instructor application', (select full_name from exchange_demo.profiles where id = me), '/admin/instructors');
end $$;
create function exchange_demo.admin_review_application(p_application uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare a exchange_demo.instructor_applications;
begin
  perform exchange_demo_app.need_admin();
  update exchange_demo.instructor_applications set status = case when p_approve then 'approved' else 'rejected' end::exchange_demo.application_status,
    review_note = coalesce(p_note, ''), reviewed_by = auth.uid(), reviewed_at = now() where id = p_application returning * into a;
  if a.id is null then perform exchange_demo_app.fail('Application not found.'); end if;
  perform exchange_demo_app.audit(case when p_approve then 'instructor.approved' else 'instructor.rejected' end, 'application', a.id::text, jsonb_build_object('user', a.user_id));
  perform exchange_demo_app.notify(a.user_id, case when p_approve then 'Your instructor application was approved' else 'Update on your instructor application' end,
    case when p_approve then 'Next, study a module and take its qualification test.' else coalesce(p_note, '') end, '/app/teach');
end $$;
create function exchange_demo.admin_review_qualification(p_qualification uuid, p_action text, p_scores jsonb, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare q exchange_demo.instructor_qualifications; pct int; low int;
  rubric constant text[] := array['Data protection', 'Accuracy', 'Clear explanation', 'Demonstration', 'Coaching', 'Active practice', 'Critical review', 'Time and close'];
begin
  perform exchange_demo_app.need_admin();
  select * into q from exchange_demo.instructor_qualifications where id = p_qualification for update;
  if q.id is null then perform exchange_demo_app.fail('Qualification not found.'); end if;
  if p_action in ('qualify', 'retry') then
    if q.status <> 'pending_review' then perform exchange_demo_app.fail('The instructor needs to pass the qualification test first.'); end if;
    if exists (select 1 from exchange_demo.teaching_evaluations where instructor_id = q.user_id and module_id = q.module_id and created_at > now() - interval '7 days') then
      perform exchange_demo_app.fail('This instructor was scored in the last 7 days. They can try again after that.'); end if;
    -- The written standard: items 13 and 14 of each module.
    if exists (select 1 from unnest(rubric) r where coalesce(p_scores ->> r, '') !~ '^[1-4]$') then perform exchange_demo_app.fail('Score all eight parts of the practice lesson from 1 to 4.'); end if;
    select round(100.0 * sum((p_scores ->> r)::int) / 32), min((p_scores ->> r)::int) into pct, low from unnest(rubric) r;
    if p_action = 'qualify' then
      if (p_scores -> 'Finding mistakes') is distinct from 'true'::jsonb or (p_scores -> 'Practical test') is distinct from 'true'::jsonb then
        perform exchange_demo_app.fail('Confirm that the instructor passed both written exercises.'); end if;
      if (p_scores ->> 'Data protection')::int < 3 then perform exchange_demo_app.fail('Data protection needs a score of at least 3.'); end if;
      if low < 2 then perform exchange_demo_app.fail('A score of 1 on any part means the instructor cannot be approved yet.'); end if;
      if pct < 75 then perform exchange_demo_app.fail('The practice lesson needs an average of at least 3.'); end if;
    elsif nullif(trim(p_note), '') is null then perform exchange_demo_app.fail('Tell the instructor what to work on.'); end if;
    insert into exchange_demo.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes) values (q.user_id, q.module_id, auth.uid(), p_scores, pct, coalesce(p_note, ''));
    if p_action = 'qualify' then
      update exchange_demo.instructor_qualifications set status = 'qualified', rubric_score = pct, review_note = coalesce(p_note, ''), verified_by = auth.uid(), verified_at = now(), updated_at = now() where id = q.id;
      perform exchange_demo_app.notify(q.user_id, 'You are qualified to teach', (select title from exchange_demo.modules where id = q.module_id), '/app/availability');
    else
      update exchange_demo.instructor_qualifications set rubric_score = pct, review_note = p_note, updated_at = now() where id = q.id;
      perform exchange_demo_app.notify(q.user_id, 'Your practice lesson was scored', 'Read the feedback. You can try again after 7 days.', '/app/teach');
    end if;
  elsif p_action = 'revoke' then
    update exchange_demo.instructor_qualifications set status = 'revoked', review_note = coalesce(p_note, ''), updated_at = now() where id = q.id;
    perform exchange_demo_app.notify(q.user_id, 'A teaching qualification was withdrawn', coalesce(p_note, ''), '/app/teach');
  else perform exchange_demo_app.fail('Unknown action.'); end if;
  perform exchange_demo_app.audit('qualification.' || p_action, 'qualification', q.id::text, jsonb_build_object('user', q.user_id, 'module', q.module_id, 'rubric', pct));
end $$;
create function exchange_demo.module_instructors(p_module uuid) returns table (user_id uuid, full_name text, headline text, bio text, university text, major text,
  graduation_year int, rating numeric, reviews bigint, sessions bigint) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, e.university, e.major, e.graduation_year,
    (select round(avg(r.rating), 1) from exchange_demo.session_reviews r join exchange_demo.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange_demo.session_reviews r join exchange_demo.bookings b on b.id = r.booking_id where b.instructor_id = p.id and r.author_role = 'learner'),
    (select count(*) from exchange_demo.bookings b where b.instructor_id = p.id and b.status = 'completed')
  from exchange_demo.instructor_qualifications q join exchange_demo.profiles p on p.id = q.user_id left join exchange_demo.eic_profiles e on e.user_id = p.id
  where q.module_id = p_module and q.status = 'qualified' and exchange_demo_app.is_approved_instructor(p.id) and not exchange_demo_app.blocked(p.id) and p.id <> auth.uid()
  order by p.full_name;
end $$;

-- ---------- sessions ----------
create function exchange_demo_app.teaching_pay(p_booking exchange_demo.bookings, p_minutes int, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e exchange_demo.compensation_entries; r int; amt int;
begin
  select instructor_rate_cents into r from exchange_demo.platform_settings;
  select * into e from exchange_demo.compensation_entries where booking_id = p_booking.id and kind = 'teaching' for update;
  r := coalesce(e.rate_cents, r); amt := round(r * p_minutes / 60.0);
  if e.id is null then
    if p_active and p_minutes > 0 then insert into exchange_demo.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
      values (p_booking.instructor_id, p_booking.id, 'teaching', p_minutes, r, amt, p_booking.title); end if;
  elsif e.status = 'paid' then
    if amt <> e.amount_cents + coalesce((select sum(amount_cents) from exchange_demo.compensation_entries where booking_id = p_booking.id and kind = 'adjustment' and status <> 'void'), 0) then
      insert into exchange_demo.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
      values (p_booking.instructor_id, p_booking.id, 'adjustment', 0, r,
        amt - e.amount_cents - coalesce((select sum(amount_cents) from exchange_demo.compensation_entries where booking_id = p_booking.id and kind = 'adjustment' and status <> 'void'), 0),
        'Correction after review: ' || p_booking.title); end if;
  else
    update exchange_demo.compensation_entries set minutes = p_minutes, amount_cents = amt, approved_by = null, approved_at = null,
      status = case when p_active and p_minutes > 0 then 'estimated' else 'void' end::exchange_demo.pay_status where id = e.id;
  end if;
end $$;
-- Brings a session's credits and pay to a target, whatever was settled before.
create function exchange_demo_app.settle(p_booking uuid, p_redeem int, p_pay_minutes int, p_status exchange_demo.booking_status, p_note text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare b exchange_demo.bookings; held int; used int; k text;
begin
  select * into b from exchange_demo.bookings where id = p_booking for update;
  if p_redeem < 0 or p_redeem > b.credits then perform exchange_demo_app.fail('Credits charged must be between 0 and ' || b.credits || '.'); end if;
  select coalesce(sum(case kind when 'reserve' then amount when 'release' then -amount when 'redeem' then -amount else 0 end), 0),
         coalesce(sum(case kind when 'redeem' then amount when 'refund' then -amount else 0 end), 0)
    into held, used from exchange_demo.credit_ledger where booking_id = b.id;
  k := 'booking:' || b.id || ':' || (b.settlement_no + 1);
  if p_redeem > used + held then -- an earlier release has to be taken back first
    perform exchange_demo_app.ledger(b.org_id, 'reserve', p_redeem - used - held, k || ':reserve', b.id, null, b.title); held := p_redeem - used; end if;
  if p_redeem > used then perform exchange_demo_app.ledger(b.org_id, 'redeem', p_redeem - used, k || ':redeem', b.id, null, b.title); held := held - (p_redeem - used);
  elsif p_redeem < used then perform exchange_demo_app.ledger(b.org_id, 'refund', used - p_redeem, k || ':refund', b.id, null, b.title); end if;
  if held > 0 then perform exchange_demo_app.ledger(b.org_id, 'release', held, k || ':release', b.id, null, b.title); end if;
  update exchange_demo.bookings set status = p_status, settlement_no = settlement_no + 1, needs_resolution = false, closed_at = now(),
    proposed_start = null, proposed_by = null, status_note = coalesce(nullif(p_note, ''), status_note) where id = b.id;
  perform exchange_demo_app.teaching_pay(b, p_pay_minutes, p_pay_minutes > 0);
end $$;
create function exchange_demo_app.slot_is_open(p_instructor uuid, p_start timestamptz, p_minutes int) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from exchange_demo.availability_windows w where w.user_id = p_instructor and w.purpose = 'teaching'
    and w.starts_at <= p_start and w.ends_at >= p_start + make_interval(mins => p_minutes)) $$;

create function exchange_demo.create_booking(p_module uuid, p_custom_request uuid, p_instructor uuid, p_start timestamptz, p_software text,
  p_level exchange_demo.skill_level, p_objective text, p_acknowledged boolean, p_client_key text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); s exchange_demo.platform_settings; m exchange_demo.organization_members; x exchange_demo.modules; c exchange_demo.custom_requests;
  v uuid; ver uuid; cr int; mins int; ttl text; used int;
begin
  select id into v from exchange_demo.bookings where learner_id = me and client_key = p_client_key;
  if v is not null then return v; end if; -- the same click, sent twice
  select * into s from exchange_demo.platform_settings;
  select mm.* into m from exchange_demo.organization_members mm join exchange_demo.organizations o on o.id = mm.org_id
    where mm.user_id = me and mm.active and o.status = 'approved' for update of mm;
  if m.id is null then perform exchange_demo_app.fail('Sessions are booked with company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if p_acknowledged is not true then perform exchange_demo_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
  if p_custom_request is not null then
    select * into c from exchange_demo.custom_requests where id = p_custom_request and user_id = me for update;
    if c.id is null or c.status <> 'approved' or c.instructor_id is distinct from p_instructor or c.org_id <> m.org_id then perform exchange_demo_app.fail('This request is not ready to book.'); end if;
    if not exchange_demo_app.is_approved_instructor(p_instructor) then perform exchange_demo_app.fail('That instructor is not available for this request.'); end if;
    cr := c.credits; mins := c.credits * s.minutes_per_credit; ttl := c.skill;
  else
    select * into x from exchange_demo.modules where id = p_module and status = 'published';
    if x.id is null then perform exchange_demo_app.fail('That module is not available.'); end if;
    if not exchange_demo_app.is_approved_instructor(p_instructor) or not exists (select 1 from exchange_demo.instructor_qualifications where user_id = p_instructor and module_id = p_module and status = 'qualified') then
      perform exchange_demo_app.fail('That instructor is not qualified for this module.'); end if;
    select id into ver from exchange_demo.module_versions where module_id = p_module and is_current;
    cr := x.credits; mins := x.duration_minutes; ttl := x.title;
  end if;
  if p_instructor = me or exchange_demo_app.blocked(p_instructor) then perform exchange_demo_app.fail('That instructor is not available.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) then perform exchange_demo_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now.'); end if;
  if p_start > now() + make_interval(days => s.max_advance_days) then perform exchange_demo_app.fail('That time is too far ahead.'); end if;
  if not exchange_demo_app.slot_is_open(p_instructor, p_start, mins) then perform exchange_demo_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  if m.credit_limit is not null then
    select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'refund' then -l.amount else 0 end), 0) into used
      from exchange_demo.credit_ledger l join exchange_demo.bookings b on b.id = l.booking_id where b.learner_id = me and b.org_id = m.org_id;
    if used + cr > m.credit_limit then perform exchange_demo_app.fail('This would go over the ' || m.credit_limit || ' credits your company set aside for you.', 'insufficient_credits'); end if;
  end if;
  insert into exchange_demo.bookings (org_id, learner_id, instructor_id, module_id, version_id, custom_request_id, title, software, level, objective, starts_at, ends_at, credits, client_key)
  values (m.org_id, me, p_instructor, p_module, ver, p_custom_request, ttl, trim(p_software), p_level, coalesce(trim(p_objective), ''), p_start, p_start + make_interval(mins => mins), cr, p_client_key)
  returning id into v;
  perform exchange_demo_app.ledger(m.org_id, 'reserve', cr, 'booking:' || v || ':0:reserve', v, null, ttl);
  if p_custom_request is not null then update exchange_demo.custom_requests set status = 'booked' where id = c.id; end if;
  insert into exchange_demo.data_rule_acknowledgments (user_id, booking_id, version) values (me, v, s.data_rules_version);
  perform exchange_demo_app.event(v, 'requested');
  perform exchange_demo_app.notify(p_instructor, 'New session request', ttl, '/app/sessions/' || v);
  return v;
exception when exclusion_violation then perform exchange_demo_app.fail('That time was just booked. Please pick another.', 'slot_taken'); return null;
end $$;

create function exchange_demo.respond_booking(p_booking uuid, p_accept boolean, p_acknowledged boolean, p_meeting_url text, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and instructor_id = me for update;
  if b.id is null or b.status <> 'requested' then perform exchange_demo_app.fail('This request can no longer be answered.'); end if;
  if b.starts_at <= now() then perform exchange_demo_app.fail('The requested time has passed.'); end if;
  if p_accept then
    if p_acknowledged is not true then perform exchange_demo_app.fail('Please confirm the data-sharing rules.', 'rules'); end if;
    if not exchange_demo_app.is_approved_instructor(me) then perform exchange_demo_app.fail('Your instructor approval is not active.', 'forbidden'); end if;
    update exchange_demo.bookings set status = 'confirmed', meeting_url = coalesce(exchange_demo_app.clean_url(p_meeting_url), meeting_url) where id = b.id;
    insert into exchange_demo.data_rule_acknowledgments (user_id, booking_id, version) select me, b.id, data_rules_version from exchange_demo.platform_settings;
    perform exchange_demo_app.teaching_pay(b, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, true);
    perform exchange_demo_app.event(b.id, 'confirmed');
    perform exchange_demo_app.notify(b.learner_id, 'Your session is confirmed', b.title, '/app/sessions/' || b.id);
  else
    perform exchange_demo_app.settle(b.id, 0, 0, 'declined', p_note);
    if b.custom_request_id is not null then update exchange_demo.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
    perform exchange_demo_app.event(b.id, 'declined', p_note);
    perform exchange_demo_app.notify(b.learner_id, 'Your instructor could not take this session', 'The credits are available again. Please pick another time.', '/app/sessions/' || b.id);
  end if;
end $$;
create function exchange_demo.set_meeting_link(p_booking uuid, p_url text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  update exchange_demo.bookings set meeting_url = exchange_demo_app.clean_url(p_url) where id = p_booking and status in ('requested', 'confirmed')
    and (me in (learner_id, instructor_id) or exchange_demo_app.is_admin()) returning * into b;
  if b.id is null then perform exchange_demo_app.fail('The meeting link can no longer be changed.'); end if;
  perform exchange_demo_app.event(b.id, 'meeting link updated');
  perform exchange_demo_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'Meeting link updated', b.title, '/app/sessions/' || b.id);
end $$;
create function exchange_demo.propose_reschedule(p_booking uuid, p_start timestamptz) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; s exchange_demo.platform_settings;
begin
  select * into s from exchange_demo.platform_settings;
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' or b.starts_at <= now() then perform exchange_demo_app.fail('Only an upcoming confirmed session can be moved.'); end if;
  if p_start < now() + make_interval(hours => s.min_notice_hours) or p_start > now() + make_interval(days => s.max_advance_days) then
    perform exchange_demo_app.fail('Please choose a time at least ' || s.min_notice_hours || ' hours from now and within ' || s.max_advance_days || ' days.'); end if;
  if me = b.learner_id and not exchange_demo_app.slot_is_open(b.instructor_id, p_start, (extract(epoch from b.ends_at - b.starts_at) / 60)::int) then perform exchange_demo_app.fail('Your instructor is not available then.', 'slot_taken'); end if;
  update exchange_demo.bookings set proposed_start = p_start, proposed_by = me where id = b.id;
  perform exchange_demo_app.event(b.id, 'new time proposed', p_start::text);
  perform exchange_demo_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'A new time was proposed', b.title, '/app/sessions/' || b.id);
end $$;
create function exchange_demo.respond_reschedule(p_booking uuid, p_accept boolean) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' or b.proposed_start is null then perform exchange_demo_app.fail('There is no proposed time to answer.'); end if;
  if p_accept and b.proposed_by = me then perform exchange_demo_app.fail('The other person needs to accept the new time.', 'forbidden'); end if;
  if p_accept and b.proposed_start <= now() then perform exchange_demo_app.fail('The proposed time has passed.'); end if;
  if p_accept then update exchange_demo.bookings set starts_at = b.proposed_start, ends_at = b.proposed_start + (b.ends_at - b.starts_at), proposed_start = null, proposed_by = null where id = b.id;
  else update exchange_demo.bookings set proposed_start = null, proposed_by = null where id = b.id; end if;
  perform exchange_demo_app.event(b.id, case when p_accept then 'moved to a new time' else 'kept at the original time' end);
  perform exchange_demo_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, case when p_accept then 'Your session was moved' else 'Your session stays at its original time' end, b.title, '/app/sessions/' || b.id);
exception when exclusion_violation then perform exchange_demo_app.fail('That time clashes with another session.', 'slot_taken');
end $$;
create function exchange_demo.cancel_booking(p_booking uuid, p_reason text) returns int language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; s exchange_demo.platform_settings; pct int := 0; charge int; mins int;
begin
  select * into s from exchange_demo.platform_settings;
  select * into b from exchange_demo.bookings where id = p_booking and (me in (learner_id, instructor_id) or exchange_demo_app.is_admin()) for update;
  if b.id is null or b.status not in ('requested', 'confirmed') then perform exchange_demo_app.fail('This session can no longer be cancelled.'); end if;
  if b.starts_at <= now() and b.status = 'confirmed' then perform exchange_demo_app.fail('The session has started. Report what happened instead.'); end if;
  if me = b.learner_id and b.status = 'confirmed' and b.starts_at < now() + make_interval(hours => s.cancel_free_hours) then pct := s.late_cancel_charge_pct; end if;
  charge := ceil(b.credits * pct / 100.0);
  mins := round(extract(epoch from b.ends_at - b.starts_at) / 60 * pct / 100.0);
  perform exchange_demo_app.settle(b.id, charge, mins, 'cancelled', p_reason);
  if b.custom_request_id is not null and charge = 0 then update exchange_demo.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
  perform exchange_demo_app.event(b.id, 'cancelled', p_reason);
  if exchange_demo_app.is_admin() and me not in (b.learner_id, b.instructor_id) then perform exchange_demo_app.audit('booking.cancelled', 'booking', b.id::text); end if;
  perform exchange_demo_app.notify(u, 'Session cancelled', b.title, '/app/sessions/' || b.id) from unnest(array[b.learner_id, b.instructor_id]) u where u <> me;
  return charge;
end $$;
-- outcome: delivered | no_show_learner (instructor), no_show_instructor (learner)
create function exchange_demo.report_session(p_booking uuid, p_outcome text, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; s exchange_demo.platform_settings; mins int;
begin
  select * into s from exchange_demo.platform_settings;
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status <> 'confirmed' then perform exchange_demo_app.fail('This session is not open for an update.'); end if;
  if now() < b.starts_at + interval '10 minutes' then perform exchange_demo_app.fail('You can report this once the session is at least 10 minutes in.'); end if;
  mins := extract(epoch from b.ends_at - b.starts_at) / 60;
  if p_outcome = 'delivered' and me = b.instructor_id then
    update exchange_demo.bookings set status = 'delivered', delivered_at = now(), proposed_start = null, proposed_by = null where id = b.id;
    perform exchange_demo_app.notify(b.learner_id, 'How was your session?', 'Take the short assessment and leave a review to finish.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_learner' and me = b.instructor_id then
    perform exchange_demo_app.settle(b.id, ceil(b.credits * s.no_show_charge_pct / 100.0)::int, round(mins * s.no_show_charge_pct / 100.0)::int, 'no_show_learner', p_note);
    perform exchange_demo_app.notify(b.learner_id, 'You were marked as not attending', 'If this is wrong, open the session and dispute it.', '/app/sessions/' || b.id);
  elsif p_outcome = 'no_show_instructor' and me = b.learner_id then
    update exchange_demo.bookings set status = 'no_show_instructor', needs_resolution = true, status_note = coalesce(p_note, '') where id = b.id;
    perform exchange_demo_app.notify(b.instructor_id, 'You were marked as not attending', 'LaunchPad will review this.', '/app/sessions/' || b.id);
    perform exchange_demo_app.notify_admins('Instructor no-show reported', b.title, '/admin/sessions');
  else perform exchange_demo_app.fail('You cannot record that outcome.', 'forbidden'); end if;
  perform exchange_demo_app.event(b.id, replace(p_outcome, '_', ' '), p_note);
end $$;
create function exchange_demo.stop_session(p_booking uuid, p_kind text, p_description text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('confirmed', 'delivered') then perform exchange_demo_app.fail('This session is not in progress.'); end if;
  if b.starts_at > now() then perform exchange_demo_app.fail('This session has not started. Cancel it instead.'); end if;
  insert into exchange_demo.incident_reports (reporter_id, subject_id, booking_id, kind, description, session_stopped)
  values (me, case when me = b.learner_id then b.instructor_id else b.learner_id end, b.id, p_kind, p_description, true);
  update exchange_demo.bookings set status = 'incomplete', needs_resolution = true where id = b.id;
  perform exchange_demo_app.event(b.id, 'stopped');
  perform exchange_demo_app.notify(case when me = b.learner_id then b.instructor_id else b.learner_id end, 'Your session was stopped', 'LaunchPad will review it and settle the credits.', '/app/sessions/' || b.id);
  perform exchange_demo_app.notify_admins('Session stopped: ' || replace(p_kind, '_', ' '), b.title, '/admin/incidents');
end $$;
create function exchange_demo.dispute_session(p_booking uuid, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed', 'no_show_learner', 'cancelled') or coalesce(b.closed_at, now()) < now() - interval '14 days' then
    perform exchange_demo_app.fail('Sessions can be disputed for 14 days after they close.'); end if;
  if length(trim(coalesce(p_reason, ''))) < 10 then perform exchange_demo_app.fail('Tell us briefly what happened.'); end if;
  update exchange_demo.bookings set status = 'disputed', needs_resolution = true, status_note = trim(p_reason) where id = b.id;
  perform exchange_demo_app.event(b.id, 'disputed', p_reason);
  perform exchange_demo_app.notify_admins('Session disputed', b.title, '/admin/sessions');
end $$;
create function exchange_demo.admin_resolve_session(p_booking uuid, p_status exchange_demo.booking_status, p_credits int, p_pay_minutes int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare b exchange_demo.bookings;
begin
  perform exchange_demo_app.need_admin();
  select * into b from exchange_demo.bookings where id = p_booking;
  if b.id is null or b.status in ('requested', 'declined', 'expired') then perform exchange_demo_app.fail('This session cannot be resolved.'); end if;
  if p_status not in ('completed', 'cancelled', 'incomplete', 'no_show_learner', 'no_show_instructor') then perform exchange_demo_app.fail('Choose a final outcome.'); end if;
  if b.status = 'confirmed' and b.starts_at > now() then perform exchange_demo_app.fail('Cancel an upcoming session instead.'); end if;
  if p_pay_minutes < 0 or p_pay_minutes > 480 then perform exchange_demo_app.fail('Paid minutes must be between 0 and 480.'); end if;
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_demo_app.fail('Add a short note explaining the decision.'); end if;
  perform exchange_demo_app.settle(b.id, p_credits, p_pay_minutes, p_status, p_note);
  perform exchange_demo_app.event(b.id, 'resolved by LaunchPad', p_note);
  perform exchange_demo_app.audit('booking.resolved', 'booking', b.id::text, jsonb_build_object('from', b.status, 'to', p_status, 'credits', p_credits, 'pay_minutes', p_pay_minutes, 'note', p_note));
  perform exchange_demo_app.notify(u, 'LaunchPad reviewed your session', p_note, '/app/sessions/' || b.id) from unnest(array[b.learner_id, b.instructor_id]) u;
end $$;

-- ---------- assessments and reviews ----------
create function exchange_demo_app.normal(p text) returns text language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(lower(trim(coalesce(p, ''))), '[\s$,]+', '', 'g'), '(\.\d*?)0+$|\.$', '\1') $$;
create function exchange_demo.submit_assessment(p_assessment uuid, p_booking uuid, p_answers jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); a exchange_demo.assessments; v exchange_demo.module_versions; q record; ans jsonb; ok boolean; n int := 0; tot int := 0; pct int; res jsonb := '[]'; att uuid; missed boolean := false; pass boolean;
begin
  if not exchange_demo_app.can_take_assessment(p_assessment) then perform exchange_demo_app.fail('This assessment is not open to you yet.', 'forbidden'); end if;
  select * into a from exchange_demo.assessments where id = p_assessment;
  select * into v from exchange_demo.module_versions where id = a.version_id;
  if a.kind <> 'qualification' and not exists (select 1 from exchange_demo.bookings where id = p_booking and learner_id = me and module_id = v.module_id) then perform exchange_demo_app.fail('Open the assessment from your session.'); end if;
  if a.kind = 'qualification' and exists (select 1 from exchange_demo.assessment_attempts where user_id = me and assessment_id = a.id and not passed and created_at > now() - interval '7 days') then
    perform exchange_demo_app.fail('You can take this test again 7 days after your last try. Review the material first.', 'rate_limited'); end if;
  for q in select x.id, x.type, x.position, x.must_be_correct, k.correct, k.explanation from exchange_demo.assessment_questions x join exchange_demo.assessment_keys k on k.question_id = x.id where x.assessment_id = a.id order by x.position loop
    tot := tot + 1; ans := p_answers -> q.id::text;
    if q.type = 'short' then
      ok := exists (select 1 from jsonb_array_elements_text(q.correct) c where exchange_demo_app.normal(c) = exchange_demo_app.normal(ans #>> '{}') and exchange_demo_app.normal(c) <> '');
    else
      ok := jsonb_typeof(ans) = 'array' and ans @> q.correct and q.correct @> ans;
    end if;
    if coalesce(ok, false) then n := n + 1; elsif q.must_be_correct then missed := true; end if;
    res := res || jsonb_build_object('question_id', q.id, 'correct', coalesce(ok, false), 'explanation', case when a.kind = 'qualification' then null else q.explanation end);
  end loop;
  if tot = 0 then perform exchange_demo_app.fail('This assessment has no questions yet.'); end if;
  pct := floor(100.0 * n / tot); pass := pct >= a.pass_percent and not missed;
  insert into exchange_demo.assessment_attempts (user_id, assessment_id, booking_id, answers, score, max_score, percent, passed)
  values (me, a.id, case when a.kind = 'qualification' then null else p_booking end, p_answers, n, tot, pct, pass) returning id into att;
  if a.kind = 'qualification' then
    insert into exchange_demo.instructor_qualifications (user_id, module_id, version_id, status, test_score)
    values (me, v.module_id, v.id, case when pass then 'pending_review' else 'in_progress' end::exchange_demo.qualification_status, pct)
    on conflict (user_id, module_id) do update set test_score = greatest(coalesce(exchange_demo.instructor_qualifications.test_score, 0), excluded.test_score), version_id = excluded.version_id, updated_at = now(),
      status = case when exchange_demo.instructor_qualifications.status in ('qualified', 'pending_review', 'revoked') then exchange_demo.instructor_qualifications.status else excluded.status end;
    if pass then perform exchange_demo_app.notify_admins('Qualification test passed', (select full_name from exchange_demo.profiles where id = me), '/admin/instructors'); end if;
  end if;
  return jsonb_build_object('attempt', att, 'score', n, 'max', tot, 'percent', pct, 'passed', pass, 'missed_required', missed, 'results', case when a.kind = 'qualification' then null else res end);
end $$;
create function exchange_demo.record_practical_score(p_booking uuid, p_score int, p_max int, p_passed boolean, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings;
begin
  select * into b from exchange_demo.bookings where id = p_booking and (instructor_id = me or exchange_demo_app.is_admin());
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_demo_app.fail('Scores can be recorded after the session takes place.'); end if;
  insert into exchange_demo.practical_reviews (booking_id, reviewer_id, score, max_score, passed, note) values (b.id, me, p_score, p_max, p_passed, coalesce(p_note, ''))
  on conflict (booking_id) do update set reviewer_id = me, score = excluded.score, max_score = excluded.max_score, passed = excluded.passed, note = excluded.note, created_at = now();
  perform exchange_demo_app.event(b.id, 'practical score recorded');
  perform exchange_demo_app.notify(b.learner_id, 'Your practical test was marked', b.title, '/app/sessions/' || b.id);
exception when check_violation then perform exchange_demo_app.fail('The score must be between 0 and the maximum.');
end $$;
create function exchange_demo.submit_review(p_booking uuid, p_rating int, p_before int, p_after int, p_minutes_saved int, p_feedback text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); b exchange_demo.bookings; r text;
begin
  select * into b from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id) for update;
  if b.id is null or b.status not in ('delivered', 'completed') then perform exchange_demo_app.fail('You can review a session after it takes place.'); end if;
  r := case when me = b.learner_id then 'learner' else 'instructor' end;
  if r = 'learner' and b.status = 'delivered' and exists (select 1 from exchange_demo.assessments a where a.version_id = b.version_id and a.kind = 'post')
     and not exists (select 1 from exchange_demo.assessment_attempts t join exchange_demo.assessments a on a.id = t.assessment_id where t.booking_id = b.id and t.user_id = me and a.kind = 'post') then
    perform exchange_demo_app.fail('Please take the short knowledge check first.', 'assessment'); end if;
  insert into exchange_demo.session_reviews (booking_id, author_id, author_role, rating, confidence_before, confidence_after, minutes_saved_weekly, feedback)
  values (b.id, me, r, p_rating, case when r = 'learner' then p_before end, case when r = 'learner' then p_after end, case when r = 'learner' then p_minutes_saved end, coalesce(trim(p_feedback), ''));
  if r = 'learner' then
    if b.status = 'delivered' then
      perform exchange_demo_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
      perform exchange_demo_app.event(b.id, 'completed');
    end if;
    perform exchange_demo_app.notify(b.instructor_id, 'You received a review', b.title, '/app/sessions/' || b.id);
  end if;
exception when unique_violation then perform exchange_demo_app.fail('You already reviewed this session.', 'duplicate');
end $$;
-- Closes what time has decided. Safe to call as often as you like, by anyone signed in.
create function exchange_demo.housekeeping() returns void language plpgsql security definer set search_path = '' as $$
declare b record; h int;
begin
  perform exchange_demo_app.need_active();
  select auto_complete_hours into h from exchange_demo.platform_settings;
  for b in select * from exchange_demo.bookings where status = 'requested' and starts_at <= now() for update skip locked loop
    perform exchange_demo_app.settle(b.id, 0, 0, 'expired', 'The instructor did not answer in time.');
    if b.custom_request_id is not null then update exchange_demo.custom_requests set status = 'approved' where id = b.custom_request_id; end if;
    perform exchange_demo_app.notify(b.learner_id, 'A session request expired', 'The credits are available again.', '/app/sessions/' || b.id);
  end loop;
  for b in select * from exchange_demo.bookings where status = 'delivered' and delivered_at <= now() - make_interval(hours => h) for update skip locked loop
    perform exchange_demo_app.settle(b.id, b.credits, (extract(epoch from b.ends_at - b.starts_at) / 60)::int, 'completed');
    insert into exchange_demo.booking_events (booking_id, event, detail) values (b.id, 'completed', 'Closed automatically after ' || h || ' hours.');
  end loop;
  update exchange_demo.bookings set needs_resolution = true where status = 'confirmed' and ends_at < now() - interval '48 hours' and not needs_resolution;
end $$;

-- ---------- pay ----------
create function exchange_demo.log_preparation(p_booking uuid, p_minutes int, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); r int;
begin
  if not exchange_demo_app.is_approved_instructor(me) then perform exchange_demo_app.fail('Preparation time is for approved instructors.', 'forbidden'); end if;
  if p_minutes not between 5 and 240 then perform exchange_demo_app.fail('Enter between 5 and 240 minutes.'); end if;
  if length(trim(coalesce(p_note, ''))) < 5 then perform exchange_demo_app.fail('Say briefly what you prepared.'); end if;
  if p_booking is not null and not exists (select 1 from exchange_demo.bookings where id = p_booking and instructor_id = me) then perform exchange_demo_app.fail('Session not found.'); end if;
  if (select coalesce(sum(minutes), 0) from exchange_demo.compensation_entries where instructor_id = me and kind = 'preparation' and status = 'estimated' and created_at > now() - interval '7 days') + p_minutes > 1200 then
    perform exchange_demo_app.fail('That is more preparation time than we can record in a week. Please contact LaunchPad.', 'rate_limited'); end if;
  select preparation_rate_cents into r from exchange_demo.platform_settings;
  insert into exchange_demo.compensation_entries (instructor_id, booking_id, kind, minutes, rate_cents, amount_cents, note)
  values (me, p_booking, 'preparation', p_minutes, r, round(r * p_minutes / 60.0), trim(p_note));
end $$;
-- action: approve | pay | void
create function exchange_demo.admin_update_pay(p_ids uuid[], p_action text, p_reference text default null) returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform exchange_demo_app.need_admin();
  if p_action = 'approve' then
    update exchange_demo.compensation_entries e set status = 'approved', approved_by = auth.uid(), approved_at = now()
    where e.id = any (p_ids) and e.status = 'estimated' and (e.kind <> 'teaching' or exists (select 1 from exchange_demo.bookings b where b.id = e.booking_id and b.closed_at is not null and not b.needs_resolution));
  elsif p_action = 'pay' then
    if nullif(trim(p_reference), '') is null then perform exchange_demo_app.fail('Enter a payment reference.'); end if;
    update exchange_demo.compensation_entries set status = 'paid', paid_at = now(), payment_reference = trim(p_reference) where id = any (p_ids) and status = 'approved';
  elsif p_action = 'void' then
    update exchange_demo.compensation_entries set status = 'void' where id = any (p_ids) and status in ('estimated', 'approved') and kind <> 'teaching';
  else perform exchange_demo_app.fail('Unknown action.'); end if;
  get diagnostics n = row_count;
  if n = 0 then perform exchange_demo_app.fail('Nothing to update. Teaching pay can be approved once its session is closed.'); end if;
  perform exchange_demo_app.audit('pay.' || p_action, 'compensation', null, jsonb_build_object('entries', to_jsonb(p_ids), 'updated', n, 'reference', p_reference));
  return n;
end $$;

-- ---------- custom requests ----------
create function exchange_demo.submit_custom_request(p_skill text, p_software text, p_level exchange_demo.skill_level, p_process text, p_outcome text, p_no_confidential boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); o uuid; v uuid;
begin
  if p_no_confidential is not true then perform exchange_demo_app.fail('Please confirm your request has no confidential information.', 'rules'); end if;
  select m.org_id into o from exchange_demo.organization_members m join exchange_demo.organizations g on g.id = m.org_id where m.user_id = me and m.active and g.status = 'approved';
  if o is null then perform exchange_demo_app.fail('Custom requests use company credits. Ask your company administrator for an invitation.', 'no_company'); end if;
  if (select count(*) from exchange_demo.custom_requests where user_id = me and status = 'submitted') >= 5 then perform exchange_demo_app.fail('You have five requests waiting. We will answer those first.', 'rate_limited'); end if;
  insert into exchange_demo.custom_requests (user_id, org_id, skill, software, level, process, outcome) values (me, o, trim(p_skill), trim(p_software), p_level, trim(p_process), trim(p_outcome)) returning id into v;
  perform exchange_demo_app.notify_admins('New custom learning request', p_skill, '/admin/requests');
  return v;
end $$;
create function exchange_demo.admin_review_custom_request(p_request uuid, p_approve boolean, p_instructor uuid, p_credits int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare c exchange_demo.custom_requests;
begin
  perform exchange_demo_app.need_admin();
  select * into c from exchange_demo.custom_requests where id = p_request for update;
  if c.id is null or c.status not in ('submitted', 'approved') then perform exchange_demo_app.fail('This request was already closed.'); end if;
  if p_approve then
    if p_instructor is null or not exchange_demo_app.is_approved_instructor(p_instructor) then perform exchange_demo_app.fail('Choose an approved instructor.'); end if;
    if coalesce(p_credits, 0) < 1 then perform exchange_demo_app.fail('Set how many credits the session uses.'); end if;
    update exchange_demo.custom_requests set status = 'approved', instructor_id = p_instructor, credits = p_credits, review_note = coalesce(p_note, ''), reviewed_at = now() where id = c.id;
    perform exchange_demo_app.notify(p_instructor, 'You were matched with a custom request', c.skill, '/app/requests');
  else update exchange_demo.custom_requests set status = 'declined', review_note = coalesce(p_note, ''), reviewed_at = now() where id = c.id; end if;
  perform exchange_demo_app.audit(case when p_approve then 'request.approved' else 'request.declined' end, 'custom_request', c.id::text);
  perform exchange_demo_app.notify(c.user_id, case when p_approve then 'Your learning request is ready to book' else 'Update on your learning request' end, c.skill, '/app/requests');
end $$;

-- ---------- mentorship ----------
create function exchange_demo.mentor_directory() returns table (user_id uuid, full_name text, headline text, bio text, job_title text, industry text, job_function text, education text,
  leadership text, expertise text[], can_teach text[], wants_to_learn text[], topics text[], has_times boolean) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  return query select p.id, p.full_name, p.headline, p.bio, x.job_title, x.industry, x.job_function, x.education, x.leadership, x.expertise, x.can_teach, x.wants_to_learn, x.mentoring_topics,
    exists (select 1 from exchange_demo.availability_windows w where w.user_id = p.id and w.purpose = 'mentoring' and w.ends_at > now())
  from exchange_demo.professional_profiles x join exchange_demo.profiles p on p.id = x.user_id
  where x.mentoring_enabled and p.status = 'active' and p.id <> auth.uid() and not exchange_demo_app.blocked(p.id) order by p.full_name;
end $$;
create function exchange_demo.request_conversation(p_mentor uuid, p_topic text, p_message text, p_start timestamptz, p_acknowledged boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); v uuid;
begin
  if (select kind from exchange_demo.profiles where id = me) <> 'eic' then perform exchange_demo_app.fail('Career conversations are for students and early-career members.'); end if;
  if p_acknowledged is not true then perform exchange_demo_app.fail('Please confirm the conversation rules.', 'rules'); end if;
  if exchange_demo_app.blocked(p_mentor) or not exists (select 1 from exchange_demo.professional_profiles x join exchange_demo.profiles p on p.id = x.user_id where x.user_id = p_mentor and x.mentoring_enabled and p.status = 'active') then
    perform exchange_demo_app.fail('This person is not taking conversations right now.'); end if;
  if (select count(*) from exchange_demo.mentorship_requests where mentee_id = me and status = 'requested') >= 5 then perform exchange_demo_app.fail('You have five requests waiting for an answer.', 'rate_limited'); end if;
  if not exists (select 1 from exchange_demo.open_slots(p_mentor, 'mentoring', 30) g where g = p_start) then perform exchange_demo_app.fail('That time is no longer open. Please pick another.', 'slot_taken'); end if;
  insert into exchange_demo.mentorship_requests (mentee_id, mentor_id, topic, message, starts_at, ends_at) values (me, p_mentor, trim(p_topic), coalesce(trim(p_message), ''), p_start, p_start + interval '30 minutes') returning id into v;
  insert into exchange_demo.data_rule_acknowledgments (user_id, mentorship_id, version) select me, v, data_rules_version from exchange_demo.platform_settings;
  perform exchange_demo_app.notify(p_mentor, 'Career conversation request', p_topic, '/app/mentoring');
  return v;
exception when exclusion_violation then perform exchange_demo_app.fail('That time was just taken. Please pick another.', 'slot_taken'); return null;
end $$;
-- action: accept | decline | cancel | complete
create function exchange_demo.update_conversation(p_request uuid, p_action text, p_note text default '', p_meeting_url text default null, p_rating int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); m exchange_demo.mentorship_requests; other uuid;
begin
  select * into m from exchange_demo.mentorship_requests where id = p_request and me in (mentor_id, mentee_id) for update;
  if m.id is null then perform exchange_demo_app.fail('Conversation not found.'); end if;
  other := case when me = m.mentor_id then m.mentee_id else m.mentor_id end;
  if p_action = 'accept' and me = m.mentor_id and m.status = 'requested' and m.starts_at > now() then
    update exchange_demo.mentorship_requests set status = 'accepted', response_note = coalesce(p_note, ''), meeting_url = exchange_demo_app.clean_url(p_meeting_url) where id = m.id;
  elsif p_action = 'decline' and me = m.mentor_id and m.status = 'requested' then
    update exchange_demo.mentorship_requests set status = 'declined', response_note = coalesce(p_note, '') where id = m.id;
  elsif p_action = 'cancel' and m.status in ('requested', 'accepted') then
    update exchange_demo.mentorship_requests set status = 'cancelled', response_note = coalesce(p_note, '') where id = m.id;
  elsif p_action = 'complete' and ((m.status = 'accepted' and m.starts_at <= now()) or m.status = 'completed') then
    update exchange_demo.mentorship_requests set status = 'completed', mentee_rating = case when me = m.mentee_id then coalesce(p_rating, mentee_rating) else mentee_rating end where id = m.id;
    return;
  else perform exchange_demo_app.fail('That is not possible for this conversation.', 'forbidden'); end if;
  perform exchange_demo_app.notify(other, 'Career conversation ' || case p_action when 'accept' then 'accepted' when 'decline' then 'declined' else 'cancelled' end, m.topic, '/app/mentoring');
end $$;

-- ---------- reporting a problem ----------
create function exchange_demo.report_incident(p_kind text, p_description text, p_booking uuid default null, p_mentorship uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); other uuid;
begin
  if p_booking is not null then
    select case when me = learner_id then instructor_id else learner_id end into other from exchange_demo.bookings where id = p_booking and me in (learner_id, instructor_id);
    if other is null then perform exchange_demo_app.fail('Session not found.'); end if;
  elsif p_mentorship is not null then
    select case when me = mentor_id then mentee_id else mentor_id end into other from exchange_demo.mentorship_requests where id = p_mentorship and me in (mentor_id, mentee_id);
    if other is null then perform exchange_demo_app.fail('Conversation not found.'); end if;
  end if;
  insert into exchange_demo.incident_reports (reporter_id, subject_id, booking_id, mentorship_id, kind, description) values (me, other, p_booking, p_mentorship, p_kind, trim(p_description));
  perform exchange_demo_app.notify_admins('Problem reported: ' || replace(p_kind, '_', ' '), left(p_description, 120), '/admin/incidents');
end $$;
create function exchange_demo.admin_update_incident(p_incident uuid, p_status exchange_demo.incident_status, p_resolution text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  if p_status = 'resolved' and length(trim(coalesce(p_resolution, ''))) < 5 then perform exchange_demo_app.fail('Write how this was resolved.'); end if;
  update exchange_demo.incident_reports set status = p_status, resolution = coalesce(p_resolution, resolution), resolved_at = case when p_status = 'resolved' then now() end where id = p_incident;
  perform exchange_demo_app.audit('incident.' || p_status, 'incident', p_incident::text);
end $$;

-- Founder tools and reports. All of them re-check who is asking.

create function exchange_demo.admin_people(p_search text default '') returns table (id uuid, email text, full_name text, kind exchange_demo.account_kind, status exchange_demo.account_status,
  company text, instructor text, is_admin boolean, deletion_requested_at timestamptz, created_at timestamptz) language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  return query select p.id, u.email::text, p.full_name, p.kind, p.status, o.name, a.status::text, ad.user_id is not null, p.deletion_requested_at, p.created_at
  from exchange_demo.profiles p join auth.users u on u.id = p.id
    left join exchange_demo.organization_members m on m.user_id = p.id and m.active left join exchange_demo.organizations o on o.id = m.org_id
    left join exchange_demo.instructor_applications a on a.user_id = p.id left join exchange_demo.platform_admins ad on ad.user_id = p.id
  where coalesce(p_search, '') = '' or p.full_name ilike '%' || p_search || '%' or u.email ilike '%' || p_search || '%' or o.name ilike '%' || p_search || '%'
  order by p.created_at desc limit 500;
end $$;
create function exchange_demo.admin_set_account_status(p_user uuid, p_status exchange_demo.account_status, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  if p_user = auth.uid() then perform exchange_demo_app.fail('You cannot suspend your own account.'); end if;
  update exchange_demo.profiles set status = p_status where id = p_user;
  perform exchange_demo_app.audit('account.' || p_status, 'profile', p_user::text, jsonb_build_object('reason', p_reason));
end $$;
create function exchange_demo.admin_set_organization_status(p_org uuid, p_status exchange_demo.org_status) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  update exchange_demo.organizations set status = p_status where id = p_org;
  perform exchange_demo_app.audit('organization.' || p_status, 'organization', p_org::text);
  perform exchange_demo_app.notify(m.user_id, 'Your company workspace is ' || p_status, '', '/app/company') from exchange_demo.organization_members m where m.org_id = p_org and m.role = 'admin' and m.active;
end $$;
create function exchange_demo.admin_anonymize_user(p_user uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  if exists (select 1 from exchange_demo.platform_admins where user_id = p_user) then perform exchange_demo_app.fail('Remove administrator access first.'); end if;
  if exists (select 1 from exchange_demo.bookings where p_user in (learner_id, instructor_id) and (status in ('requested', 'confirmed', 'delivered') or needs_resolution)) then
    perform exchange_demo_app.fail('Close this person''s open sessions first.'); end if;
  update exchange_demo.profiles set full_name = 'Former member', headline = '', bio = '', status = 'suspended', deletion_requested_at = null where id = p_user;
  delete from exchange_demo.eic_profiles where user_id = p_user;
  delete from exchange_demo.professional_profiles where user_id = p_user;
  delete from exchange_demo.notifications where user_id = p_user;
  delete from exchange_demo.availability_windows where user_id = p_user;
  update exchange_demo.organization_members set active = false where user_id = p_user;
  update exchange_demo.instructor_applications set motivation = 'Removed at the member''s request.', experience = 'Removed at the member''s request.', status = 'rejected' where user_id = p_user;
  update exchange_demo.bookings set objective = '' where learner_id = p_user;
  update exchange_demo.mentorship_requests set message = '' where mentee_id = p_user;
  perform exchange_demo_app.audit('account.anonymized', 'profile', p_user::text);
end $$;
create function exchange_demo.admin_companies() returns table (id uuid, name text, industry text, status exchange_demo.org_status, people bigint, available int, reserved int, redeemed int, purchased int, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  return query select o.id, o.name, o.industry, o.status, (select count(*) from exchange_demo.organization_members m where m.org_id = o.id and m.active),
    coalesce(c.available, 0), coalesce(c.reserved, 0), coalesce(c.redeemed, 0), coalesce(c.purchased, 0), o.created_at
  from exchange_demo.organizations o left join exchange_demo.credit_accounts c on c.org_id = o.id order by o.created_at desc;
end $$;
create function exchange_demo.admin_save_settings(p jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  update exchange_demo.platform_settings s set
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
  perform exchange_demo_app.audit('settings.updated', 'settings', '1', p);
exception when check_violation then perform exchange_demo_app.fail('One of those values is outside the allowed range.');
end $$;
create function exchange_demo.admin_save_package(p_id uuid, p_name text, p_price_cents int, p_credits int, p_active boolean, p_sort int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  if p_id is null then insert into exchange_demo.credit_packages (name, price_cents, credits, active, sort) values (trim(p_name), p_price_cents, p_credits, p_active, p_sort);
  else update exchange_demo.credit_packages set name = trim(p_name), price_cents = p_price_cents, credits = p_credits, active = p_active, sort = p_sort where id = p_id; end if;
  perform exchange_demo_app.audit('package.saved', 'credit_package', p_id::text, jsonb_build_object('name', p_name, 'price_cents', p_price_cents, 'credits', p_credits, 'active', p_active));
exception when unique_violation then perform exchange_demo_app.fail('A package with that name already exists.');
  when check_violation then perform exchange_demo_app.fail('Price and credits must be positive.');
end $$;
create function exchange_demo.admin_save_module(p_id uuid, p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  perform exchange_demo_app.need_admin();
  if p_id is null then
    insert into exchange_demo.modules (slug, title, summary, audience, duration_minutes, credits, skill_level, objectives, software_options, status, sort)
    values (p ->> 'slug', p ->> 'title', coalesce(p ->> 'summary', ''), coalesce(p ->> 'audience', ''), (p ->> 'duration_minutes')::int, (p ->> 'credits')::int, coalesce(p ->> 'skill_level', ''),
      array(select jsonb_array_elements_text(p -> 'objectives')), array(select jsonb_array_elements_text(p -> 'software_options')), 'draft', 100) returning id into v;
    insert into exchange_demo.module_versions (module_id, version, is_current) values (v, '0.1', true);
  else
    update exchange_demo.modules set title = p ->> 'title', summary = coalesce(p ->> 'summary', ''), audience = coalesce(p ->> 'audience', ''), duration_minutes = (p ->> 'duration_minutes')::int,
      credits = (p ->> 'credits')::int, skill_level = coalesce(p ->> 'skill_level', ''), objectives = array(select jsonb_array_elements_text(p -> 'objectives')),
      software_options = array(select jsonb_array_elements_text(p -> 'software_options')), status = coalesce((p ->> 'status')::exchange_demo.publish_status, status) where id = p_id returning id into v;
  end if;
  perform exchange_demo_app.audit('module.saved', 'module', v::text, jsonb_build_object('title', p ->> 'title', 'status', p ->> 'status'));
  return v;
exception when unique_violation then perform exchange_demo_app.fail('A module with that web address already exists.'); return null;
  when check_violation then perform exchange_demo_app.fail('Check the title, web address, length and credits.'); return null;
end $$;
-- Loads a curriculum package as a new version and makes it current. Earlier versions stay for past sessions.
create function exchange_demo.admin_import_curriculum(p jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare m uuid; v uuid; a jsonb; q jsonb; x jsonb; aid uuid; qid uuid; mid uuid; i int; n int := 0; nq int := 0;
begin
  perform exchange_demo_app.need_admin();
  select id into m from exchange_demo.modules where slug = p ->> 'slug';
  if m is null then perform exchange_demo_app.fail('Create the module "' || coalesce(p ->> 'slug', '?') || '" first.'); end if;
  if exists (select 1 from exchange_demo.module_versions where module_id = m and version = p ->> 'version') then perform exchange_demo_app.fail('Version ' || (p ->> 'version') || ' is already loaded. Use a new version number.', 'duplicate'); end if;
  update exchange_demo.module_versions set is_current = false where module_id = m;
  insert into exchange_demo.module_versions (module_id, version, notes, is_current) values (m, p ->> 'version', coalesce(p ->> 'notes', ''), true) returning id into v;
  for x in select * from jsonb_array_elements(p -> 'materials') loop
    n := n + 1;
    insert into exchange_demo.module_materials (version_id, kind, title, audience, body_md, file_name, mime, after_session, sort)
    values (v, x ->> 'kind', x ->> 'title', case when x ->> 'audience' = 'learner' then 'learner' else 'instructor' end, x ->> 'body_md', x ->> 'file_name', x ->> 'mime',
      coalesce((x ->> 'after_session')::boolean, false), n) returning id into mid;
    if x ->> 'content_base64' is not null then insert into exchange_demo.material_files (material_id, content_base64) values (mid, x ->> 'content_base64'); end if;
  end loop;
  for a in select * from jsonb_array_elements(p -> 'assessments') loop
    insert into exchange_demo.assessments (version_id, kind, title, instructions, pass_percent)
    values (v, (a ->> 'kind')::exchange_demo.assessment_kind, a ->> 'title', coalesce(a ->> 'instructions', ''), coalesce((a ->> 'pass_percent')::int, 80)) returning id into aid;
    i := 0;
    for q in select * from jsonb_array_elements(a -> 'questions') loop
      insert into exchange_demo.assessment_questions (assessment_id, position, prompt, type, options, must_be_correct)
      values (aid, i + 1, q ->> 'prompt', q ->> 'type', coalesce(q -> 'options', '[]'), coalesce(a -> 'must_be_correct' @> to_jsonb(i), false)) returning id into qid;
      insert into exchange_demo.assessment_keys (question_id, correct, explanation) values (qid, q -> 'correct', coalesce(q ->> 'explanation', ''));
      i := i + 1; nq := nq + 1;
    end loop;
  end loop;
  perform exchange_demo_app.audit('curriculum.imported', 'module', m::text, jsonb_build_object('version', p ->> 'version', 'materials', n, 'questions', nq));
  return jsonb_build_object('version', p ->> 'version', 'materials', n, 'questions', nq);
end $$;
create function exchange_demo.admin_update_lead(p_id uuid, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_demo_app.need_admin(); update exchange_demo.demo_requests set status = p_status where id = p_id; end $$;
create function exchange_demo.admin_update_suggestion(p_id uuid, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_demo_app.need_admin(); update exchange_demo.module_suggestions set status = p_status where id = p_id; end $$;
create function exchange_demo.admin_add_expense(p_date date, p_category text, p_amount_cents int, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_admin();
  insert into exchange_demo.delivery_expenses (incurred_on, category, amount_cents, note) values (p_date, trim(p_category), p_amount_cents, coalesce(p_note, ''));
  perform exchange_demo_app.audit('expense.added', 'expense', null, jsonb_build_object('category', p_category, 'amount_cents', p_amount_cents));
end $$;
create function exchange_demo.admin_remove_expense(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin perform exchange_demo_app.need_admin(); delete from exchange_demo.delivery_expenses where id = p_id; perform exchange_demo_app.audit('expense.removed', 'expense', p_id::text); end $$;
create function exchange_demo.admin_run_retention() returns jsonb language plpgsql security definer set search_path = '' as $$
declare s exchange_demo.platform_settings; a int; b int; c int; d int;
begin
  perform exchange_demo_app.need_admin(); select * into s from exchange_demo.platform_settings;
  delete from exchange_demo.notifications where created_at < now() - make_interval(days => s.retain_notifications_days); get diagnostics a = row_count;
  delete from exchange_demo.demo_requests where created_at < now() - make_interval(days => s.retain_leads_days) and status in ('won', 'closed'); get diagnostics b = row_count;
  update exchange_demo.bookings set objective = '' where closed_at < now() - make_interval(days => s.retain_free_text_days) and objective <> ''; get diagnostics c = row_count;
  update exchange_demo.mentorship_requests set message = '' where ends_at < now() - make_interval(days => s.retain_free_text_days) and message <> ''; get diagnostics d = row_count;
  perform exchange_demo_app.audit('retention.run', 'settings', '1', jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d));
  return jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d);
end $$;

-- Company report: totals always, opinions only when enough people answered to stay anonymous.
create function exchange_demo.org_report(p_org uuid, p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare g int; r jsonb;
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can see this report.', 'forbidden'); end if;
  select min_group_size into g from exchange_demo.platform_settings;
  with b as (select * from exchange_demo.bookings where org_id = p_org and starts_at >= p_from and starts_at < p_to),
  rv as (select v.* from exchange_demo.session_reviews v join b on b.id = v.booking_id where v.author_role = 'learner'),
  pr as (select t.percent, t.user_id from exchange_demo.assessment_attempts t join exchange_demo.assessments a on a.id = t.assessment_id join b on b.id = t.booking_id where a.kind = 'pre'),
  po as (select t.percent, t.passed, t.user_id from exchange_demo.assessment_attempts t join exchange_demo.assessments a on a.id = t.assessment_id join b on b.id = t.booking_id where a.kind = 'post')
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
    'pre_score', case when (select count(distinct user_id) from pr) >= g then (select round(avg(percent)) from pr) end,
    'post_score', case when (select count(distinct user_id) from po) >= g then (select round(avg(percent)) from po) end,
    'post_pass_rate', case when (select count(distinct user_id) from po) >= g then (select round(100.0 * count(*) filter (where passed) / count(*)) from po) end
  ) into r;
  return r;
end $$;
create function exchange_demo.org_people(p_org uuid) returns table (member_id uuid, user_id uuid, full_name text, role exchange_demo.org_role, active boolean, credit_limit int, completed bigint, upcoming bigint, credits_used bigint, credits_held bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform exchange_demo_app.need_active();
  if not (exchange_demo_app.is_org_admin(p_org) or exchange_demo_app.is_admin()) then perform exchange_demo_app.fail('Only a company administrator can see this.', 'forbidden'); end if;
  return query select m.id, m.user_id, p.full_name, m.role, m.active, m.credit_limit,
    (select count(*) from exchange_demo.bookings b where b.org_id = p_org and b.learner_id = m.user_id and b.status = 'completed'),
    (select count(*) from exchange_demo.bookings b where b.org_id = p_org and b.learner_id = m.user_id and b.status in ('requested', 'confirmed')),
    (select coalesce(sum(case l.kind when 'redeem' then l.amount when 'refund' then -l.amount else 0 end), 0) from exchange_demo.credit_ledger l join exchange_demo.bookings b on b.id = l.booking_id where b.org_id = p_org and b.learner_id = m.user_id),
    (select coalesce(sum(case l.kind when 'reserve' then l.amount when 'release' then -l.amount when 'redeem' then -l.amount else 0 end), 0) from exchange_demo.credit_ledger l join exchange_demo.bookings b on b.id = l.booking_id where b.org_id = p_org and b.learner_id = m.user_id)
  from exchange_demo.organization_members m join exchange_demo.profiles p on p.id = m.user_id where m.org_id = p_org order by m.active desc, p.full_name;
end $$;

-- Founder numbers come only from recorded activity. Unused credits are shown as owed, never as earned.
create function exchange_demo.founder_metrics(p_from timestamptz, p_to timestamptz) returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
    'post_average', (select round(avg(t.percent)) from exchange_demo.assessment_attempts t join exchange_demo.assessments a on a.id = t.assessment_id where a.kind = 'post' and t.created_at >= p_from and t.created_at < p_to),
    'pre_average', (select round(avg(t.percent)) from exchange_demo.assessment_attempts t join exchange_demo.assessments a on a.id = t.assessment_id where a.kind = 'pre' and t.created_at >= p_from and t.created_at < p_to),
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

-- ---------- who may call what ----------
revoke execute on all functions in schema exchange_demo from public, anon, exchange_demo_member;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'exchange_demo' and p.prosecdef loop
    execute format('grant execute on function %s to exchange_demo_member', f.sig);
  end loop;
end $$;
grant execute on function exchange_demo.public_settings(), exchange_demo.preview_invite(text),
  exchange_demo.submit_demo_request(text, text, text, text, text, text, text) to anon;
revoke execute on all functions in schema exchange_demo_app from public;

-- ---------- launch catalog: two modules, three packages ----------
insert into exchange_demo.credit_packages (name, price_cents, credits, sort) values
  ('Founding Corporate Pilot', 50000, 20, 1), ('Standard Package', 120000, 40, 2), ('Growth Package', 240000, 80, 3);
insert into exchange_demo.modules (slug, title, summary, audience, duration_minutes, credits, skill_level, objectives, software_options, status, sort) values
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
insert into exchange_demo.module_versions (module_id, version, notes, is_current) select id, '0.0', 'Placeholder until the curriculum package is loaded.', true from exchange_demo.modules;

-- Skills for a professional's task. A module is a set of learning objectives. Each lesson starts from the professional's own
-- task, and the student teaches the skill that solves it. LaunchPad reviews each person's resume and projects first. The test, the two written exercises and the
-- scored practice lesson still come after that review.

alter table exchange_demo.instructor_applications add column rules_version text, add column rules_agreed_at timestamptz;

create table exchange_demo.instructor_projects (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  title text not null check (length(title) between 3 and 120),
  summary text not null check (length(summary) between 20 and 1000),
  link text not null default '' check (link = '' or (link ~ '^https://[^\s]+$' and length(link) <= 500)),
  sort int not null default 0
);
create index on exchange_demo.instructor_projects (user_id);
create table exchange_demo.teaching_approaches (
  user_id uuid not null references exchange_demo.profiles (id) on delete cascade,
  module_id uuid not null references exchange_demo.modules (id) on delete cascade,
  title text not null check (length(title) between 5 and 120),
  approach text not null check (length(approach) between 40 and 1500),
  updated_at timestamptz not null default now(),
  primary key (user_id, module_id)
);
-- Personal information: only the applicant and LaunchPad can open it. Never shown to professionals or companies.
create table exchange_demo.instructor_resumes (
  user_id uuid primary key references exchange_demo.profiles (id) on delete cascade,
  file_name text not null check (length(file_name) between 1 and 160),
  content_base64 text not null check (length(content_base64) <= 4000000),
  uploaded_at timestamptz not null default now()
);
alter table exchange_demo.instructor_projects enable row level security;
alter table exchange_demo.teaching_approaches enable row level security;
alter table exchange_demo.instructor_resumes enable row level security;
revoke all on exchange_demo.instructor_projects, exchange_demo.teaching_approaches, exchange_demo.instructor_resumes from anon, exchange_demo_member;
grant select on exchange_demo.instructor_projects, exchange_demo.teaching_approaches, exchange_demo.instructor_resumes to exchange_demo_member;
create policy "own projects" on exchange_demo.instructor_projects for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());
create policy "visible approaches" on exchange_demo.teaching_approaches for select to exchange_demo_member using (exchange_demo_app.can_view_profile(user_id));
create policy "own resume" on exchange_demo.instructor_resumes for select to exchange_demo_member using (user_id = auth.uid() or exchange_demo_app.is_admin());

-- Someone whose approval was withdrawn is no longer listed, so their profile closes too.
create or replace function exchange_demo_app.can_view_profile(p_user uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select p_user = auth.uid() or exchange_demo_app.is_admin() or (exchange_demo_app.is_active() and (
    exists (select 1 from exchange_demo.bookings b where (b.learner_id = auth.uid() and b.instructor_id = p_user)
                                               or (b.instructor_id = auth.uid() and b.learner_id = p_user))
    or exists (select 1 from exchange_demo.mentorship_requests m where (m.mentee_id = auth.uid() and m.mentor_id = p_user)
                                                              or (m.mentor_id = auth.uid() and m.mentee_id = p_user))
    or exists (select 1 from exchange_demo.organization_members me join exchange_demo.organization_members them on them.org_id = me.org_id
               where me.user_id = auth.uid() and me.role = 'admin' and me.active and them.user_id = p_user)
    or (not exchange_demo_app.blocked(p_user) and (
      (exchange_demo_app.is_approved_instructor(p_user) and exists (select 1 from exchange_demo.instructor_qualifications q
              where q.user_id = p_user and q.status = 'qualified'))
      or exists (select 1 from exchange_demo.professional_profiles pp join exchange_demo.profiles p on p.id = pp.user_id
                 where pp.user_id = p_user and pp.mentoring_enabled and p.status = 'active'))))) $$;

-- The demonstration never accepts a real resume. It stores this fictional one instead.
create function exchange_demo_app.sample_resume() returns text language sql immutable set search_path = '' as $$
  select 'JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUl0gL0NvdW50IDEgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvQ29udGVudHMgNCAwIFIgL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgNSAwIFIgPj4gPj4gPj4KZW5kb2JqCjQgMCBvYmoKPDwgL0xlbmd0aCAzNzggPj4Kc3RyZWFtCkJUIDcyIDcyMCBUZAovRjEgMjAgVGYgKFNhbXBsZSByZXN1bWUpIFRqIDAgLTI4IFRkCi9GMSAxMSBUZiAoVGhpcyBpcyBhIGZpY3Rpb25hbCBkb2N1bWVudCBmb3IgdGhlIExhdW5jaFBhZCBFeGNoYW5nZSBkZW1vbnN0cmF0aW9uLikgVGogMCAtMjggVGQKL0YxIDExIFRmIChFZHVjYXRpb246IEV4YW1wbGUgU3RhdGUgVW5pdmVyc2l0eSwgY2xhc3Mgb2YgbmV4dCB5ZWFyKSBUaiAwIC0yOCBUZAovRjEgMTEgVGYgKFByb2plY3RzOiBsYWIgZGF0YSBjbGVhbnVwIHdvcmtib29rLCBjYW1wdXMgY2x1YiByZXBvcnRpbmcgdGVtcGxhdGUpIFRqIDAgLTI4IFRkCi9GMSAxMSBUZiAoRXhwZXJpZW5jZTogcGVlciB0dXRvciwgdHdvIHllYXJzKSBUaiAwIC0yOCBUZApFVAplbmRzdHJlYW0KZW5kb2JqCjUgMCBvYmoKPDwgL1R5cGUgL0ZvbnQgL1N1YnR5cGUgL1R5cGUxIC9CYXNlRm9udCAvSGVsdmV0aWNhID4+CmVuZG9iagp4cmVmCjAgNgowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMDkgMDAwMDAgbiAKMDAwMDAwMDA1OCAwMDAwMCBuIAowMDAwMDAwMTE1IDAwMDAwIG4gCjAwMDAwMDAyNDEgMDAwMDAgbiAKMDAwMDAwMDY3MCAwMDAwMCBuIAp0cmFpbGVyCjw8IC9TaXplIDYgL1Jvb3QgMSAwIFIgPj4Kc3RhcnR4cmVmCjc0MAolJUVPRgo=' $$;

create function exchange_demo_app.store_showcase(p_user uuid, p_projects jsonb, p_approaches jsonb) returns void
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

drop function exchange_demo.apply_to_teach(text, text, uuid[]);
create function exchange_demo.apply_to_teach(p_motivation text, p_experience text, p_projects jsonb, p_approaches jsonb, p_agreed boolean, p_resume_name text, p_resume text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active(); s exchange_demo.platform_settings;
begin
  select * into s from exchange_demo.platform_settings;
  if (select kind from exchange_demo.profiles where id = me) <> 'eic' then perform exchange_demo_app.fail('Teaching is open to students and early-career accounts.'); end if;
  if p_agreed is not true then perform exchange_demo_app.fail('Please agree to the data-sharing rules.', 'rules'); end if;
  if length(trim(coalesce(p_motivation, ''))) < 20 or length(trim(coalesce(p_experience, ''))) < 20 then perform exchange_demo_app.fail('Please write at least a sentence or two for each answer.'); end if;
  if s.environment = 'demo' then
    if coalesce(p_resume, '') <> '' then perform exchange_demo_app.fail('This is the demonstration, so it does not accept real resumes.', 'demo'); end if;
    p_resume_name := 'sample-resume.pdf'; p_resume := exchange_demo_app.sample_resume();
  end if;
  if coalesce(p_resume, '') = '' then perform exchange_demo_app.fail('Please attach your resume.'); end if;
  if left(p_resume, 6) <> 'JVBERi' or p_resume !~ '^[A-Za-z0-9+/]+=*$' then perform exchange_demo_app.fail('Please attach your resume as a PDF.'); end if;
  if length(p_resume) > 4000000 then perform exchange_demo_app.fail('That file is too large. Please use a PDF under 3 MB.'); end if;
  insert into exchange_demo.instructor_applications (user_id, motivation, experience, module_ids, rules_version, rules_agreed_at)
  values (me, trim(p_motivation), trim(p_experience), '{}', s.data_rules_version, now())
  on conflict (user_id) do update set motivation = excluded.motivation, experience = excluded.experience, rules_version = excluded.rules_version, rules_agreed_at = excluded.rules_agreed_at,
    status = 'submitted', created_at = now(), review_note = '' where exchange_demo.instructor_applications.status = 'rejected';
  if not found then perform exchange_demo_app.fail('Your application is already with us.'); end if;
  delete from exchange_demo.teaching_approaches where user_id = me;
  perform exchange_demo_app.store_showcase(me, p_projects, p_approaches);
  update exchange_demo.instructor_applications set module_ids = (select array_agg(module_id) from exchange_demo.teaching_approaches where user_id = me) where user_id = me;
  insert into exchange_demo.instructor_resumes (user_id, file_name, content_base64) values (me, left(coalesce(nullif(trim(p_resume_name), ''), 'resume.pdf'), 160), p_resume)
  on conflict (user_id) do update set file_name = excluded.file_name, content_base64 = excluded.content_base64, uploaded_at = now();
  perform exchange_demo_app.notify_admins('New instructor application', (select full_name from exchange_demo.profiles where id = me), '/admin/instructors');
end $$;

-- An approved instructor keeps their projects and approach current. A module they add still needs its test and practice lesson.
create function exchange_demo.save_showcase(p_projects jsonb, p_approaches jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  if not exchange_demo_app.is_approved_instructor(me) then perform exchange_demo_app.fail('LaunchPad approves instructors first.'); end if;
  perform exchange_demo_app.store_showcase(me, p_projects, p_approaches);
end $$;
create function exchange_demo.delete_resume() returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := exchange_demo_app.need_active();
begin
  if exists (select 1 from exchange_demo.instructor_applications where user_id = me and status = 'submitted') then perform exchange_demo_app.fail('You can delete it once LaunchPad has decided on your application.'); end if;
  delete from exchange_demo.instructor_resumes where user_id = me;
end $$;

-- Each module version carries its own practice lesson standard, because the modules are scored on different things.
-- The first score is always the one about data rules, which needs at least a 3.
alter table exchange_demo.module_versions add column lesson_standard jsonb not null default
  '{"scores": ["Data protection", "Accuracy", "Clear explanation", "Demonstration", "Coaching", "Active practice", "Critical review", "Time and close"], "exercises": ["Finding mistakes", "Practical test"]}'
  check (jsonb_typeof(lesson_standard -> 'scores') = 'array' and jsonb_array_length(lesson_standard -> 'scores') between 1 and 12 and jsonb_typeof(lesson_standard -> 'exercises') = 'array');
create or replace function exchange_demo.admin_review_qualification(p_qualification uuid, p_action text, p_scores jsonb, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare q exchange_demo.instructor_qualifications; pct int; low int; std jsonb; rubric text[]; ex text;
begin
  perform exchange_demo_app.need_admin();
  select * into q from exchange_demo.instructor_qualifications where id = p_qualification for update;
  if q.id is null then perform exchange_demo_app.fail('Qualification not found.'); end if;
  if p_action in ('qualify', 'retry') then
    if q.status <> 'pending_review' then perform exchange_demo_app.fail('The instructor needs to pass the qualification test first.'); end if;
    if exists (select 1 from exchange_demo.teaching_evaluations where instructor_id = q.user_id and module_id = q.module_id and created_at > now() - interval '7 days') then
      perform exchange_demo_app.fail('This instructor was scored in the last 7 days. They can try again after that.'); end if;
    -- The written standard that came with this version of the module.
    select lesson_standard into std from exchange_demo.module_versions where id = q.version_id;
    select array_agg(value order by ordinality) into rubric from jsonb_array_elements_text(std -> 'scores') with ordinality;
    if exists (select 1 from unnest(rubric) r where coalesce(p_scores ->> r, '') !~ '^[1-4]$') then perform exchange_demo_app.fail('Score every part of the practice lesson from 1 to 4.'); end if;
    select round(100.0 * sum((p_scores ->> r)::int) / (4 * cardinality(rubric))), min((p_scores ->> r)::int) into pct, low from unnest(rubric) r;
    if p_action = 'qualify' then
      for ex in select value from jsonb_array_elements_text(std -> 'exercises') loop
        if (p_scores -> ex) is distinct from 'true'::jsonb then perform exchange_demo_app.fail('Confirm that the instructor passed every written exercise.'); end if;
      end loop;
      if (p_scores ->> rubric[1])::int < 3 then perform exchange_demo_app.fail(rubric[1] || ' needs a score of at least 3.'); end if;
      if low < 2 then perform exchange_demo_app.fail('A score of 1 on any part means the instructor cannot be approved yet.'); end if;
      if (select avg((p_scores ->> r)::int) from unnest(rubric) r) < 3 then perform exchange_demo_app.fail('The practice lesson needs an average of at least 3.'); end if;
    elsif nullif(trim(p_note), '') is null then perform exchange_demo_app.fail('Tell the instructor what to work on.'); end if;
    insert into exchange_demo.teaching_evaluations (instructor_id, module_id, evaluator_id, scores, percent, notes) values (q.user_id, q.module_id, auth.uid(), p_scores, pct, coalesce(p_note, ''));
    if p_action = 'qualify' then
      update exchange_demo.instructor_qualifications set status = 'qualified', rubric_score = pct, review_note = coalesce(p_note, ''), verified_by = auth.uid(), verified_at = now(), updated_at = now() where id = q.id;
      perform exchange_demo_app.notify(q.user_id, 'You are qualified to teach', (select title from exchange_demo.modules where id = q.module_id), '/app/availability');
    else
      update exchange_demo.instructor_qualifications set rubric_score = pct, review_note = p_note, updated_at = now() where id = q.id;
      perform exchange_demo_app.notify(q.user_id, 'Your practice lesson was scored', 'Read the feedback. You can try again after 7 days.', '/app/teach');
    end if;
  elsif p_action = 'revoke' then
    update exchange_demo.instructor_qualifications set status = 'revoked', review_note = coalesce(p_note, ''), updated_at = now() where id = q.id;
    perform exchange_demo_app.notify(q.user_id, 'A teaching qualification was withdrawn', coalesce(p_note, ''), '/app/teach');
  else perform exchange_demo_app.fail('Unknown action.'); end if;
  perform exchange_demo_app.audit('qualification.' || p_action, 'qualification', q.id::text, jsonb_build_object('user', q.user_id, 'module', q.module_id, 'rubric', pct));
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

-- Resumes and showcases leave with the person. Declined applicants' resumes follow the free-text retention period.
create function exchange_demo_app.forget_showcase() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from exchange_demo.instructor_projects where user_id = old.user_id;
  delete from exchange_demo.teaching_approaches where user_id = old.user_id;
  delete from exchange_demo.instructor_resumes where user_id = old.user_id;
  return old;
end $$;
create trigger forget_showcase after delete on exchange_demo.eic_profiles for each row execute function exchange_demo_app.forget_showcase();
create or replace function exchange_demo.admin_run_retention() returns jsonb language plpgsql security definer set search_path = '' as $$
declare s exchange_demo.platform_settings; a int; b int; c int; d int; e int;
begin
  perform exchange_demo_app.need_admin(); select * into s from exchange_demo.platform_settings;
  delete from exchange_demo.notifications where created_at < now() - make_interval(days => s.retain_notifications_days); get diagnostics a = row_count;
  delete from exchange_demo.demo_requests where created_at < now() - make_interval(days => s.retain_leads_days) and status in ('won', 'closed'); get diagnostics b = row_count;
  update exchange_demo.bookings set objective = '' where closed_at < now() - make_interval(days => s.retain_free_text_days) and objective <> ''; get diagnostics c = row_count;
  update exchange_demo.mentorship_requests set message = '' where ends_at < now() - make_interval(days => s.retain_free_text_days) and message <> ''; get diagnostics d = row_count;
  delete from exchange_demo.instructor_resumes r using exchange_demo.instructor_applications p where p.user_id = r.user_id and p.status = 'rejected'
    and p.reviewed_at < now() - make_interval(days => s.retain_free_text_days); get diagnostics e = row_count;
  perform exchange_demo_app.audit('retention.run', 'settings', '1', jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d, 'resumes', e));
  return jsonb_build_object('notifications', a, 'leads', b, 'session_notes', c, 'conversation_messages', d, 'resumes', e);
end $$;

revoke execute on function exchange_demo_app.sample_resume(), exchange_demo_app.store_showcase(uuid, jsonb, jsonb), exchange_demo_app.forget_showcase() from public, anon, exchange_demo_member;
revoke execute on function exchange_demo.apply_to_teach(text, text, jsonb, jsonb, boolean, text, text), exchange_demo.save_showcase(jsonb, jsonb), exchange_demo.delete_resume(), exchange_demo.module_instructors(uuid) from public, anon;
grant execute on function exchange_demo.apply_to_teach(text, text, jsonb, jsonb, boolean, text, text), exchange_demo.save_showcase(jsonb, jsonb), exchange_demo.delete_resume(), exchange_demo.module_instructors(uuid) to exchange_demo_member;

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
    ('founder', 'professional', 'Jordan Ellis', 'LaunchPad founder', 'Runs the Exchange pilot.'),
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

-- Visitors can change things, so put the demonstration back every night where the scheduler exists (hosted Supabase).
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('reset-exchange-demo', '0 9 * * *', 'select exchange_demo_app.reset_demo()');
  end if;
end $$;

revoke select on exchange_demo.assessment_keys from exchange_demo_member;
