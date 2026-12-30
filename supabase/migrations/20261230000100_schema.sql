-- LaunchPad Exchange: tables, constraints and the append-only credit ledger.
-- Everything lives in two schemas of its own, exchange and exchange_app. Nothing in "public" is read, changed or
-- granted, so Exchange can share a Supabase project with the Career Hub and the podcast site.
create schema exchange;
grant usage on schema exchange to anon, authenticated, service_role;

create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;
create extension if not exists pgcrypto with schema extensions;
create schema exchange_app;

create type exchange.account_kind as enum ('eic', 'professional');
create type exchange.account_status as enum ('active', 'suspended');
create type exchange.org_status as enum ('pending', 'approved', 'suspended');
create type exchange.org_role as enum ('admin', 'employee');
create type exchange.skill_level as enum ('beginner', 'intermediate', 'advanced');
create type exchange.publish_status as enum ('draft', 'published', 'retired');
create type exchange.application_status as enum ('submitted', 'approved', 'rejected');
create type exchange.qualification_status as enum ('in_progress', 'pending_review', 'qualified', 'revoked');
create type exchange.availability_purpose as enum ('teaching', 'mentoring');
create type exchange.booking_status as enum (
  'requested', 'confirmed', 'delivered', 'completed', 'declined', 'cancelled', 'expired',
  'no_show_learner', 'no_show_instructor', 'incomplete', 'disputed');
create type exchange.ledger_kind as enum ('purchase', 'adjustment', 'reserve', 'release', 'redeem', 'refund');
create type exchange.purchase_status as enum ('requested', 'invoiced', 'paid', 'cancelled');
create type exchange.pay_kind as enum ('teaching', 'preparation', 'adjustment');
create type exchange.pay_status as enum ('estimated', 'approved', 'paid', 'void');
create type exchange.assessment_kind as enum ('pre', 'post', 'practical', 'qualification');
create type exchange.request_status as enum ('submitted', 'approved', 'declined', 'booked', 'withdrawn');
create type exchange.mentorship_status as enum ('requested', 'accepted', 'declined', 'cancelled', 'completed');
create type exchange.incident_status as enum ('open', 'reviewing', 'resolved');

-- ---------- configuration (one row) ----------
create table exchange.platform_settings (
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
insert into exchange.platform_settings (id) values (1);

-- ---------- people ----------
create table exchange.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  kind exchange.account_kind not null,
  status exchange.account_status not null default 'active',
  full_name text not null default '' check (length(full_name) <= 120),
  headline text not null default '' check (length(headline) <= 160),
  bio text not null default '' check (length(bio) <= 1500),
  timezone text not null default 'America/New_York' check (length(timezone) <= 64),
  terms_version text,
  onboarded_at timestamptz,
  deletion_requested_at timestamptz,
  created_at timestamptz not null default now()
);
create table exchange.eic_profiles (
  user_id uuid primary key references exchange.profiles (id) on delete cascade,
  university text not null default '' check (length(university) <= 160),
  major text not null default '' check (length(major) <= 160),
  graduation_year int check (graduation_year between 1990 and 2045),
  interests text[] not null default '{}',
  career_aspirations text not null default '' check (length(career_aspirations) <= 1000),
  can_teach text[] not null default '{}',
  wants_to_learn text[] not null default '{}'
);
create table exchange.professional_profiles (
  user_id uuid primary key references exchange.profiles (id) on delete cascade,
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
create table exchange.platform_admins (
  user_id uuid primary key references exchange.profiles (id) on delete cascade,
  granted_at timestamptz not null default now()
);
create table exchange.user_blocks (
  blocker_id uuid not null references exchange.profiles (id) on delete cascade,
  blocked_id uuid not null references exchange.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id), check (blocker_id <> blocked_id)
);

