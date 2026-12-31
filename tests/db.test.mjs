import test, { before, describe } from "node:test";
import assert from "node:assert/strict";
import {
  application,
  LIMITS,
  NOTE,
  PROBLEM,
  world,
  person,
  refuses,
  hours,
  balance,
  past,
  sql,
  anon,
} from "./helpers.mjs";

let w;
before(async () => {
  w = await world();
});
const status = (id) => sql(`select status from bookings where id='${id}'`);
const pay = (id) =>
  sql(
    `select status||':'||amount_cents from compensation_entries where booking_id='${id}' and kind='teaching'`,
  );

describe("accounts and roles", () => {
  test("sign-in works and wrong passwords are refused", async () => {
    assert.ok(
      !(await anon().auth.signInWithPassword({ email: w.ann.email, password: "Local-test-9431" }))
        .error,
    );
    assert.ok(
      (await anon().auth.signInWithPassword({ email: w.ann.email, password: "wrong" })).error,
    );
  });
  test("nobody can make themselves an administrator, change kind, or unsuspend", async () => {
    assert.ok((await w.ann.c.from("platform_admins").insert({ user_id: w.ann.id })).error);
    assert.ok((await w.ann.c.from("profiles").update({ kind: "eic" }).eq("id", w.ann.id)).error);
    assert.ok(
      (await w.ann.c.from("profiles").update({ status: "active" }).eq("id", w.ann.id)).error,
    );
    const sneaky = await person("Sneaky", "admin");
    assert.equal((await sneaky.rpc("whoami")).is_admin, false);
  });
  test("every administrator function refuses members", async () => {
    const fns = sql(
      "select proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where nspname='exchange' and proname like 'admin\\_%' or proname='founder_metrics'",
    ).split("\n");
    assert.ok(fns.length >= 20);
    for (const f of fns) {
      const src = sql(`select prosrc from pg_proc where proname='${f}'`);
      assert.match(src, /app\.need_admin\(\)/, f);
    }
    await refuses(
      w.ann.rpc("admin_adjust_credits", {
        p_org: w.org,
        p_amount: 5,
        p_note: "free credits",
        p_key: "x",
      }),
      /administrator/,
    );
    await refuses(
      w.boss.rpc("founder_metrics", { p_from: hours(-1), p_to: hours(1) }),
      /administrator/,
    );
  });
  test("signed-out visitors see only the catalog and packages", async () => {
    const a = anon();
    assert.equal((await a.from("modules").select("title")).data.length, 2);
    for (const t of [
      "profiles",
      "bookings",
      "organizations",
      "credit_ledger",
      "demo_requests",
      "assessment_keys",
      "platform_settings",
      "audit_log",
    ])
      assert.ok((await a.from(t).select("*")).error, t);
    assert.ok((await a.rpc("whoami")).error);
    assert.ok((await a.rpc("admin_people")).error);
  });
  test("row-level security is on for every table", () => {
    assert.equal(
      sql(
        "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where nspname='public' and relkind='r' and not relrowsecurity",
      ),
      "0",
    );
  });
  test("suspended accounts can do nothing", async () => {
    const p = await person("Sue", "eic");
    await w.founder.rpc("admin_set_account_status", {
      p_user: p.id,
      p_status: "suspended",
      p_reason: "test",
    });
    await refuses(p.rpc("mentor_directory"), /suspended/);
  });
});

describe("company isolation", () => {
  test("another company sees nothing", async () => {
    const other = await person("Other", "professional");
    const org2 = await other.rpc("create_organization", {
      p_name: "Rival",
      p_industry: "",
      p_software: [],
    });
    for (const t of [
      "organizations",
      "organization_members",
      "credit_accounts",
      "credit_ledger",
      "credit_purchases",
      "organization_invites",
    ]) {
      const { data } = await other.c.from(t).select("*");
      assert.ok(
        data.every((r) => (r.org_id ?? r.id) === org2),
        t,
      );
    }
    await refuses(
      other.rpc("org_report", { p_org: w.org, p_from: hours(-99), p_to: hours(99) }),
      /administrator/,
    );
    await refuses(other.rpc("org_people", { p_org: w.org }), /administrator/);
    await refuses(other.rpc("invite_member", { p_org: w.org, p_email: "a@b.co" }), /administrator/);
    await refuses(
      other.rpc("invite_member", { p_org: org2, p_email: "a@b.co" }),
      /approve your company/,
    );
  });
  test("employees cannot see the ledger, and invitations are tied to an email", async () => {
    assert.equal((await w.ann.c.from("credit_ledger").select("*")).data.length, 0);
    const token = await w.boss.rpc("invite_member", { p_org: w.org, p_email: "someone@else.test" });
    const p = await person("Wrong", "professional");
    await refuses(p.rpc("accept_invite", { p_token: token }), /different email/);
  });
  test("company administrators get totals, not session notes, and small groups stay hidden", async () => {
    const id = await w.book(w.ann, hours(49));
    assert.equal((await w.boss.c.from("bookings").select("*")).data.length, 0);
    const r = await w.boss.rpc("org_report", {
      p_org: w.org,
      p_from: hours(-999),
      p_to: hours(999),
    });
    assert.equal(r.satisfaction, null);
    await w.ann.rpc("cancel_booking", { p_booking: id, p_reason: "" });
  });
});

