/** These accounts exist only in the demonstration database, which holds nothing real. */
export const DEMO_PASSWORD = "Fictional-walkthrough-2027";
export const DEMO_ROLES = [
  {
    email: "founder@demo.launchpad.example",
    name: "LaunchPad founder",
    about: "Approvals, credits, pay and business performance",
    to: "/admin",
  },
  {
    email: "priya@demo.launchpad.example",
    name: "Priya Raman, company administrator",
    about: "Learning lead at Northwind Devices: people, credits and reports",
    to: "/app/company",
  },
  {
    email: "daniel@demo.launchpad.example",
    name: "Daniel Osei, experienced professional",
    about: "VP of Medical Device R&D: books sessions and offers career conversations",
    to: "/app",
  },
  {
    email: "maya@demo.launchpad.example",
    name: "Maya Chen, student instructor",
    about: "Biomedical engineering student: teaches AI productivity with their own projects",
    to: "/app/teach",
  },
  {
    email: "noah@demo.launchpad.example",
    name: "Noah Patel, applying to teach",
    about: "Supply chain student: fills in the application you would review",
    to: "/app/teach",
  },
] as const;
