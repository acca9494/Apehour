import { NextResponse } from "next/server";
import { createClient } from "@supabase/supabase-js";
import { createClient as createServerClient } from "@/lib/supabase/server";
import { sendTransactionalEmail, emailShell, escapeHtml } from "@/lib/email/send";

// Email di rifiuto richiesta biglietto, con messaggio libero del locale.
// Solo il titolare del locale a cui appartiene l'evento può farla partire.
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
  const message = typeof body.message === "string" ? body.message.trim().slice(0, 500) : "";
  if (!ticketId) return NextResponse.json({ error: "unknown" }, { status: 400 });

  const admin = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: ticket, error } = await admin
    .from("ticket_requests")
    .select("ticket_ref, buyer_name, buyer_email, event_id")
    .eq("id", ticketId)
    .maybeSingle();
  if (error || !ticket || !ticket.buyer_email) {
    return NextResponse.json({ ok: false });
  }

  const { data: event } = await admin
    .from("events")
    .select("title, restaurant_id")
    .eq("id", ticket.event_id)
    .maybeSingle();
  if (!event) return NextResponse.json({ ok: false });

  const { data: restaurant } = await admin
    .from("restaurants")
    .select("name, owner_id")
    .eq("id", event.restaurant_id)
    .maybeSingle();

  // Solo il titolare del locale dell'evento può rifiutare e avvisare il cliente.
  if (restaurant?.owner_id !== user.id) {
    return NextResponse.json({ ok: false }, { status: 403 });
  }

  const eventTitle = event.title;
  const venueName = restaurant?.name ?? "il locale";

  await sendTransactionalEmail({
    to: ticket.buyer_email,
    subject: `Richiesta non confermata — ${eventTitle}`,
    html: emailShell({
      heading: "La tua richiesta non è stata confermata",
      bodyHtml:
        `<p style="margin:0 0 16px 0; font-size:15px; line-height:1.6; color:#49473D;">` +
        `Ciao ${escapeHtml(ticket.buyer_name)}, purtroppo <strong>${escapeHtml(venueName)}</strong> non può confermare la tua richiesta per <strong>${escapeHtml(eventTitle)}</strong> (codice ${escapeHtml(ticket.ticket_ref)}).` +
        `</p>` +
        (message
          ? `<p style="margin:0 0 16px 0; font-size:15px; line-height:1.6; color:#49473D; padding:12px 16px; background:#F4F3EF; border-radius:10px;">${escapeHtml(message)}</p>`
          : ""),
    }),
  });

  return NextResponse.json({ ok: true });
}
