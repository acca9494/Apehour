import { NextResponse } from "next/server";
import { createClient } from "@supabase/supabase-js";
import { createClient as createServerClient } from "@/lib/supabase/server";
import { sendTransactionalEmail, emailShell, escapeHtml } from "@/lib/email/send";

// Email di conferma accettazione richiesta biglietto (il locale ha accettato
// dalla dashboard). Solo il titolare del locale dell'evento può farla partire.
export async function POST(request: Request) {
  const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!serviceRoleKey) return NextResponse.json({ ok: false }, { status: 503 });

  const server = await createServerClient();
  const { data: { user } } = await server.auth.getUser();
  if (!user) return NextResponse.json({ ok: false }, { status: 401 });

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: "unknown" }, { status: 400 });
  }

  const ticketId = typeof body.ticketId === "string" ? body.ticketId : null;
  if (!ticketId) return NextResponse.json({ error: "unknown" }, { status: 400 });

  const admin = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: ticket, error } = await admin
    .from("ticket_requests")
    .select("ticket_ref, quantity, buyer_name, buyer_email, event_id")
    .eq("id", ticketId)
    .maybeSingle();
  if (error || !ticket || !ticket.buyer_email) {
    return NextResponse.json({ ok: false });
  }

  const { data: event } = await admin
    .from("events")
    .select("title, event_date, start_time, location, restaurant_id")
    .eq("id", ticket.event_id)
    .maybeSingle();
  if (!event) return NextResponse.json({ ok: false });

  const { data: restaurant } = await admin
    .from("restaurants")
    .select("name, owner_id")
    .eq("id", event.restaurant_id)
    .maybeSingle();

  // Solo il titolare del locale dell'evento può accettare e avvisare il cliente.
  if (restaurant?.owner_id !== user.id) {
    return NextResponse.json({ ok: false }, { status: 403 });
  }

  const eventTitle = event.title;
  const venueName = restaurant?.name ?? "il locale";
  const dateLabel = new Date(`${event.event_date}T00:00:00`).toLocaleDateString("it-IT", { weekday: "long", day: "numeric", month: "long" });
  const timeLabel = String(event.start_time).slice(0, 5);

  const rows: [string, string][] = [
    ["Evento", eventTitle],
    ["Locale", venueName],
    ["Data", dateLabel],
    ["Orario", timeLabel],
    ["Posti confermati", String(ticket.quantity)],
    ["Codice richiesta", ticket.ticket_ref],
  ];

  await sendTransactionalEmail({
    to: ticket.buyer_email,
    subject: `Presenza confermata — ${eventTitle}`,
    html: emailShell({
      heading: "Ti aspettiamo!",
      bodyHtml:
        `<p style="margin:0 0 16px 0; font-size:15px; line-height:1.6; color:#49473D;">` +
        `Ciao ${escapeHtml(ticket.buyer_name)}, <strong>${escapeHtml(venueName)}</strong> ha confermato la tua presenza per <strong>${escapeHtml(eventTitle)}</strong>.` +
        `</p>` +
        `<table cellpadding="4" style="border-collapse:collapse; font-size:14px; color:#1A1915;">` +
        rows.map(([k, v]) => `<tr><td style="color:#7A7870; padding-right:12px;">${escapeHtml(k)}</td><td><strong>${escapeHtml(v)}</strong></td></tr>`).join("") +
        `</table>`,
    }),
  });

  return NextResponse.json({ ok: true });
}
