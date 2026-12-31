import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";
import { DemoBanner, Logo } from "@/components/shell";
import { Button } from "@/components/ui/button";

export function Site({ children }: { children: ReactNode }) {
  return (
    <>
      <DemoBanner />
      <header className="sticky top-0 z-30 border-b bg-background/95 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-3 px-4 sm:px-8">
          <Link to="/">
            <Logo />
          </Link>
          <nav aria-label="Main" className="flex items-center gap-1 text-sm font-medium">
            <a
              href="/#modules"
              className="hidden rounded-md px-3 py-2 text-muted-foreground hover:text-foreground md:block"
            >
              Expertise
            </a>
            <a
              href="/#pilot"
              className="hidden rounded-md px-3 py-2 text-muted-foreground hover:text-foreground md:block"
            >
              Corporate pilot
            </a>
            <a
              href="/#teach"
              className="hidden rounded-md px-3 py-2 text-muted-foreground hover:text-foreground md:block"
            >
              For students
            </a>
            <Button asChild variant="ghost">
              <Link to="/auth">Sign in</Link>
            </Button>
            <Button asChild className="hidden sm:inline-flex">
              <a href="/#contact">Request a pilot</a>
            </Button>
          </nav>
        </div>
      </header>
      <main id="main-content" tabIndex={-1} className="outline-none">
        {children}
      </main>
      <footer className="border-t bg-card">
        <div className="mx-auto flex max-w-6xl flex-col gap-6 px-4 py-10 text-sm text-muted-foreground sm:px-8 md:flex-row md:justify-between">
          <div className="space-y-2">
            <Logo />
            <p>Expertise has no seniority.</p>
          </div>
          <nav aria-label="Footer" className="grid grid-cols-2 gap-x-10 gap-y-2.5">
            <Link to="/legal/$doc" params={{ doc: "terms" }} className="hover:text-foreground">
              Terms
            </Link>
            <Link to="/legal/$doc" params={{ doc: "privacy" }} className="hover:text-foreground">
              Privacy
            </Link>
            <Link
              to="/legal/$doc"
              params={{ doc: "instructor-agreement" }}
              className="hover:text-foreground"
            >
              Instructor agreement
            </Link>
            <Link to="/legal/$doc" params={{ doc: "data-rules" }} className="hover:text-foreground">
              Data-sharing rules
            </Link>
            <a
              href="https://www.youtube.com/@LaunchPadEIC"
              rel="noreferrer"
              target="_blank"
              className="hover:text-foreground"
            >
              LaunchPad EIC podcast
            </a>
          </nav>
        </div>
      </footer>
    </>
  );
}
