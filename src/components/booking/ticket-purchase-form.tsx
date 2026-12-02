"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useAuth } from "@/lib/auth/context";
import { ClayLink } from "@/components/ui/clay-button";
import { purchaseTicket } from "@/lib/tickets/service";
import { downloadTicket } from "@/lib/tickets/download";
import { getEventOccupancy } from "@/lib/events/service";
import type { EventTicket } from "@/lib/tickets/types";
import type { EventItem } from "@/lib/data/events";

// Fase pilota: nessun pagamento biglietti in app, solo prenotazione/waitlist.
const mode = "waitlist" as const;
const isFree = true;
const isWaitlist = true;
const unitPrice = 0;

export function TicketPurchaseForm({ event }: { event: EventItem }) {
  const { user } = useAuth();

  const [quantity, setQuantity] = useState(1);
  const [name, setName] = useState(user?.name ?? "");
  const [email, setEmail] = useState(user?.email ?? "");
  const [phone, setPhone] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [confirmed, setConfirmed] = useState<EventTicket | null>(null);
  const [confirmedSeats, setConfirmedSeats] = useState<number | null>(null);
  const [joinedWaitlist, setJoinedWaitlist] = useState(false);

  useEffect(() => {
    let cancelled = false;
    if (event.capacity == null) return;
    getEventOccupancy(event.id)
      .then((occ) => {
        if (!cancelled) setConfirmedSeats(occ.confirmed + occ.pending);
      })
      .catch(() => {});
    return () => { cancelled = true; };
  }, [event.id, event.capacity]);

  const soldOut = event.capacity != null && confirmedSeats != null && confirmedSeats >= event.capacity;

  async function handleSubmit(e: React.FormEvent, waitlist = false) {
    e.preventDefault();
    if (!user) return;
    setSubmitting(true);
    setError(null);
    try {
      const ticket = await purchaseTicket(
        {
          eventId: event.id,
          eventSlug: event.slug,
          eventTitle: event.title,
          eventDate: event.date,
          eventLocation: event.location,
          restaurantSlug: event.restaurantSlug,
          restaurantName: event.restaurantName,
          quantity,
          unitPrice,
          isFree,
          mode,
          buyerName: name,
          buyerEmail: email,
          buyerPhone: phone,
        },
        user.id,
        waitlist
      );
      setJoinedWaitlist(waitlist);
      setConfirmed(ticket);
      fetch("/api/ticket-email", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ticketId: ticket.id }),
      }).catch(() => {});
    } catch (err) {
      setError(err instanceof Error ? err.message : "Errore durante l'acquisto");
    } finally {
      setSubmitting(false);
    }
  }

  if (confirmed) {
    return (
      <aside className="booking-panel" aria-label="Richiesta confermata">
        <div className="booking-confirmed" style={{ padding: 0 }}>
          <div className="booking-confirmed__icon" aria-hidden="true">{joinedWaitlist ? "📋" : "⏳"}</div>
          <p className="eyebrow">{joinedWaitlist ? "Iscritto alla lista d'attesa" : "Richiesta inviata"}</p>
          <h1>{confirmed.eventTitle}</h1>
          <p className="booking-confirmed__ref">{confirmed.ticketRef}</p>
          <div className="booking-confirmed__details">
            <span>{confirmed.quantity} {confirmed.quantity === 1 ? "posto" : "posti"}</span>
            <span>·</span>
            <span>Nessun pagamento in app</span>
          </div>
          <p className="booking-confirmed__note">
            {joinedWaitlist
              ? <>L&apos;evento è al completo: sei in lista d&apos;attesa. Se si libera un posto il locale ti contatterà a <strong>{confirmed.buyerEmail}</strong>.</>
              : <>Il locale confermerà la tua presenza a breve. Riceverai una conferma a <strong>{confirmed.buyerEmail}</strong>.</>}
          </p>
          <div className="booking-confirmed__actions">
            <button type="button" className="clay-button clay-button--primary" onClick={() => downloadTicket(confirmed)}>
              Scarica richiesta
            </button>
            <ClayLink href="/profile/eventi" variant="secondary">I miei eventi</ClayLink>
          </div>
        </div>
      </aside>
    );
  }

  return (
    <aside className="booking-panel" id="biglietti" aria-label="Prenota il tuo posto">
      <div className="bp-header">
        <p className="eyebrow">{soldOut ? "Sold out" : "Prenotazione senza pagamento"}</p>
        <p className="bp-social-proof">{event.date} · {event.location}</p>
        {soldOut ? (
          <p className="bp-sold-out-note">
            Tutti i posti sono già stati richiesti. Iscriviti alla lista d&apos;attesa: se si libera un posto il locale ti contatta.
          </p>
        ) : (
          <p className="bp-cancel-note">Si prega gentilmente di disdire con almeno un&apos;ora di anticipo, qualora non si potesse più essere presenti.</p>
        )}
      </div>

      <div>
        <p className="bp-label-text">Posti richiesti</p>
        <div className="bp-guests">
          <button
            type="button"
            className="bp-guests__btn"
            onClick={() => setQuantity((q) => Math.max(1, q - 1))}
            aria-label="Riduci"
            disabled={quantity <= 1}
          >
            −
          </button>
          <span className="bp-guests__count">
            {quantity} {quantity === 1 ? "posto" : "posti"}
          </span>
          <button
            type="button"
            className="bp-guests__btn"
            onClick={() => setQuantity((q) => Math.min(10, q + 1))}
            aria-label="Aumenta"
            disabled={quantity >= 10}
          >
            +
          </button>
        </div>
      </div>

      <p className="bp-social-proof" style={{ marginTop: "-0.5rem" }}>
        Nessun pagamento in app: il locale confermerà la tua presenza. Eventuale pagamento in loco.
      </p>

      {user ? (
        <form onSubmit={(e) => handleSubmit(e, soldOut)} style={{ display: "flex", flexDirection: "column", gap: "0.75rem" }}>
          <label className="bp-label">
            Nome completo
            <input value={name} onChange={(e) => setName(e.target.value)} required placeholder="Mario Rossi" />
          </label>
          <label className="bp-label">
            Email
            <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required placeholder="mario@email.com" />
          </label>
          <label className="bp-label">
            Telefono <span style={{ fontWeight: 400 }}>(facoltativo)</span>
            <input type="tel" value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="+39 333 000 0000" />
          </label>

          {error && <div className="auth-error" role="alert">{error}</div>}

          <button type="submit" className="clay-button clay-button--primary bp-cta" disabled={submitting}>
            {submitting ? "Elaborazione…" : soldOut ? "Iscriviti alla lista d'attesa" : "Richiedi il tuo posto"}
          </button>
        </form>
      ) : (
        <Link
          href={`/login?from=${encodeURIComponent(`/events/${event.slug}`)}`}
          className="clay-button clay-button--primary bp-cta"
        >
          Accedi per continuare
        </Link>
      )}

      <div className="bp-trust">
        <span>✓ Nessun pagamento in app</span>
        <span>✓ Ricevuta via email</span>
      </div>
    </aside>
  );
}