-- ---------- companies ----------
create table exchange.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 160),
  industry text not null default '' check (length(industry) <= 80),
  status exchange.org_status not null default 'pending',
  approved_software text[] not null default '{}',
  created_by uuid references exchange.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create table exchange.organization_members (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange.organizations (id) on delete cascade,
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  role exchange.org_role not null default 'employee',
  active boolean not null default true,
  credit_limit int check (credit_limit >= 0),
  joined_at timestamptz not null default now(),
  unique (org_id, user_id)
);
create unique index one_active_org_per_person on exchange.organization_members (user_id) where active;
create table exchange.organization_invites (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange.organizations (id) on delete cascade,
  email text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' and length(email) <= 254),
  role exchange.org_role not null default 'employee',
  token text not null unique default encode(extensions.gen_random_bytes(24), 'hex'),
  invited_by uuid references exchange.profiles (id) on delete set null,
  expires_at timestamptz not null default now() + interval '14 days',
  accepted_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index one_open_invite on exchange.organization_invites (org_id, lower(email))
  where accepted_at is null and revoked_at is null;

-- ---------- curriculum ----------
create table exchange.modules (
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
  status exchange.publish_status not null default 'draft',
  sort int not null default 0,
  created_at timestamptz not null default now()
);
create table exchange.module_versions (
  id uuid primary key default gen_random_uuid(),
  module_id uuid not null references exchange.modules (id) on delete cascade,
  version text not null check (length(version) <= 20),
  notes text not null default '',
  is_current boolean not null default false,
  created_at timestamptz not null default now(),
  unique (module_id, version)
);
create unique index one_current_version on exchange.module_versions (module_id) where is_current;
create table exchange.module_materials (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references exchange.module_versions (id) on delete cascade,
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
create table exchange.material_files (
  material_id uuid primary key references exchange.module_materials (id) on delete cascade,
  content_base64 text not null check (length(content_base64) <= 14000000)
);
create table exchange.assessments (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references exchange.module_versions (id) on delete cascade,
  kind exchange.assessment_kind not null,
  title text not null,
  instructions text not null default '',
  pass_percent int not null default 80 check (pass_percent between 0 and 100),
  unique (version_id, kind)
);
create table exchange.assessment_questions (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references exchange.assessments (id) on delete cascade,
  position int not null,
  prompt text not null,
  type text not null check (type in ('single', 'multi', 'short')),
  options jsonb not null default '[]',
  must_be_correct boolean not null default false,
  unique (assessment_id, position)
);
-- Never readable by members. Grading happens inside the database.
create table exchange.assessment_keys (
  question_id uuid primary key references exchange.assessment_questions (id) on delete cascade,
  correct jsonb not null,
  explanation text not null default ''
);

-- ---------- instructors ----------
create table exchange.instructor_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references exchange.profiles (id) on delete cascade,
  motivation text not null check (length(motivation) between 20 and 2000),
  experience text not null check (length(experience) between 20 and 2000),
  module_ids uuid[] not null default '{}',
  status exchange.application_status not null default 'submitted',
  review_note text not null default '',
  reviewed_by uuid references exchange.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create table exchange.instructor_qualifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  module_id uuid not null references exchange.modules (id) on delete cascade,
  version_id uuid not null references exchange.module_versions (id) on delete cascade,
  status exchange.qualification_status not null default 'in_progress',
  test_score int,
  rubric_score int check (rubric_score between 0 and 100),
  review_note text not null default '',
  verified_by uuid references exchange.profiles (id) on delete set null,
  verified_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (user_id, module_id)
);
create table exchange.teaching_evaluations (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references exchange.profiles (id) on delete cascade,
  module_id uuid references exchange.modules (id) on delete set null,
  evaluator_id uuid references exchange.profiles (id) on delete set null,
  scores jsonb not null,
  percent int not null check (percent between 0 and 100),
  notes text not null default '',
  created_at timestamptz not null default now()
);
create table exchange.availability_windows (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  purpose exchange.availability_purpose not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  check (ends_at > starts_at and ends_at - starts_at <= interval '16 hours'),
  constraint no_overlapping_windows exclude using gist
    (user_id with =, purpose with =, tstzrange(starts_at, ends_at) with &&)
);

-- ---------- custom learning requests ----------
create table exchange.custom_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  org_id uuid not null references exchange.organizations (id) on delete cascade,
  skill text not null check (length(skill) between 3 and 200),
  software text not null check (length(software) between 2 and 200),
  level exchange.skill_level not null,
  process text not null check (length(process) between 10 and 1500),
  outcome text not null check (length(outcome) between 10 and 1500),
  status exchange.request_status not null default 'submitted',
  instructor_id uuid references exchange.profiles (id) on delete set null,
  credits int check (credits between 1 and 32),
  review_note text not null default '',
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create table exchange.module_suggestions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange.organizations (id) on delete cascade,
  requested_by uuid references exchange.profiles (id) on delete set null,
  title text not null check (length(title) between 3 and 160),
  reason text not null default '' check (length(reason) <= 1500),
  status text not null default 'open' check (status in ('open', 'planned', 'declined', 'delivered')),
  created_at timestamptz not null default now()
);

