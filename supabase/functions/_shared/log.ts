// Adds an email to notification_log (supabase/notification_log.sql). Only for
// emails no table keeps: tests and copies of reports. The rest are logged by
// the database.

import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

export interface LoggedEmail {
  type: "test" | "bug_report";
  /** The table or function it came from. */
  source: string;
  source_id?: string;
  email: string;
  title: string;
  user_id?: string | null;
  resend_id?: string | null;
  /** Why Resend turned it down. Leave out when it was sent. */
  error?: string;
}

/** Call it after the email went out. A problem here is only printed. */
export async function logEmail(admin: SupabaseClient, m: LoggedEmail): Promise<void> {
  try {
    const { error } = await admin.rpc("log_email", {
      p_type: m.type,
      p_source: m.source,
      p_source_id: m.source_id ?? null,
      p_email: m.email,
      p_title: m.title,
      p_user_id: m.user_id ?? null,
      p_resend_id: m.resend_id ?? null,
      p_error: m.error ?? null,
    });
    if (error) console.error("notification_log:", error.message);
  } catch (e) {
    console.error("notification_log:", e instanceof Error ? e.message : String(e));
  }
}
