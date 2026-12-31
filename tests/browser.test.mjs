// Whole journeys in a real browser against the demonstration data.
//   SITE_URL=http://127.0.0.1:4173 CHROME=/usr/bin/google-chrome node --test tests/browser.test.mjs
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { chromium } from "playwright-core";
import { sql, SCHEMA } from "./helpers.mjs";

const SITE = process.env.SITE_URL ?? "http://127.0.0.1:4173";
const PASSWORD = "Fictional-walkthrough-2027";
let browser;
const errors = [];
const people = {};
async function page(opts = {}) {
  const cx = await browser.newContext({
    viewport: { width: 1280, height: 900 },
    timezoneId: "America/New_York",
    locale: "en-US",
    acceptDownloads: true,
    permissions: ["clipboard-read", "clipboard-write"],
    ...opts,
  });
  const p = await cx.newPage();
  p.setDefaultTimeout(8000);
  p.on("pageerror", (e) => errors.push(`${p.url().slice(0, 80)} ${e.message.slice(0, 90)}`));
  return p;
}
async function as(who) {
  if (people[who]) return people[who];
  const p = await page();
  await p.goto(`${SITE}/auth`, { waitUntil: "networkidle" });
  await p.getByLabel("Email").fill(`${who}@demo.launchpad.example`);
  await p.getByLabel("Password", { exact: true }).fill(PASSWORD);
  await p.locator("form").getByRole("button", { name: "Sign in", exact: true }).click();
  await p.waitForURL(/\/app/);
  return (people[who] = p);
}
const go = (p, path) => p.goto(SITE + path, { waitUntil: "networkidle" });
const press = (p, name, scope = p) =>
  scope
    .getByRole("button", { name, exact: typeof name === "string" })
    .first()
    .click();
const said = (p, text) =>
  p.locator("[data-sonner-toast]").filter({ hasText: text }).first().waitFor();
const dialog = (p) => p.getByRole("dialog");
const balance = () => sql("select available||'/'||reserved||'/'||redeemed from credit_accounts");
let session;

before(async () => {
  sql(`select ${SCHEMA}_app.reset_demo()`);
  browser = await chromium.launch({
    executablePath: process.env.CHROME ?? "/usr/bin/google-chrome",
    args: ["--no-sandbox", "--no-proxy-server"],
  });
});
after(() => browser?.close());