-- ---------- sessions ----------
create table exchange.bookings (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange.organizations (id),
  learner_id uuid not null references exchange.profiles (id),
  instructor_id uuid not null references exchange.profiles (id),
  module_id uuid references exchange.modules (id),
  version_id uuid references exchange.module_versions (id),
  custom_request_id uuid references exchange.custom_requests (id),
  title text not null,
  software text not null check (length(software) between 2 and 120),
  level exchange.skill_level not null,
  objective text not null check (length(objective) <= 1000),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  credits int not null check (credits > 0),
  status exchange.booking_status not null default 'requested',
  needs_resolution boolean not null default false,
  meeting_url text check (meeting_url ~ '^https://[^\s]+$' and length(meeting_url) <= 500),
  proposed_start timestamptz,
  proposed_by uuid references exchange.profiles (id),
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
create index on exchange.bookings (org_id, status);
create index on exchange.bookings (starts_at);
create table exchange.booking_events (
  id bigint generated always as identity primary key,
  booking_id uuid not null references exchange.bookings (id) on delete cascade,
  actor_id uuid references exchange.profiles (id) on delete set null,
  event text not null,
  detail text not null default '',
  created_at timestamptz not null default now()
);
create index on exchange.booking_events (booking_id);
create table exchange.data_rule_acknowledgments (
  id bigint generated always as identity primary key,
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  booking_id uuid references exchange.bookings (id) on delete cascade,
  mentorship_id uuid,
  version text not null,
  created_at timestamptz not null default now()
);
create table exchange.assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  assessment_id uuid not null references exchange.assessments (id) on delete cascade,
  booking_id uuid references exchange.bookings (id) on delete cascade,
  answers jsonb not null,
  score int not null, max_score int not null, percent int not null, passed boolean not null,
  created_at timestamptz not null default now()
);
create index on exchange.assessment_attempts (user_id, assessment_id);
-- The part of the practical test a person marks: the learner's own prompt, draft and template.
-- Only the score is stored, never the learner's work.
create table exchange.practical_reviews (
  booking_id uuid primary key references exchange.bookings (id) on delete cascade,
  reviewer_id uuid references exchange.profiles (id) on delete set null,
  score int not null, max_score int not null check (max_score > 0), passed boolean not null,
  note text not null default '' check (length(note) <= 1000),
  created_at timestamptz not null default now(),
  check (score between 0 and max_score)
);
create table exchange.session_reviews (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references exchange.bookings (id) on delete cascade,
  author_id uuid not null references exchange.profiles (id) on delete cascade,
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
create table exchange.credit_packages (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  price_cents int not null check (price_cents >= 0),
  credits int not null check (credits > 0),
  active boolean not null default true,
  sort int not null default 0
);
create table exchange.credit_purchases (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references exchange.organizations (id),
  package_id uuid references exchange.credit_packages (id),
  package_name text not null,
  credits int not null check (credits > 0),
  amount_cents int not null check (amount_cents >= 0),
  status exchange.purchase_status not null default 'requested',
  invoice_number text unique,
  requested_by uuid references exchange.profiles (id) on delete set null,
  allocated_at timestamptz,
  paid_at timestamptz,
  note text not null default '',
  created_at timestamptz not null default now()
);
create table exchange.credit_accounts (
  org_id uuid primary key references exchange.organizations (id) on delete cascade,
  available int not null default 0 check (available >= 0),
  reserved int not null default 0 check (reserved >= 0),
  redeemed int not null default 0 check (redeemed >= 0),
  purchased int not null default 0 check (purchased >= 0)
);
create table exchange.credit_ledger (
  id bigint generated always as identity primary key,
  org_id uuid not null references exchange.organizations (id),
  kind exchange.ledger_kind not null,
  amount int not null check (amount <> 0),
  booking_id uuid references exchange.bookings (id),
  purchase_id uuid references exchange.credit_purchases (id),
  idempotency_key text not null unique,
  note text not null default '',
  created_by uuid references exchange.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check (kind = 'adjustment' or amount > 0)
);
create index on exchange.credit_ledger (org_id, id);
create index on exchange.credit_ledger (booking_id);

-- The balance row is only ever moved by a ledger entry, and the ledger is append-only.
create function exchange_app.ledger_apply() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into exchange.credit_accounts (org_id) values (new.org_id) on conflict do nothing;
  perform 1 from exchange.credit_accounts where org_id = new.org_id for update;
  update exchange.credit_accounts set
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
create trigger ledger_apply after insert on exchange.credit_ledger for each row execute function exchange_app.ledger_apply();
create function exchange_app.refuse_change() returns trigger language plpgsql set search_path = '' as $$
begin raise exception 'This record is append-only.'; end $$;
create trigger ledger_append_only before update or delete on exchange.credit_ledger
  for each row execute function exchange_app.refuse_change();

-- ---------- instructor pay ----------
create table exchange.compensation_entries (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references exchange.profiles (id),
  booking_id uuid references exchange.bookings (id),
  kind exchange.pay_kind not null,
  minutes int not null,
  rate_cents int not null check (rate_cents >= 0),
  amount_cents int not null,
  status exchange.pay_status not null default 'estimated',
  note text not null default '' check (length(note) <= 500),
  payment_reference text,
  approved_by uuid references exchange.profiles (id) on delete set null,
  approved_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  check (kind = 'adjustment' or (minutes >= 0 and amount_cents >= 0))
);
create unique index one_teaching_entry_per_booking on exchange.compensation_entries (booking_id) where kind = 'teaching';
create index on exchange.compensation_entries (instructor_id);

-- ---------- mentorship ----------
create table exchange.mentorship_requests (
  id uuid primary key default gen_random_uuid(),
  mentee_id uuid not null references exchange.profiles (id),
  mentor_id uuid not null references exchange.profiles (id),
  topic text not null check (length(topic) between 3 and 160),
  message text not null default '' check (length(message) <= 1000),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status exchange.mentorship_status not null default 'requested',
  meeting_url text check (meeting_url ~ '^https://[^\s]+$' and length(meeting_url) <= 500),
  response_note text not null default '' check (length(response_note) <= 1000),
  mentee_rating int check (mentee_rating between 1 and 5),
  created_at timestamptz not null default now(),
  check (mentee_id <> mentor_id),
  constraint mentor_not_double_booked exclude using gist
    (mentor_id with =, tstzrange(starts_at, ends_at) with &&) where (status in ('requested', 'accepted'))
);
alter table exchange.data_rule_acknowledgments add foreign key (mentorship_id)
  references exchange.mentorship_requests (id) on delete cascade;

-- ---------- trust, operations ----------
create table exchange.incident_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid references exchange.profiles (id) on delete set null,
  subject_id uuid references exchange.profiles (id) on delete set null,
  booking_id uuid references exchange.bookings (id) on delete set null,
  mentorship_id uuid references exchange.mentorship_requests (id) on delete set null,
  kind text not null check (kind in ('data_disclosure', 'conduct', 'technical', 'other')),
  description text not null check (length(description) between 10 and 2000),
  session_stopped boolean not null default false,
  status exchange.incident_status not null default 'open',
  resolution text not null default '',
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create table exchange.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references exchange.profiles (id) on delete cascade,
  title text not null,
  body text not null default '',
  link text not null default '',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index on exchange.notifications (user_id, id desc);
create table exchange.demo_requests (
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
create table exchange.delivery_expenses (
  id uuid primary key default gen_random_uuid(),
  incurred_on date not null,
  category text not null check (length(category) between 2 and 80),
  amount_cents int not null check (amount_cents > 0),
  note text not null default '' check (length(note) <= 500),
  created_at timestamptz not null default now()
);
create table exchange.audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references exchange.profiles (id) on delete set null,
  action text not null,
  entity text not null,
  entity_id text,
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create trigger audit_append_only before delete on exchange.audit_log for each row execute function exchange_app.refuse_change();
