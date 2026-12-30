import { rpc } from "@/lib/api";
import { FormModal } from "@/components/forms";
import { Field, Select } from "@/components/kit";
import { Textarea } from "@/components/ui/textarea";
export function ReportDialog({
  mentorship,
  onClose,
}: {
  mentorship?: string;
  onClose: () => void;
}) {
  return (
    <FormModal
      title="Report a problem"
      note="LaunchPad reads every report. Leave out the confidential detail itself."
      button="Send report"
      done="Report sent. LaunchPad will follow up."
      onClose={onClose}
      run={(f) =>
        rpc("report_incident", {
          p_kind: f.kind,
          p_description: f.description,
          p_booking: null,
          p_mentorship: mentorship ?? null,
        })
      }
    >
      <Field label="What is this about?">
        {(p) => (
          <Select {...p} name="kind">
            <option value="conduct">Someone's behavior</option>
            <option value="data_disclosure">Confidential information was shared</option>
            <option value="technical">A technical problem</option>
            <option value="other">Something else</option>
          </Select>
        )}
      </Field>
      <Field label="Describe it briefly">
        {(p) => (
          <Textarea {...p} name="description" required minLength={10} maxLength={2000} rows={4} />
        )}
      </Field>
    </FormModal>
  );
}