describe("credits and bookings", () => {
  test("members cannot write balances, ledger, bookings or pay directly", async () => {
    for (const [t, row] of [
      ["credit_ledger", { org_id: w.org, kind: "purchase", amount: 100, idempotency_key: "h" }],
      ["credit_accounts", { org_id: w.org, available: 999 }],
      [
        "compensation_entries",
        { instructor_id: w.tess.id, kind: "teaching", minutes: 60, rate_cents: 1, amount_cents: 1 },
      ],
      ["bookings", {}],
      ["instructor_qualifications", { user_id: w.sam.id }],
    ])
      assert.ok((await w.boss.c.from(t).insert(row)).error, t);
    assert.ok(
      (await w.boss.c.from("credit_accounts").update({ available: 999 }).eq("org_id", w.org)).error,
    );
  });
  test("a purchase is only added once", async () => {
    await refuses(
      w.founder.rpc("admin_update_purchase", { p_purchase: w.purchase, p_action: "allocate" }),
      /already added/,
    );
    assert.equal(balance(w.org).available, 20);
  });
  test("booking holds credits, completing spends them and records $20 for an hour", async () => {
    const at = hours(50),
      before = balance(w.org),
      id = await w.book(w.ann, at);
    assert.deepEqual(balance(w.org), {
      ...before,
      available: before.available - 2,
      reserved: before.reserved + 2,
    });
    await refuses(
      w.bob.rpc("respond_booking", {
        p_booking: id,
        p_accept: true,
        p_acknowledged: true,
        p_meeting_url: null,
        p_note: "",
      }),
      /no longer/,
    );
    await refuses(
      w.tess.rpc("respond_booking", {
        p_booking: id,
        p_accept: true,
        p_acknowledged: false,
        p_meeting_url: null,
        p_note: "",
      }),
      /data-sharing/,
    );
    await w.accept(id);
    assert.equal(pay(id), "estimated:2000");
    await refuses(
      w.founder.rpc("admin_update_pay", {
        p_ids: [sql(`select id from compensation_entries where booking_id='${id}'`)],
        p_action: "approve",
      }),
      /Nothing to update/,
    );
    await refuses(
      w.tess.rpc("report_session", { p_booking: id, p_outcome: "delivered", p_note: "" }),
      /10 minutes/,
    );
    past(id);
    await w.tess.rpc("save_solution_note", { p_booking: id, p_note: NOTE });
    await w.tess.rpc("report_session", { p_booking: id, p_outcome: "delivered", p_note: "" });
    await w.ann.rpc("submit_review", {
      p_booking: id,
      p_rating: 5,
      p_before: 2,
      p_after: 4,
      p_minutes_saved: 30,
      p_feedback: "Clear and patient.",
      p_solved: "yes",
      p_can_repeat: "yes",
    });
    assert.equal(status(id), "completed");
    assert.equal(balance(w.org).redeemed, before.redeemed + 2);
    await refuses(
      w.ann.rpc("submit_review", {
        p_booking: id,
        p_rating: 5,
        p_before: 2,
        p_after: 4,
        p_minutes_saved: 30,
        p_feedback: "",
        p_solved: "yes",
        p_can_repeat: "yes",
      }),
      /already reviewed/,
    );
    const e = sql(`select id from compensation_entries where booking_id='${id}'`);
    await w.founder.rpc("admin_update_pay", { p_ids: [e], p_action: "approve" });
    await w.founder.rpc("admin_update_pay", { p_ids: [e], p_action: "pay", p_reference: "CHK-1" });
    assert.equal(pay(id), "paid:2000");
    // reversing a paid session refunds the company and records a correction, never edits what was paid
    await w.ann.rpc("dispute_session", { p_booking: id, p_reason: "Only half was delivered." });
    await w.founder.rpc("admin_resolve_session", {
      p_booking: id,
      p_status: "incomplete",
      p_credits: 1,
      p_pay_minutes: 30,
      p_note: "Half delivered",
    });
    assert.equal(balance(w.org).redeemed, before.redeemed + 1);
    assert.equal(
      sql(
        `select amount_cents from compensation_entries where booking_id='${id}' and kind='adjustment'`,
      ),
      "-1000",
    );
    await w.founder.rpc("admin_resolve_session", {
      p_booking: id,
      p_status: "completed",
      p_credits: 2,
      p_pay_minutes: 60,
      p_note: "Second look",
    });
    assert.equal(balance(w.org).redeemed, before.redeemed + 2);
    assert.equal(
      sql(
        `select sum(amount_cents) from compensation_entries where booking_id='${id}' and status<>'void'`,
      ),
      "2000",
    );
  });
  test("digital limits: only the company sets them, all are answered, and a problem keeps its copy", async () => {
    const set = (who, limits, software = ["Claude"]) =>
      who.rpc("set_digital_limits", { p_org: w.org, p_software: software, p_limits: limits });
    await refuses(set(w.ann, LIMITS), /administrator/);
    await refuses(set(w.tess, LIMITS), /administrator/);
    await refuses(set(w.boss, { ...LIMITS, ai: " " }), /Answer every question/);
    await refuses(set(w.boss, LIMITS, []), /at least one program/);
    await refuses(w.book(w.ann, hours(53), { p_limits_confirmed: false }), /confirm your company/);
    await refuses(w.book(w.ann, hours(53), { p_software: "Banned tool" }), /your company allows/);
    await refuses(
      w.book(w.ann, hours(53), { p_problem: { slow: "Slow", today: "By hand" } }),
      /good result looks like/,
    );
    const id = await w.book(w.ann, hours(53), { p_extra_limit: "Nothing about the audit" });
    await set(w.boss, { ...LIMITS, scripts: "No" });
    const seen = (await w.tess.c.from("bookings").select("objective,problem,limits").eq("id", id))
      .data[0];
    assert.equal(seen.objective, PROBLEM.slow);
    assert.equal(seen.problem.result, PROBLEM.result);
    assert.deepEqual(seen.limits.programs, ["Claude"]);
    assert.equal(seen.limits.scripts, "Only with approval");
    assert.equal(seen.limits.extra, "Nothing about the audit");
    assert.equal((await w.ann.rpc("whoami")).org.limits.scripts, "No");
    await w.ann.rpc("cancel_booking", { p_booking: id, p_reason: "" });
  });
  test("a problem closes with a note and two answers, and leaves with the person's words", async () => {
    const id = await w.book(w.ann, hours(55));
    const note = (who, n = NOTE) => who.rpc("save_solution_note", { p_booking: id, p_note: n });
    await refuses(note(w.tess), /can't be changed/);
    await w.accept(id);
    past(id, 300);
    const deliver = () =>
      w.tess.rpc("report_session", { p_booking: id, p_outcome: "delivered", p_note: "" });
    await refuses(deliver(), /solution note first/);
    await refuses(note(w.ann), /can't be changed/);
    await refuses(note(w.tess, { ...NOTE, watch: "" }), /every part/);
    await note(w.tess);
    await deliver();
    const read = async (who) =>
      (await who.c.from("solution_notes").select("note").eq("booking_id", id)).data;
    assert.equal((await read(w.ann))[0].note.used, NOTE.used);
    assert.equal((await read(w.bob)).length, 0);
    assert.equal((await read(w.boss)).length, 0);
    assert.ok(
      (await w.ann.c.from("solution_notes").update({ note: {} }).eq("booking_id", id)).error,
    );
    const close = (solved, again) =>
      w.ann.rpc("submit_review", {
        p_booking: id,
        p_rating: 4,
        p_before: null,
        p_after: null,
        p_minutes_saved: null,
        p_feedback: "",
        p_solved: solved,
        p_can_repeat: again,
      });
    await refuses(close(null, "yes"), /whether the problem is solved/);
    await refuses(close("maybe", "yes"), /whether the problem is solved/);
    await close("partly", "no");
    assert.equal(status(id), "completed");
    sql(`update bookings set objective='' where id='${id}'`);
    assert.equal(sql(`select problem::text||limits::text from bookings where id='${id}'`), "{}{}");
    assert.equal(sql(`select count(*) from solution_notes where booking_id='${id}'`), "0");
  });
  test("the same click sent twice makes one booking", async () => {
    const key = crypto.randomUUID(),
      at = hours(73);
    const [a, b] = await Promise.allSettled([
      w.book(w.ann, at, { p_client_key: key }),
      w.book(w.ann, at, { p_client_key: key }),
    ]);
    const c = await w.book(w.ann, at, { p_client_key: key });
    assert.ok([a, b].some((x) => x.value === c));
    assert.equal(sql(`select count(*) from bookings where client_key='${key}'`), "1");
    await w.ann.rpc("cancel_booking", { p_booking: c, p_reason: "" });
  });
  test("two people racing for one time: exactly one wins", async () => {
    const at = hours(98),
      r = await Promise.allSettled([
        w.book(w.ann, at),
        w.book(w.bob, at),
        w.book(w.ann, at),
        w.book(w.bob, at),
      ]);
    assert.equal(r.filter((x) => x.status === "fulfilled").length, 1);
    await refuses(w.book(w.bob, new Date(Date.parse(at) + 18e5).toISOString()), /booked|open/);
    const ok = r.find((x) => x.value).value;
    await (
      sql(`select learner_id from bookings where id='${ok}'`) === w.ann.id ? w.ann : w.bob
    ).rpc("cancel_booking", { p_booking: ok, p_reason: "" });
  });
  test("racing for the last credits cannot overspend", async () => {
    const b = balance(w.org);
    await w.founder.rpc("admin_adjust_credits", {
      p_org: w.org,
      p_amount: 2 - b.available,
      p_note: "leave two credits",
      p_key: "drain",
    });
    const r = await Promise.allSettled([
      w.book(w.ann, hours(121)),
      w.book(w.bob, hours(123)),
      w.book(w.ann, hours(125)),
    ]);
    assert.equal(r.filter((x) => x.status === "fulfilled").length, 1);
    assert.match(r.find((x) => x.reason).reason.message, /Not enough credits/);
    assert.equal(balance(w.org).available, 0);
    await refuses(
      w.founder.rpc("admin_adjust_credits", {
        p_org: w.org,
        p_amount: -1,
        p_note: "below zero",
        p_key: "neg",
      }),
      /Not enough credits/,
    );
    await w.founder.rpc("admin_adjust_credits", {
      p_org: w.org,
      p_amount: 20,
      p_note: "top up for tests",
      p_key: "topup",
    });
    await w.founder.rpc("admin_adjust_credits", {
      p_org: w.org,
      p_amount: 20,
      p_note: "top up for tests",
      p_key: "topup",
    });
    assert.equal(balance(w.org).available, 20);
    const id = r.find((x) => x.value).value;
    await w.founder.rpc("cancel_booking", { p_booking: id, p_reason: "test" });
  });
  test("the ledger always adds up to the balance and cannot be edited", () => {
    assert.equal(
      sql(
        `select count(*) from credit_accounts a where available <> coalesce((select sum(case kind when 'purchase' then amount when 'adjustment' then amount when 'release' then amount when 'refund' then amount when 'reserve' then -amount else 0 end) from credit_ledger l where l.org_id=a.org_id),0)`,
      ),
      "0",
    );
    assert.throws(() => sql("update credit_ledger set amount=1"), /append-only/);
    assert.throws(() => sql("delete from credit_ledger"), /append-only/);
  });
  test("cancelling: free early, half late, never by a stranger", async () => {
    const b0 = balance(w.org),
      early = await w.book(w.ann, hours(146));
    await w.accept(early);
    await refuses(w.bob.rpc("cancel_booking", { p_booking: early, p_reason: "" }), /can no longer/);
    assert.equal(await w.ann.rpc("cancel_booking", { p_booking: early, p_reason: "" }), 0);
    assert.deepEqual(balance(w.org), b0);
    assert.equal(pay(early), "void:0");
    const late = await w.book(w.ann, hours(148));
    await w.accept(late);
    sql(
      `update bookings set starts_at=now()+interval '3 hours', ends_at=now()+interval '4 hours' where id='${late}'`,
    );
    assert.equal(await w.ann.rpc("cancel_booking", { p_booking: late, p_reason: "" }), 1);
    assert.deepEqual(balance(w.org), {
      ...b0,
      available: b0.available - 1,
      redeemed: b0.redeemed + 1,
    });
    assert.equal(pay(late), "estimated:1000");
    const theirs = await w.book(w.ann, hours(150));
    await w.accept(theirs);
    sql(
      `update bookings set starts_at=now()+interval '3 hours', ends_at=now()+interval '4 hours' where id='${theirs}'`,
    );
    assert.equal(await w.tess.rpc("cancel_booking", { p_booking: theirs, p_reason: "ill" }), 0);
  });
  test("rescheduling needs the other person", async () => {
    const id = await w.book(w.ann, hours(51));
    await w.accept(id);
    await w.ann.rpc("propose_reschedule", { p_booking: id, p_start: hours(53) });
    await refuses(
      w.ann.rpc("respond_reschedule", { p_booking: id, p_accept: true }),
      /other person/,
    );
    await w.tess.rpc("respond_reschedule", { p_booking: id, p_accept: true });
    assert.equal(
      new Date(sql(`select starts_at from bookings where id='${id}'`)).toISOString(),
      hours(53),
    );
    await refuses(
      w.ann.rpc("propose_reschedule", { p_booking: id, p_start: hours(24 * 20) }),
      /not available/,
    );
    await w.ann.rpc("cancel_booking", { p_booking: id, p_reason: "" });
  });
  test("no-shows, stopped sessions and expiry settle correctly", async () => {
    const b0 = balance(w.org),
      a = await w.book(w.ann, hours(50));
    await w.accept(a);
    past(a);
    await refuses(
      w.ann.rpc("report_session", { p_booking: a, p_outcome: "no_show_learner", p_note: "" }),
      /cannot record/,
    );
    await w.tess.rpc("report_session", { p_booking: a, p_outcome: "no_show_learner", p_note: "" });
    assert.equal(balance(w.org).redeemed, b0.redeemed + 2);
    const c = await w.book(w.ann, hours(74));
    await w.accept(c);
    past(c, 5);
    await w.tess.rpc("stop_session", {
      p_booking: c,
      p_kind: "data_disclosure",
      p_description: "A real customer name was mentioned.",
    });
    assert.equal(status(c), "incomplete");
    assert.equal(balance(w.org).reserved, b0.reserved + 2);
    await w.founder.rpc("admin_resolve_session", {
      p_booking: c,
      p_status: "incomplete",
      p_credits: 0,
      p_pay_minutes: 20,
      p_note: "Released credits",
    });
    assert.equal(balance(w.org).reserved, b0.reserved);
    const d = await w.book(w.ann, hours(75));
    past(d, 9);
    await w.bob.rpc("housekeeping");
    assert.equal(status(d), "expired");
    assert.equal(balance(w.org).reserved, b0.reserved);
    const e = await w.book(w.ann, hours(76));
    await w.accept(e);
    past(e, 100);
    await w.tess.rpc("save_solution_note", { p_booking: e, p_note: NOTE });
    await w.tess.rpc("report_session", { p_booking: e, p_outcome: "delivered", p_note: "" });
    sql(`update bookings set delivered_at=now()-interval '80 hours' where id='${e}'`);
    await w.bob.rpc("housekeeping");
    assert.equal(status(e), "completed");
  });
  test("booking rules: qualification, notice, company, personal limit, acknowledgment", async () => {
    await refuses(w.book(w.ann, hours(2)), /at least 12 hours/);
    await refuses(w.book(w.ann, hours(24 * 30)), /no longer open/);
    await refuses(w.book(w.ann, hours(52), { p_acknowledged: false }), /data-sharing/);
    await refuses(w.book(w.ann, hours(52), { p_instructor: w.sam.id }), /not qualified/);
    await refuses(w.book(w.sam, hours(52)), /company credits/);
    const m = sql(`select id from organization_members where user_id='${w.bob.id}'`);
    await w.boss.rpc("update_member", {
      p_member: m,
      p_role: "employee",
      p_active: true,
      p_limit: 1,
    });
    await refuses(w.book(w.bob, hours(52)), /set aside/);
    await refuses(
      w.bob.rpc("update_member", { p_member: m, p_role: "admin", p_active: true, p_limit: 99 }),
      /administrator/,
    );
    await refuses(
      w.boss.rpc("update_member", {
        p_member: sql(`select id from organization_members where user_id='${w.boss.id}'`),
        p_role: "employee",
        p_active: true,
        p_limit: null,
      }),
      /at least one/,
    );
  });
});

describe("instructors, curriculum and assessments", () => {
  test("only an administrator can qualify an instructor, after the test and a scored practice session", async () => {
    await w.founder.rpc("admin_import_curriculum", {
      p: {
        slug: "ai-workplace-productivity",
        version: "test-" + (Date.now() % 1e6),
        materials: [
          { kind: "script", title: "Script", audience: "instructor", body_md: "secret" },
          { kind: "exercise", title: "Exercise", audience: "learner", body_md: "do this" },
          {
            kind: "practice_file",
            title: "Test file",
            audience: "learner",
            after_session: true,
            body_md: "later",
            file_name: "t.txt",
            mime: "text/plain",
            content_base64: "aGk=",
          },
        ],
        assessments: [
          {
            kind: "qualification",
            title: "Q",
            pass_percent: 50,
            must_be_correct: [0],
            questions: [
              { prompt: "Safe?", type: "single", options: ["a", "b"], correct: [1] },
              { prompt: "Total?", type: "short", correct: ["1,250"] },
            ],
          },
          {
            kind: "post",
            title: "P",
            questions: [
              {
                prompt: "Pick two",
                type: "multi",
                options: ["a", "b", "c"],
                correct: [0, 2],
                explanation: "because",
              },
            ],
          },
        ],
      },
    });
    const s = w.sam,
      qid = sql(
        "select a.id from assessments a join module_versions v on v.id=a.version_id where v.is_current and a.kind='qualification'",
      );
    await refuses(
      s.rpc("submit_assessment", { p_assessment: qid, p_booking: null, p_answers: {} }),
      /not open/,
    );
    assert.equal((await s.c.from("module_materials").select("*")).data.length, 0);
    const apply = (change = {}) =>
      s.rpc("apply_to_teach", {
        p_motivation: "I would like to teach others.",
        p_experience: "I led a campus workshop.",
        ...application(w.module),
        ...change,
      });
    const [plan] = application(w.module).p_approaches,
      [project] = application(w.module).p_projects;
    await refuses(apply({ p_agreed: false }), /data-sharing rules/);
    await refuses(apply({ p_resume: "" }), /attach your resume/);
    await refuses(apply({ p_resume: btoa("<script>") }), /as a PDF/);
    await refuses(apply({ p_resume: "JVBERi" + "A".repeat(4e6) }), /too large/);
    await refuses(apply({ p_projects: [] }), /one and five projects/);
    await refuses(apply({ p_approaches: [] }), /at least one module/);
    await refuses(apply({ p_approaches: [{ ...plan, approach: "Short" }] }), /how you would teach/);
    await refuses(
      apply({ p_projects: [{ ...project, link: "javascript:alert(1)" }] }),
      /start with https/,
    );
    assert.equal(sql(`select count(*) from instructor_applications where user_id='${s.id}'`), "0");
    await apply();
    await refuses(apply(), /already with us/);
    await refuses(s.rpc("delete_resume"), /once LaunchPad has decided/);
    await refuses(s.rpc("save_showcase", { p_projects: [], p_approaches: [] }), /approves/);
    // An applicant's resume, projects and plan are private to them and LaunchPad.
    const seen = async (p) => [
      (await p.c.from("instructor_resumes").select("file_name").eq("user_id", s.id)).data.length,
      (await p.c.from("instructor_projects").select("title").eq("user_id", s.id)).data.length,
      (await p.c.from("teaching_approaches").select("title").eq("user_id", s.id)).data.length,
    ];
    assert.deepEqual(await seen(s), [1, 2, 1]);
    assert.deepEqual(await seen(w.founder), [1, 2, 1]);
    for (const p of [w.ann, w.boss, w.tess]) assert.deepEqual(await seen(p), [0, 0, 0]);
    assert.ok((await s.c.from("instructor_projects").delete().eq("user_id", s.id)).error);
    assert.ok(
      (await s.c.from("instructor_resumes").update({ file_name: "x" }).eq("user_id", s.id)).error,
    );
    await refuses(
      s.rpc("add_availability", {
        p_purpose: "teaching",
        p_windows: [{ start: hours(30), end: hours(31) }],
      }),
      /approves/,
    );
    await w.founder.rpc("admin_review_application", {
      p_application: sql(`select id from instructor_applications where user_id='${s.id}'`),
      p_approve: true,
      p_note: "",
    });
    const qs = (
      await s.c.from("assessment_questions").select("*").eq("assessment_id", qid).order("position")
    ).data;
    assert.equal(qs.length, 2);
    assert.equal((await s.c.from("assessment_keys").select("*")).data.length, 0);
    const miss = await s.rpc("submit_assessment", {
      p_assessment: qid,
      p_booking: null,
      p_answers: { [qs[0].id]: [0], [qs[1].id]: "1250" },
    });
    assert.deepEqual([miss.percent, miss.passed, miss.results], [50, false, null]);
    const q = () => sql(`select id from instructor_qualifications where user_id='${s.id}'`);
    await refuses(
      w.founder.rpc("admin_review_qualification", {
        p_qualification: q(),
        p_action: "qualify",
        p_scores: { clarity: 4 },
        p_note: "",
      }),
      /pass the qualification test/,
    );
    await refuses(
      s.rpc("submit_assessment", { p_assessment: qid, p_booking: null, p_answers: {} }),
      /7 days after/,
    );
    sql(
      `update assessment_attempts set created_at=now()-interval '8 days' where user_id='${s.id}'`,
    );
    assert.equal(
      (
        await s.rpc("submit_assessment", {
          p_assessment: qid,
          p_booking: null,
          p_answers: { [qs[0].id]: [1], [qs[1].id]: "$1,250.00" },
        })
      ).passed,
      true,
    );
    await refuses(w.book(w.ann, hours(52), { p_instructor: s.id }), /not qualified/);
    const lesson = (change = {}, action = "qualify", note = "Good") =>
      w.founder.rpc("admin_review_qualification", {
        p_qualification: q(),
        p_action: action,
        p_scores: {
          "Data rules": 3,
          Accuracy: 3,
          "Understanding the problem": 3,
          "Working within the limits": 3,
          "Solving it": 3,
          "Teaching how": 3,
          "Handing it over": 3,
          "Finding mistakes": true,
          ...change,
        },
        p_note: note,
      });
    await refuses(lesson({ "Solving it": null }), /every part/);
    await refuses(lesson({ "Solving it": 9 }), /every part/);
    await refuses(lesson({ "Data rules": 2, Accuracy: 4 }), /at least 3/);
    await refuses(lesson({ "Solving it": 1, Accuracy: 4, "Teaching how": 4 }), /score of 1/);
    await refuses(lesson({ "Solving it": 2 }), /average of at least 3/);
    await refuses(lesson({ "Solving it": 2 }, "retry", ""), /what to work on/);
    await lesson({ "Solving it": 2 }, "retry", "Agree what solved means first.");
    assert.equal(
      sql(`select status||':'||rubric_score from instructor_qualifications where id='${q()}'`),
      "pending_review:71",
    );
    await refuses(lesson(), /last 7 days/);
    sql(
      `update teaching_evaluations set created_at=now()-interval '8 days' where instructor_id='${s.id}'`,
    );
    // A module version can bring its own standard, with fewer lines and exercises.
    const version = `(select version_id from instructor_qualifications where id='${q()}')`;
    const kept = sql(`select lesson_standard from module_versions where id=${version}`);
    sql(
      `update module_versions set lesson_standard='{"scores":["Data rules","Their own work"],"exercises":["Finding mistakes"]}' where id=${version}`,
    );
    await refuses(lesson(), /every part/);
    await refuses(
      lesson({ "Their own work": 3, "Finding mistakes": false }),
      /every written exercise/,
    );
    await refuses(lesson({ "Data rules": 2, "Their own work": 4 }), /Data rules needs/);
    sql(`update module_versions set lesson_standard='${kept}' where id=${version}`);
    await lesson();
    const card = async () =>
      (await w.ann.rpc("module_instructors", { p_module: w.module })).find(
        (i) => i.user_id === s.id,
      );
    assert.equal((await card()).skill, "How I tidy messy notes");
    assert.equal((await card()).projects, undefined);
    // Once they can be booked, the skill they teach is visible. Resume and projects stay with LaunchPad.
    assert.deepEqual(await seen(w.ann), [0, 0, 1]);
    await s.rpc("save_showcase", {
      p_projects: [project],
      p_approaches: [{ ...plan, title: "A better name" }],
    });
    assert.equal((await card()).skill, "A better name");
    await s.rpc("delete_resume");
    assert.deepEqual(await seen(w.founder), [0, 1, 1]);
    const decide = (yes) =>
      w.founder.rpc("admin_review_application", {
        p_application: sql(`select id from instructor_applications where user_id='${s.id}'`),
        p_approve: yes,
        p_note: "",
      });
    await decide(false);
    assert.equal(await card(), undefined);
    assert.deepEqual(await seen(w.ann), [0, 0, 0]);
    await decide(true);
  });
  test("learners see learner material with a session, test material only afterwards, and are not made to take a test", async () => {
    const id = await w.book(w.bob.id ? w.ann : w.ann, hours(54));
    const titles = async () =>
      (
        await w.ann.c
          .from("module_materials")
          .select("title,version_id,module_versions!inner(is_current)")
          .eq("module_versions.is_current", true)
      ).data
        .map((m) => m.title)
        .sort();
    await w.accept(id);
    assert.ok(!(await titles()).includes("Script"));
    past(id, 200);
    await w.tess.rpc("save_solution_note", { p_booking: id, p_note: NOTE });
    await w.tess.rpc("report_session", { p_booking: id, p_outcome: "delivered", p_note: "" });
    assert.deepEqual(await titles(), ["Exercise", "Test file"]);
    const review = () =>
      w.ann.rpc("submit_review", {
        p_booking: id,
        p_rating: 4,
        p_before: 1,
        p_after: 4,
        p_minutes_saved: 10,
        p_feedback: "",
        p_solved: "yes",
        p_can_repeat: "yes",
      });
    const aid = sql(
        `select a.id from assessments a join bookings b on b.version_id=a.version_id where b.id='${id}' and a.kind='post'`,
      ),
      qq = sql(`select id from assessment_questions where assessment_id='${aid}'`);
    const r = await w.ann.rpc("submit_assessment", {
      p_assessment: aid,
      p_booking: id,
      p_answers: { [qq]: [2, 0] },
    });
    assert.equal(r.passed, true);
    assert.equal(r.results[0].explanation, "because");
    await refuses(
      w.bob.rpc("submit_assessment", { p_assessment: aid, p_booking: id, p_answers: {} }),
      /not open/,
    );
    await review();
    await w.tess.rpc("record_practical_score", {
      p_booking: id,
      p_score: 17,
      p_max: 20,
      p_passed: true,
      p_note: "",
    });
    await refuses(
      w.tess.rpc("record_practical_score", {
        p_booking: id,
        p_score: 21,
        p_max: 20,
        p_passed: true,
        p_note: "",
      }),
      /between 0/,
    );
    assert.equal((await w.ann.c.from("practical_reviews").select("score")).data[0].score, 17);
  });
});

describe("custom requests and mentorship", () => {
  test("custom request: submit, approve, match, book", async () => {
    const args = {
      p_skill: "Pivot tables",
      p_software: "Excel",
      p_level: "beginner",
      p_process: "Summarising a weekly list by team",
      p_outcome: "Build the summary on my own",
    };
    await refuses(
      w.ann.rpc("submit_custom_request", { ...args, p_no_confidential: false }),
      /confidential/,
    );
    const id = await w.ann.rpc("submit_custom_request", { ...args, p_no_confidential: true });
    await w.founder.rpc("admin_review_custom_request", {
      p_request: id,
      p_approve: true,
      p_instructor: w.tess.id,
      p_credits: 1,
      p_note: "",
    });
    await refuses(
      w.bob.rpc("create_booking", {
        p_module: null,
        p_custom_request: id,
        p_instructor: w.tess.id,
        p_start: hours(56),
        p_software: "Claude",
        p_level: "beginner",
        p_problem: PROBLEM,
        p_extra_limit: "",
        p_limits_confirmed: true,
        p_acknowledged: true,
        p_client_key: "zz",
      }),
      /not ready/,
    );
    const b = await w.book(w.ann, hours(56), { p_module: null, p_custom_request: id });
    assert.equal(
      sql(
        `select credits||':'||extract(epoch from ends_at-starts_at)/60 from bookings where id='${b}'`,
      ).replace(/\.0+$/, ""),
      "1:30",
    );
    await w.ann.rpc("cancel_booking", { p_booking: b, p_reason: "" });
    assert.equal(sql(`select status from custom_requests where id='${id}'`), "approved");
  });
  test("career conversations are voluntary, independent and blockable", async () => {
    const m = w.boss,
      ask = (at) =>
        w.sam.rpc("request_conversation", {
          p_mentor: m.id,
          p_topic: "Moving into R&D",
          p_message: "",
          p_start: at,
          p_acknowledged: true,
        });
    await refuses(ask(hours(60)), /not taking/);
    await m.rpc("set_mentoring", { p_enabled: true, p_topics: ["Careers"] });
    await m.rpc("add_availability", {
      p_purpose: "mentoring",
      p_windows: [{ start: hours(60), end: hours(62) }],
    });
    assert.ok((await w.sam.rpc("mentor_directory")).some((x) => x.user_id === m.id));
    const id = await ask(hours(60));
    await refuses(ask(hours(60)), /no longer open|just taken/);
    await refuses(
      w.sam.rpc("update_conversation", { p_request: id, p_action: "accept" }),
      /not possible/,
    );
    await refuses(
      m.rpc("update_conversation", {
        p_request: id,
        p_action: "accept",
        p_meeting_url: "javascript:alert(1)",
      }),
      /https/,
    );
    await m.rpc("update_conversation", {
      p_request: id,
      p_action: "accept",
      p_meeting_url: "https://meet.example.com/x",
    });
    assert.equal((await w.ann.c.from("mentorship_requests").select("*")).data.length, 0);
    await m.c.from("user_blocks").insert({ blocker_id: m.id, blocked_id: w.sam.id });
    assert.ok(!(await w.sam.rpc("mentor_directory")).some((x) => x.user_id === m.id));
    await refuses(ask(hours(61)), /not taking/);
    await m.rpc("set_mentoring", { p_enabled: false, p_topics: [] });
    assert.equal((await w.tess.rpc("mentor_directory")).length, 0);
  });
});

describe("founder tools", () => {
  test("reports run, unused credits are not earned, and actions are audited", async () => {
    const m = await w.founder.rpc("founder_metrics", { p_from: hours(-9999), p_to: hours(9999) });
    assert.equal(m.cash_collected_cents, 0); // invoiced, not yet paid
    assert.ok(m.unearned_cents > 0 && m.earned_cents === m.credits_redeemed * 2500);
    assert.equal(
      m.contribution_cents,
      m.earned_cents - m.compensation_cents - m.expenses_cents - m.admin_cost_cents,
    );
    await w.founder.rpc("admin_save_settings", { p: { instructor_rate_cents: 2100 } });
    await w.founder.rpc("admin_save_settings", { p: { instructor_rate_cents: 2000 } });
    await refuses(
      w.founder.rpc("admin_save_settings", { p: { late_cancel_charge_pct: 400 } }),
      /allowed range/,
    );
    await w.founder.rpc("admin_save_package", {
      p_id: null,
      p_name: "Temp" + Date.now(),
      p_price_cents: 100,
      p_credits: 1,
      p_active: false,
      p_sort: 9,
    });
    await w.founder.rpc("admin_add_expense", {
      p_date: "2026-12-01",
      p_category: "Software",
      p_amount_cents: 500,
      p_note: "",
    });
    for (const f of ["admin_people", "admin_companies", "admin_run_retention"])
      await w.founder.rpc(f);
    await w.founder.rpc("org_people", { p_org: w.org });
    await w.tess.rpc("log_preparation", {
      p_booking: null,
      p_minutes: 30,
      p_note: "Reviewed the script",
    });
    await w.sam.rpc("report_incident", {
      p_kind: "other",
      p_description: "Testing the report form.",
    });
    await w.founder.rpc("admin_update_incident", {
      p_incident: sql("select id from incident_reports where kind='other' limit 1"),
      p_status: "resolved",
      p_resolution: "Checked",
    });
    assert.ok((await w.founder.c.from("audit_log").select("id")).data.length > 10);
    const gone = await person("Gone", "eic");
    await gone.rpc("request_account_deletion");
    await w.founder.rpc("admin_anonymize_user", { p_user: gone.id });
    assert.equal(sql(`select full_name from profiles where id='${gone.id}'`), "Former member");
  });
  test("pilot request form works signed out and ignores bots", async () => {
    const f = (x) =>
      anon().rpc("submit_demo_request", {
        p_name: "Dana Reed",
        p_email: "dana@example.test",
        p_company: "Example Co",
        p_role: "",
        p_size: "",
        p_message: "",
        ...x,
      });
    assert.ok(!(await f({})).error);
    assert.ok(!(await f({ p_website: "spam" })).error);
    assert.equal(sql("select count(*) from demo_requests where email='dana@example.test'"), "1");
  });
});

test("the demonstration database turns real people and inquiries away", async () => {
  sql("update platform_settings set environment='demo'");
  try {
    const real = await person("Realperson", "eic");
    assert.equal(sql(`select count(*) from profiles where id='${real.id}'`), "0");
    await assert.rejects(real.rpc("finish_onboarding", {}));
    const r = await anon().rpc("submit_demo_request", {
      p_name: "Dana Reed",
      p_email: "dana@example.test",
      p_company: "Example Co",
      p_role: "",
      p_size: "",
      p_message: "",
    });
    assert.match(r.error.message, /nothing was sent/);
  } finally {
    sql("update platform_settings set environment='production'");
  }
});