test("demonstration is labelled, opens by role, and keeps real people out", async () => {
  const p = await page();
  await go(p, "/");
  await p.getByText("Nothing here is real").waitFor();
  await p.getByLabel("Your name").fill("Dana Reed");
  await p.getByLabel("Work email").fill("dana@example.test");
  await p.getByLabel("Company").fill("Example Co");
  await press(p, "Send request");
  await p.getByText("This is the demonstration site, so nothing was sent.").first().waitFor();
  await go(p, "/demo");
  await press(p, /Priya Raman/);
  await p.waitForURL(/\/app\/company/);
  await p.getByRole("heading", { name: "Northwind Devices" }).waitFor();
  assert.equal(sql("select count(*) from demo_requests where email='dana@example.test'"), "0");
});
test("the demonstration sends real people away without touching their account", async () => {
  const p = await page();
  await go(p, "/auth");
  await p.getByLabel("Email").fill("dana@example.test");
  await p.getByLabel("Password", { exact: true }).fill("any-password-at-all");
  await p.locator("form").getByRole("button", { name: "Sign in", exact: true }).click();
  await p.getByText("Only its fictional people can sign in").waitFor();
  assert.equal(sql("select count(*) from auth.users where email='dana@example.test'"), "0");
});
test("wrong password is explained and private pages ask for sign-in", async () => {
  const p = await page();
  await go(p, "/admin");
  await p.waitForURL(/\/auth/);
  await p.getByLabel("Email").fill("daniel@demo.launchpad.example");
  await p.getByLabel("Password", { exact: true }).fill("not-the-password");
  await p.locator("form").getByRole("button", { name: "Sign in", exact: true }).click();
  await p.getByText("don't match an account").waitFor();
  const d = await as("daniel");
  await go(d, "/admin");
  await d.waitForURL(/\/app$/);
});
test("a professional books, and the credits are held", async () => {
  const p = await as("daniel");
  const start = balance();
  await go(p, "/app/catalog");
  await p.getByRole("link", { name: /Bring a problem.*AI/ }).click();
  await p.getByText("Turning rough notes into a clear update").waitFor();
  assert.equal(await p.getByText("Lab notes to weekly update").count(), 0);
  await p.getByText("Patient information, quality records").waitFor();
  await p.getByRole("radio", { name: /Maya Chen/ }).check();
  await p.getByLabel("Which program do you mainly use for this?").selectOption("Microsoft Copilot");
  await p.getByLabel(/What is slow/).fill("I rewrite rough notes into a weekly update.");
  await p.getByLabel(/How is it done today/).fill("By hand, every Friday.");
  await p.getByLabel(/What would a good result/).fill("A one-page draft in ten minutes.");
  await p.getByLabel(/These limits are right/).check();
  const send = p.getByRole("button", { name: "Request session" });
  assert.ok(await send.isDisabled());
  await p.getByRole("group", { name: "Day" }).getByRole("button").nth(4).click();
  await p
    .getByRole("group", { name: /Times on/ })
    .getByRole("button")
    .first()
    .click();
  await p.getByLabel(/I will follow these rules/).check();
  await send.click();
  await p.waitForURL(/\/app\/sessions\/[0-9a-f-]{36}/);
  session = p.url().split("/").pop();
  await p.getByRole("heading", { name: "Waiting for the student" }).waitFor();
  const [a, r] = start.split("/").map(Number);
  assert.deepEqual(balance().split("/").map(Number).slice(0, 2), [a - 2, r + 2]);
});
test("the instructor accepts, both agree on a new time", async () => {
  const m = await as("maya"),
    d = await as("daniel");
  await go(m, `/app/sessions/${session}`);
  await m.getByText("A one-page draft in ten minutes.").waitFor();
  await m.getByText("Patient information, quality records").waitFor();
  await m.getByText(/Get to know each other, about 10 minutes/).waitFor();
  await press(m, "Accept");
  await dialog(m).getByLabel("Video meeting link").fill("https://meet.example.com/browser-test");
  await dialog(m)
    .getByLabel(/I can solve this within the limits/)
    .check();
  await press(m, "Accept session", dialog(m));
  await m.getByRole("button", { name: "Propose a new time" }).waitFor();
  await go(d, `/app/sessions/${session}`);
  assert.equal(
    await d.getByRole("link", { name: "Open the meeting" }).getAttribute("href"),
    "https://meet.example.com/browser-test",
  );
  await press(d, "Propose a new time");
  await dialog(d).getByRole("group", { name: "Day" }).getByRole("button").nth(5).click();
  await dialog(d)
    .getByRole("group", { name: /Times on/ })
    .getByRole("button")
    .nth(1)
    .click();
  await press(d, "Propose time", dialog(d));
  await d.getByText("You proposed a new time").waitFor();
  const before = sql(`select starts_at from bookings where id='${session}'`);
  await go(m, `/app/sessions/${session}`);
  await press(m, "Accept new time");
  await m.getByRole("button", { name: "Propose a new time" }).waitFor();
  assert.notEqual(sql(`select starts_at from bookings where id='${session}'`), before);
});
test("solving: the note comes first, then two answers close the problem", async () => {
  const m = await as("maya"),
    d = await as("daniel");
  sql(
    `update bookings set starts_at=now()-interval '70 minutes', ends_at=now()-interval '10 minutes' where id='${session}'`,
  );
  await go(m, `/app/sessions/${session}`);
  await press(m, "We completed the session");
  await m
    .getByText(/Fill in the solution note first/)
    .first()
    .waitFor();
  await press(m, "Write the note");
  const box = dialog(m);
  for (const [name, text] of [
    ["problem", "A weekly update takes an hour."],
    ["used", "A saved prompt in Copilot, because it is allowed."],
    ["works", "Paste the notes under the prompt."],
    ["change", "Edit the headings."],
    ["checked", "Three sets of made-up notes."],
    ["watch", "Check every date."],
  ])
    await box.locator(`[name=${name}]`).fill(text);
  await press(m, "Save note", box);
  await m.getByText("Paste the notes under the prompt.").waitFor();
  await press(m, "We completed the session");
  await m.getByText("Awaiting review", { exact: true }).first().waitFor();
  await go(d, `/app/sessions/${session}`);
  await d.getByText("A saved prompt in Copilot, because it is allowed.").waitFor();
  await press(d, "Copy note");
  assert.match(await d.evaluate(() => navigator.clipboard.readText()), /Check every date/);
  await press(d, "Answer and finish");
  const pick = (name, n) =>
    dialog(d)
      .locator("label")
      .filter({ has: d.locator(`input[name=${name}]`) })
      .nth(n)
      .click();
  for (const [name, n] of [
    ["solved", 0],
    ["repeat", 0],
    ["rating", 4],
    ["before", 1],
    ["after", 3],
  ])
    await pick(name, n);
  await dialog(d)
    .getByLabel(/What went well/)
    .fill("Practical and patient.");
  await press(d, "Send review", dialog(d));
  await d.getByRole("heading", { name: "Problem closed" }).waitFor();
  assert.equal(sql(`select status from bookings where id='${session}'`), "completed");
  await go(m, `/app/sessions/${session}`);
  await m.getByText("Practical and patient.").waitFor();
});
test("a company sets its digital limits, and employees and LaunchPad see them", async () => {
  const p = await as("priya"),
    e = await as("elena"),
    f = await as("founder");
  await go(p, "/app/company");
  await p.getByLabel(/connect one program/).selectOption("Not confirmed");
  await p.getByLabel(/Who approves anything/).fill("The digital tools group");
  await press(p, "Save digital limits");
  await said(p, "Digital limits saved");
  await go(e, "/app/company");
  await e.getByText("The digital tools group").waitFor();
  await e.getByText("Not confirmed, so not allowed").waitFor();
  await go(f, "/admin/companies");
  await press(f, "Limits");
  assert.equal(await f.getByLabel(/Who approves anything/).inputValue(), "The digital tools group");
});
test("company administrator orders credits, founder invoices and adds them", async () => {
  const p = await as("priya"),
    f = await as("founder");
  await go(p, "/app/company");
  await press(p, "Credits");
  await press(p, /Request.*Growth/);
  await press(p, "Send request", dialog(p));
  await said(p, "Request sent");
  await go(f, "/admin/credits");
  const row = f.getByRole("row").filter({ hasText: "Growth" });
  await press(f, "Invoice", row);
  await dialog(f).getByLabel("Invoice number").fill("BROWSER-1");
  await press(f, "Save invoice", dialog(f));
  const start = Number(balance().split("/")[0]);
  await press(f, "Add credits", row);
  await row.getByRole("button", { name: "Add credits" }).waitFor({ state: "detached" });
  await press(f, "Mark paid", row);
  await row.getByText("Paid", { exact: true }).waitFor();
  assert.equal(Number(balance().split("/")[0]), start + 80);
});
test("invitations, reports and company privacy", async () => {
  const p = await as("priya");
  await go(p, "/app/company");
  await press(p, "People");
  await press(p, "Invite someone");
  await dialog(p).getByLabel("Work email").fill("casey@northwind.example");
  await press(p, "Create and copy link", dialog(p));
  await p.getByText("casey@northwind.example", { exact: true }).first().waitFor();
  const link = await p.evaluate(() => navigator.clipboard.readText());
  assert.match(link, /\/join\/[0-9a-f]{48}$/);
  const guest = await page();
  await guest.goto(link, { waitUntil: "networkidle" });
  await guest.getByRole("heading", { name: /Join Northwind Devices/ }).waitFor();
  await press(p, "Reports");
  await p.getByText("Problem solved").waitFor();
  await p.getByText("Satisfaction").waitFor();
  const [csv] = await Promise.all([p.waitForEvent("download"), press(p, "Download CSV")]);
  assert.match(csv.suggestedFilename(), /\.csv$/);
  assert.equal(await p.getByText("Practical and patient.").count(), 0);
});
test("career conversations: search, request, accept", async () => {
  const s = await as("sofia"),
    e = await as("elena");
  await go(s, "/app/mentoring");
  await s.getByLabel("Job function").selectOption("Quality");
  await s.getByRole("heading", { name: "Elena Vasquez" }).waitFor();
  assert.equal(await s.getByRole("heading", { name: "Daniel Osei" }).count(), 0);
  await press(s, /Ask for a conversation/);
  const box = dialog(s);
  await box.getByLabel("What would you like to talk about?").fill("Starting out in quality");
  await box
    .getByRole("group", { name: /Times on/ })
    .getByRole("button")
    .first()
    .click();
  await box.getByLabel(/I will follow these rules/).check();
  await press(s, "Send request", box);
  await said(s, "Request sent");
  await go(e, "/app/mentoring");
  await press(e, "Accept");
  await dialog(e).getByLabel("Video meeting link").fill("https://meet.example.com/talk");
  await press(e, "Accept", dialog(e));
  await said(e, "Accepted");
  await press(e, "Stop offering");
  await e.getByText("You are not listed as a mentor").waitFor();
  await go(s, "/app/mentoring");
  assert.equal(await s.getByRole("heading", { name: "Elena Vasquez" }).count(), 0);
});
test("custom request: submit, match, book", async () => {
  const d = await as("elena"),
    f = await as("founder");
  await go(d, "/app/requests");
  await press(d, "New problem");
  const box = dialog(d);
  await box.getByLabel("Give the problem a short name").fill("Trend charts in Excel");
  await box
    .getByLabel(/Which program do you mainly/)
    .selectOption("Excel for Microsoft 365 (Windows)");
  await box.getByLabel(/What is slow/).fill("I redraw the same monthly chart by hand.");
  await box.getByLabel(/What would a good result/).fill("Build a chart that updates itself.");
  await box.getByLabel(/no confidential information/).check();
  await press(d, "Send request", box);
  await said(d, "Request sent");
  await go(f, "/admin/requests");
  const card = f.getByRole("listitem").filter({ hasText: "Trend charts in Excel" });
  await press(f, "Approve and match", card);
  await dialog(f).getByLabel("Instructor").selectOption({ index: 1 });
  await press(f, "Approve", dialog(f));
  await said(f, "Saved");
  await go(d, "/app/requests");
  await press(d, "Book for 2 credits");
  await d.getByLabel(/How is it done today/).fill("Once a month, by hand.");
  await d.getByLabel(/These limits are right/).check();
  await d
    .getByRole("group", { name: /Times on/ })
    .getByRole("button")
    .first()
    .click();
  await d.getByLabel(/I will follow these rules/).check();
  await press(d, "Request session");
  await d.waitForURL(/\/app\/sessions\//);
  await press(d, "Cancel session");
  await dialog(d).getByText("All held credits go back").waitFor();
  await press(d, "Cancel session", dialog(d));
  await d.getByText("Cancelled", { exact: true }).first().waitFor();
});
test("a student applies with projects and a plan, and the founder reviews both", async () => {
  const n = await as("noah"),
    f = await as("founder");
  await go(n, "/app/teach");
  await n.getByRole("heading", { name: "Apply to solve problems" }).waitFor();
  await n.getByLabel("Project 1 name").fill("Food pantry stock list");
  await n.getByLabel(/What did you do/).fill("I built a list that warns us before we run out.");
  await n.getByRole("checkbox", { name: /Excel/ }).check();
  await n.getByLabel("What do you solve well?").fill("Knowing before you run out");
  await n
    .getByLabel(/Which problems do you take on/)
    .fill("I show my stock list, then we build one for a task like yours.");
  await n.getByLabel(/Why do you want/).fill("I like helping people learn useful tools.");
  await n.getByLabel(/What have you done/).fill("I have trained six new volunteers.");
  await n.getByLabel(/in every session/).check();
  await press(n, "Send application");
  await n.getByText("Your application is being reviewed").waitFor();
  await go(f, "/admin/instructors");
  const card = f.getByRole("listitem").filter({ hasText: "Food pantry stock list" }).first();
  await card.getByText("Knowing before you run out").waitFor();
  const [cv] = await Promise.all([f.waitForEvent("download"), press(f, /Open resume/, card)]);
  assert.equal(cv.suggestedFilename(), "sample-resume.pdf");
  await press(f, "Approve", card);
  await press(f, "Approve", dialog(f));
  await said(f, "Saved");
  await go(n, "/app/teach");
  await n.getByRole("heading", { name: "Your projects" }).waitFor();
  await n.getByText("Knowing before you run out").first().waitFor();
  await press(n, "Edit expertise and projects");
  await n.getByLabel("What do you solve well?").fill("Keeping any list current");
  await press(n, "Save");
  await n.getByText("Keeping any list current").first().waitFor();
});
test("founder: score a practice session, settle a dispute, approve and record pay, change a rate", async () => {
  const f = await as("founder");
  await go(f, "/admin/instructors");
  await press(f, "Qualifications");
  await press(f, "Score session");
  for (const s of await dialog(f).locator("select").all()) {
    const name = await s.getAttribute("name");
    await s.selectOption(
      name === "decision" ? "qualify" : /mistakes|Practical test/.test(name) ? "yes" : "3",
    );
  }
  await dialog(f)
    .getByLabel(/^Data (rules|protection)$/)
    .selectOption("2");
  await press(f, "Save result", dialog(f));
  await f
    .getByText(/^Data (rules|protection) needs a score of at least 3/)
    .first()
    .waitFor();
  await dialog(f)
    .getByLabel(/^Data (rules|protection)$/)
    .selectOption("3");
  await press(f, "Save result", dialog(f));
  await said(f, "Result saved");
  await go(f, "/admin/sessions");
  await press(f, "Resolve");
  await dialog(f).getByLabel("Outcome").selectOption("incomplete");
  await dialog(f)
    .getByLabel(/Note, seen by both/)
    .fill("The call dropped, so no credits are used.");
  await press(f, "Save decision", dialog(f));
  await f.getByText("No sessions need a decision").waitFor();
  await go(f, "/admin/pay");
  await f.getByRole("checkbox").first().check();
  await press(f, "Approve");
  await press(f, "Approve", dialog(f));
  await said(f, "Saved");
  await press(f, "Approved");
  await f.getByRole("checkbox").first().check();
  await press(f, "Record payment");
  await dialog(f).getByLabel("Payment reference").fill("BANK-1");
  await press(f, "Record payment", dialog(f));
  await said(f, "Saved");
  assert.equal(
    sql(
      "select count(*) from compensation_entries where payment_reference='BANK-1' and status='paid'",
    ),
    "1",
  );
  await go(f, "/admin/settings");
  await f.getByLabel("Session pay per hour ($)").fill("22.5");
  await press(f, "Save");
  await said(f, "Settings saved");
  assert.equal(sql("select instructor_rate_cents from platform_settings"), "2250");
  sql("update platform_settings set instructor_rate_cents=2000");
});
test("stop and report a data disclosure", async () => {
  const id = sql(
    "select id from bookings where status='confirmed' and learner_id=(select id from profiles where full_name='Marcus Hill')",
  );
  sql(
    `update bookings set starts_at=now()-interval '20 minutes', ends_at=now()+interval '40 minutes' where id='${id}'`,
  );
  const a = await as("andre");
  await go(a, `/app/sessions/${id}`);
  await press(a, "Stop and report");
  await dialog(a).getByLabel("Describe it briefly").fill("A real customer name was mentioned.");
  await press(a, "Stop and report", dialog(a));
  await a.getByText("LaunchPad is reviewing this session").waitFor();
  const f = await as("founder");
  await go(f, "/admin/incidents");
  await f.getByText("A real customer name was mentioned.").waitFor();
});
// Real registration exists only in the live copy, so this one needs TEST_DB_SCHEMA=exchange and a site built for it.
const liveOnly = { skip: SCHEMA !== "exchange" && "the demonstration has no registration" };
test("registration and onboarding for a student, on a phone", liveOnly, async () => {
  sql("update platform_settings set environment='production'");
  try {
    const p = await page({ viewport: { width: 375, height: 800 }, isMobile: true, hasTouch: true });
    await go(p, "/auth?mode=signup&as=eic");
    await p.getByLabel(/name/i).first().fill("Riley Park");
    await p.getByLabel("Email").fill(`riley${Date.now()}@example.test`);
    await p.getByLabel("Password", { exact: true }).fill("Browser-check-58213");
    await p.locator("form").getByRole("checkbox").check();
    await p.locator("form button[type=submit]").click();
    await p.getByRole("heading", { name: "Set up your profile" }).waitFor();
    await p.getByLabel("University").fill("Example College");
    await press(p, "Save and continue");
    await p.getByRole("heading", { name: "Hello, Riley" }).waitFor();
    await p.getByRole("button", { name: "Open menu" }).click();
    await p.getByRole("link", { name: "My expertise", exact: true }).click();
    await p.getByRole("heading", { name: "Apply to solve problems" }).waitFor();
    await p.getByLabel("Your resume").setInputFiles({
      name: "riley.pdf",
      mimeType: "application/pdf",
      buffer: Buffer.from("%PDF-1.4 fictional"),
    });
    await p.getByLabel("Project 1 name").fill("Study planner");
    await p.getByLabel(/What did you do/).fill("I built a planner my classmates now use.");
    await p.getByRole("checkbox", { name: /Excel/ }).check();
    await p.getByLabel("What do you solve well?").fill("Plan a week in ten minutes");
    await p
      .getByLabel(/Which problems do you take on/)
      .fill("I show my planner, then we build one for a task like yours.");
    await p.getByLabel(/in every session/).check();
    await p.getByLabel(/Why do you want/).fill("I like helping people learn useful tools.");
    await p.getByLabel(/What have you done/).fill("I have tutored other students for a year.");
    await press(p, "Send application");
    await p.getByText("Your application is being reviewed").waitFor();
  } finally {
    sql("delete from auth.users where email like 'riley%@example.test'");
    sql("update platform_settings set environment='demo'");
  }
});
test("no page raised a script error", () => assert.deepEqual(errors, []));
