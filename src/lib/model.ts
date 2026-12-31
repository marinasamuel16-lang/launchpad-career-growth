/** How a session runs, in one place. The student understands the problem beforehand and solves it live. */
export const STEPS: [string, string][] = [
  [
    "Your company sets its limits",
    "Which tools, AI and automation are allowed is agreed in writing before any credits are added.",
  ],
  [
    "You bring a problem",
    "Say what is slow, broken or frustrating and what a good result looks like, in general terms.",
  ],
  [
    "A student solves it live",
    "They understand the problem and the limits beforehand. You get to know each other, then they solve it on made-up data.",
  ],
  [
    "They teach you how",
    "They show each step and the thinking behind it. You leave with the solution and a short note, ready to use it yourself.",
  ],
];

/** Time to get to know each other is part of the session. Change the minutes here. */
export const connectMinutes = (length: number) => (length >= 60 ? 10 : 5);
export const sessionPlan = (length: number): [string, string][] => [
  [
    `Get to know each other, about ${connectMinutes(length)} minutes`,
    "Your work, your paths and what each of you is curious about.",
  ],
  [
    "Agree what solved means",
    "Check the problem, the good result and the digital limits together.",
  ],
  [
    "Solve it live and show the thinking",
    "The student solves it step by step and says how they thought of each one.",
  ],
  [
    "Make it yours",
    "The professional asks questions, sees how to use and change it, and keeps the solution note to apply afterwards.",
  ],
];

export type Limits = Record<string, string>;
/** What the company decides once and the professional confirms for each problem. */
export const LIMITS: { key: string; ask: string; short: string; hint?: string; pick?: true }[] = [
  {
    key: "ai",
    short: "AI tools",
    ask: "Which AI tools may be used, and what may be typed into them?",
  },
  {
    key: "scripts",
    short: "Macros and scripts",
    ask: "May staff run macros, scripts or small tools made with AI?",
    pick: true,
  },
  {
    key: "connections",
    short: "Add-ins and connections",
    ask: "May staff add add-ins or connect one program to another?",
    pick: true,
  },
  {
    key: "results",
    short: "Where results may go",
    ask: "Where may results be kept, and who may they be sent to?",
  },
  {
    key: "off_limits",
    short: "Off limits",
    ask: "Which kinds of work or information are off limits?",
  },
  {
    key: "approver",
    short: "Who approves anything else",
    ask: "Who approves anything not covered here?",
    hint: "A role or team, not a person's name.",
  },
];
export const NOT_CONFIRMED = "Not confirmed";
export const PICKS = ["Yes", "Only with approval", "No", NOT_CONFIRMED];

/** The five questions a professional answers about the problem. */
export const PROBLEM: {
  key: string;
  ask: string;
  short: string;
  hint?: string;
  optional?: true;
}[] = [
  {
    key: "slow",
    short: "What is slow, broken or frustrating",
    ask: "What is slow, broken or frustrating?",
    hint: "For example: “I combine five weekly files by hand and the totals never match.”",
  },
  { key: "today", short: "How it is done today", ask: "How is it done today, and how often?" },
  {
    key: "result",
    short: "What a good result looks like",
    ask: "What would a good result look like?",
  },
  {
    key: "users",
    short: "Who uses the result",
    ask: "Who uses the result? (optional)",
    hint: "A role or team, not names.",
    optional: true,
  },
  {
    key: "costly",
    short: "What would be costly to get wrong",
    ask: "What would be costly to get wrong? (optional)",
    optional: true,
  },
];

export const NOTE: { key: string; label: string; hint?: string; optional?: true }[] = [
  { key: "problem", label: "The problem, in one sentence" },
  { key: "used", label: "What I used, and why" },
  { key: "works", label: "How it works, step by step" },
  { key: "change", label: "How to change it" },
  { key: "checked", label: "How I checked it" },
  { key: "watch", label: "What to watch for with your real work" },
  { key: "ask_it", label: "Anything to ask your IT team for", optional: true },
];
export const ANSWERS = ["yes", "partly", "no"] as const;
