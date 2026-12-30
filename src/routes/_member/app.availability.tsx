import { createFileRoute, Link } from "@tanstack/react-router";
import { useMe } from "@/lib/api";
import { Availability } from "@/components/availability";
import { Empty, Page } from "@/components/kit";
import { Button } from "@/components/ui/button";
export const Route = createFileRoute("/_member/app/availability")({
  component: function Page_() {
    const { data: me } = useMe();
    return (
      <Page title="Availability" intro="Professionals book sessions inside these times.">
        {me!.instructor === "approved" ? (
          <Availability me={me!.id} purpose="teaching" />
        ) : (
          <Empty
            title="Available once you are approved to teach"
            action={
              <Button asChild>
                <Link to="/app/teach">See your application</Link>
              </Button>
            }
          />
        )}
      </Page>
    );
  },
});
