import { BRAND } from "@/lib/brand";
import { Link, useRouter, useRouterState } from "@tanstack/react-router";
import { useEffect, useState, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Bell, Menu, X } from "lucide-react";
import logo from "@/assets/logo.png";
import { db } from "@/integrations/supabase/client";
import { cn } from "@/lib/utils";
import { useSettings, type Me } from "@/lib/api";
import { Button } from "@/components/ui/button";

export const Logo = ({ light }: { light?: boolean }) => (
  <span className="flex items-center gap-2.5">
    {/* The original artwork has wide margins, so the frame shows its center at a readable size. */}
    <span
      className={cn("relative size-9 shrink-0 overflow-hidden rounded-lg", light && "bg-white")}
    >
      <img
        src={logo}
        alt=""
        width={64}
        height={64}
        className={cn(
          "absolute left-1/2 top-1/2 max-w-none -translate-x-1/2 -translate-y-1/2",
          light ? "size-14" : "size-16",
        )}
      />
    </span>
    <span
      className={cn(
        "whitespace-nowrap text-[1.05rem] font-semibold tracking-tight",
        light ? "text-white" : "text-foreground",
      )}
    >
      {BRAND}
    </span>
  </span>
);

type Item = [to: string, label: string];
function menu(me: Me, admin: boolean): Item[] {
  if (admin)
    return [
      ["/admin", "Overview"],
      ["/admin/companies", "Companies"],
      ["/admin/credits", "Credits and invoices"],
      ["/admin/people", "People"],
      ["/admin/instructors", "Students"],
      ["/admin/sessions", "Sessions"],
      ["/admin/pay", "Student pay"],
      ["/admin/modules", "Expertise areas"],
      ["/admin/requests", "Requests"],
      ["/admin/incidents", "Incidents"],
      ["/admin/leads", "Pilot inquiries"],
      ["/admin/settings", "Settings"],
      ["/admin/audit", "Audit log"],
    ];
  if (me.kind === "eic")
    return [
      ["/app", "Home"],
      ["/app/sessions", "Sessions"],
      ["/app/teach", "My expertise"],
      ...(me.instructor === "approved"
        ? ([
            ["/app/availability", "Availability"],
            ["/app/earnings", "Earnings"],
            ["/app/requests", "Other problems"],
          ] as Item[])
        : []),
      ["/app/mentoring", "Career conversations"],
      ["/app/profile", "Profile"],
    ];
  return [
    ["/app", "Home"],
    ["/app/catalog", "Bring a problem"],
    ["/app/sessions", "Sessions"],
    ["/app/requests", "Other problems"],
    ["/app/mentoring", "Mentoring"],
    ["/app/company", me.org?.role === "admin" || !me.org ? "Company" : "My company"],
    ["/app/profile", "Profile"],
  ];
}

export function DemoBanner() {
  const { data } = useSettings();
  if (data?.environment !== "demo") return null;
  return (
    <div className="no-print bg-ink px-4 py-2 text-center text-sm text-white">
      Demonstration with fictional people and companies. Nothing here is real.{" "}
      <Link to="/demo" className="font-medium underline underline-offset-2">
        Switch role
      </Link>
    </div>
  );
}

export function Shell({ me, children }: { me: Me; children: ReactNode }) {
  const path = useRouterState({ select: (s) => s.location.pathname });
  const [open, setOpen] = useState(false);
  const router = useRouter();
  const cache = useQueryClient();
  const admin = path.startsWith("/admin");
  const items = menu(me, admin);
  useEffect(() => setOpen(false), [path]);
  const signOut = async () => {
    await db().auth.signOut();
    cache.clear();
    router.navigate({ to: "/" });
  };
  const nav = (
    <nav aria-label={admin ? "Administration" : "Main"} className="flex flex-col gap-0.5">
      {items.map(([to, text]) => {
        const on =
          to === "/app" || to === "/admin" ? path === to || path === to + "/" : path.startsWith(to);
        return (
          <Link
            key={to}
            to={to}
            aria-current={on ? "page" : undefined}
            className={cn(
              "flex min-h-11 items-center rounded-md px-3 text-[0.94rem] lg:min-h-10",
              on
                ? "bg-white/14 font-medium text-white"
                : "text-white/75 hover:bg-white/8 hover:text-white",
            )}
          >
            {text}
          </Link>
        );
      })}
    </nav>
  );
  const foot = (
    <div className="mt-6 space-y-0.5 border-t border-white/15 pt-4 text-[0.94rem]">
      {me.is_admin && (
        <Link
          to={admin ? "/app" : "/admin"}
          className="flex min-h-11 items-center rounded-md px-3 text-white/75 hover:bg-white/8 hover:text-white"
        >
          {admin ? "Member view" : "Administration"}
        </Link>
      )}
      <button
        onClick={signOut}
        className="flex min-h-11 w-full items-center rounded-md px-3 text-left text-white/75 hover:bg-white/8 hover:text-white"
      >
        Sign out
      </button>
    </div>
  );
  return (
    <div className="min-h-screen">
      <DemoBanner />
      <div className="lg:grid lg:grid-cols-[15.5rem_minmax(0,1fr)]">
        <aside className="no-print hidden bg-ink lg:block">
          <div className="sticky top-0 flex h-screen flex-col overflow-y-auto p-4">
            <Link to="/app" className="mb-8 block rounded-md p-1">
              <Logo light />
            </Link>
            {nav}
            <div className="mt-auto">{foot}</div>
          </div>
        </aside>
        <div className="min-w-0">
          <header className="no-print sticky top-0 z-30 flex h-16 items-center justify-between border-b bg-background/95 px-4 backdrop-blur sm:px-8">
            <Link to="/app" className="lg:hidden">
              <Logo />
            </Link>
            <p className="hidden text-sm text-muted-foreground lg:block">
              {admin
                ? "LaunchPad administration"
                : (me.org?.name ??
                  (me.kind === "eic" ? "Early-career member" : "Professional member"))}
            </p>
            <div className="flex items-center gap-1">
              <Button asChild variant="ghost" size="icon">
                <Link
                  to="/app/notifications"
                  aria-label={me.unread ? `Notifications, ${me.unread} unread` : "Notifications"}
                  className="relative"
                >
                  <Bell />
                  {me.unread > 0 && (
                    <span className="absolute right-2 top-2 size-2.5 rounded-full bg-primary" />
                  )}
                </Link>
              </Button>
              <Button
                variant="ghost"
                size="icon"
                className="lg:hidden"
                aria-expanded={open}
                aria-label={open ? "Close menu" : "Open menu"}
                onClick={() => setOpen(!open)}
              >
                {open ? <X /> : <Menu />}
              </Button>
            </div>
          </header>
          {open && (
            <div className="no-print bg-ink p-4 lg:hidden">
              {nav}
              {foot}
            </div>
          )}
          <main id="main-content" tabIndex={-1} className="outline-none">
            {children}
          </main>
        </div>
      </div>
    </div>
  );
}
