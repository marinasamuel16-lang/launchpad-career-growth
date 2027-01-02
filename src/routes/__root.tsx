import { BRAND } from "@/lib/brand";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  HeadContent,
  Link,
  Outlet,
  Scripts,
  createRootRouteWithContext,
  useRouter,
  useRouterState,
} from "@tanstack/react-router";
import { useEffect, useState, type ReactNode } from "react";
import { Toaster } from "@/components/ui/sonner";
import { Button } from "@/components/ui/button";
import appCss from "../styles.css?url";

const Notice = ({
  title,
  text,
  children,
}: {
  title: string;
  text: string;
  children: ReactNode;
}) => (
  <main id="main-content" className="grid min-h-screen place-items-center px-4 text-center">
    <div className="max-w-md">
      <h1 className="text-2xl font-semibold">{title}</h1>
      <p className="mt-2 text-muted-foreground">{text}</p>
      <div className="mt-6 flex justify-center gap-2">{children}</div>
    </div>
  </main>
);
function Failed({ error, reset }: { error: Error; reset: () => void }) {
  const router = useRouter();
  console.error(error);
  return (
    <Notice
      title="This page didn't load"
      text="Something went wrong on our end. Try again, or go back to the start."
    >
      <Button
        onClick={() => {
          router.invalidate();
          reset();
        }}
      >
        Try again
      </Button>
      <Button variant="outline" asChild>
        <a href="/">Go home</a>
      </Button>
    </Notice>
  );
}
const TITLE = `${BRAND}: expertise has no seniority`;
const ABOUT = `${BRAND} connects experienced professionals with digitally skilled early-career talent through personalized workplace learning and meaningful career connections.`;

export const Route = createRootRouteWithContext<{ queryClient: QueryClient }>()({
  head: () => ({
    meta: [
      { charSet: "utf-8" },
      { name: "viewport", content: "width=device-width, initial-scale=1, viewport-fit=cover" },
      { title: TITLE },
      { name: "description", content: ABOUT },
      { property: "og:title", content: TITLE },
      { property: "og:description", content: ABOUT },
      { property: "og:type", content: "website" },
      { name: "theme-color", content: "#2b1650" },
      ...(import.meta.env.VITE_NOINDEX === "true" ? [{ name: "robots", content: "noindex" }] : []),
    ],
    links: [
      { rel: "stylesheet", href: appCss },
      { rel: "icon", href: "/favicon.ico", sizes: "any" },
      { rel: "icon", type: "image/png", sizes: "32x32", href: "/icons/icon-32.png" },
      { rel: "apple-touch-icon", sizes: "180x180", href: "/icons/icon-180.png" },
      { rel: "manifest", href: "/manifest.json" },
    ],
  }),
  shellComponent: ({ children }: { children: ReactNode }) => (
    <html lang="en">
      <head>
        <HeadContent />
      </head>
      <body>
        <a
          href="#main-content"
          className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-[100] focus:rounded-md focus:bg-primary focus:px-4 focus:py-2 focus:text-primary-foreground"
        >
          Skip to main content
        </a>
        {children}
        <Scripts />
      </body>
    </html>
  ),
  component: Root,
  notFoundComponent: () => (
    <Notice title="Page not found" text="That page doesn't exist or has moved.">
      <Button asChild>
        <Link to="/">Go home</Link>
      </Button>
    </Notice>
  ),
  errorComponent: Failed,
});
/** A client-side page change is silent to a screen reader, so the new title is announced. */
function Announcer() {
  const path = useRouterState({ select: (s) => s.location.pathname });
  const [text, setText] = useState("");
  useEffect(() => {
    const t = setTimeout(
      () => setText(document.querySelector("h1")?.textContent ?? document.title),
      400,
    );
    return () => clearTimeout(t);
  }, [path]);
  return (
    <div aria-live="polite" className="sr-only">
      {text}
    </div>
  );
}
function Root() {
  const { queryClient } = Route.useRouteContext();
  return (
    <QueryClientProvider client={queryClient}>
      <Announcer />
      <Outlet />
      <Toaster position="top-center" richColors />
    </QueryClientProvider>
  );
}
