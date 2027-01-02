import { BRAND } from "@/lib/brand";
export const TERMS_VERSION = "2026-12-draft";
type Doc = { title: string; intro: string; sections: [string, string][] };
/** Working drafts. A lawyer must replace or approve every one of these before a commercial launch. */
export const LEGAL: Record<string, Doc> = {
  terms: {
    title: "Terms of service",
    intro: `How ${BRAND} works between LaunchPad, companies, professionals and student instructors.`,
    sections: [
      [
        "Accounts",
        "Members must be 18 or older, give accurate details and keep their sign-in private. LaunchPad may suspend accounts that break these terms.",
      ],
      [
        "Credits",
        "Companies buy prepaid credits by invoice, after the company's digital limits are agreed. One credit is 30 minutes of a session. Credits are held when a session is requested and used when it is completed. [Legal review: expiry, refunds, taxes.]",
      ],
      [
        "Cancellations",
        "The cancellation and no-show policy in force is shown before each booking is confirmed.",
      ],
      [
        `What ${BRAND} is not`,
        "Instructors solve a problem on made-up data and teach how they did it. The professional applies it to the real work. Instructors do not carry out company work, and career conversations are not professional advice.",
      ],
      ["Liability, disputes and governing law", "[To be written by counsel.]"],
    ],
  },
  privacy: {
    title: "Privacy policy",
    intro: `What ${BRAND} collects, why, and who can see it.`,
    sections: [
      [
        "What we collect",
        "Account details, profile details you choose to add, bookings, the problems you describe, your company's digital limits, solution notes, assessment scores, reviews, messages with career conversation requests, and instructor pay records.",
      ],
      [
        "What we do not collect",
        "Company files, session recordings, transcripts, or access to company systems.",
      ],
      [
        "Who can see it",
        "People you book or meet with see your name and profile. Company administrators see participation and credit use by employee, and only group averages for scores and opinions. LaunchPad administrators can see records needed to run the service.",
      ],
      [
        "How long we keep it",
        "Notifications, closed inquiries and free-text notes are deleted on a schedule set by LaunchPad. Financial records are kept as the law requires. [Legal review: periods.]",
      ],
      [
        "Your choices",
        "You can edit your profile, stop offering conversations, block someone, or ask for your account to be deleted from your profile page.",
      ],
      [
        "Providers, international transfers and contact",
        "[To be completed by counsel, including Supabase and Cloudflare as service providers and a contact address.]",
      ],
    ],
  },
  "instructor-agreement": {
    title: "Instructor agreement",
    intro: "The working relationship between LaunchPad and students who solve problems.",
    sections: [
      [
        "Sessions",
        "Instructors accept only problems they believe they can solve, stay within the company's digital limits, use fictional data and teach the professional how they did it. [Legal review: how this fits the rule that instructors do not do company work.]",
      ],
      [
        "Pay",
        "Session time is recorded at the hourly rate shown in the instructor's account. Preparation is logged separately and paid once approved. Estimates are not a promise of payment.",
      ],
      [
        "Confidentiality",
        "Instructors do not ask for, keep or repeat company information, and they report any disclosure.",
      ],
      [
        "Status, taxes and work eligibility",
        "[Counsel must decide whether instructors are contractors or employees, and set tax forms, work authorization and minimum wage terms. This matters for international students.]",
      ],
    ],
  },
  "data-rules": {
    title: "Data-sharing rules",
    intro: "Everyone confirms these rules before each session.",
    sections: [
      ["Fictional data only", "Sessions use fictional, synthetic or public practice data."],
      [
        "No company files or systems",
        "Employees do not share their screen, upload files, or give remote or account access.",
      ],
      ["No recordings", "Sessions are not recorded or transcribed by anyone."],
      [
        "Keep details out of text",
        "Do not put company names, customer names or confidential details in requests, messages or profiles.",
      ],
      [
        "Stop and report",
        "If something confidential is shared, stop the session and use the stop button on the session page. LaunchPad will follow up.",
      ],
      [
        "Your company's rules come first",
        "These rules do not replace an employer's confidentiality agreement, vendor review or security requirements.",
      ],
    ],
  },
};
