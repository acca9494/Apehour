"use client";

import { Fragment, useEffect, useState } from "react";
import { useAuth } from "@/lib/auth/context";
import { getMyRestaurant, type RestaurantRow } from "@/lib/restaurants/service";
import { slugify, todayInputValue } from "@/lib/utils";
import { CalendarDropdown } from "@/components/ui/calendar-dropdown";
import { ImageUploadField } from "@/components/ui/image-upload-field";
import { ImageGalleryUploadField } from "@/components/ui/image-gallery-upload-field";
import {
  listMyEvents,
  upsertEvent,
  deleteEvent,
  getParticipantsForEvent,
  getEventOccupancy,
  type EventInput,
  type EventOccupancy,
} from "@/lib/events/service";
import {
  getEventParticipants,
  updateTicketRequestStatus,
  type EventParticipant,
} from "@/lib/tickets/service";
import type { EventItem } from "@/lib/data/events";
import { Modal } from "@/components/ui/modal";

const CATEGORIES = [
  "Festival", "Musica Live", "DJ Set", "Degustazione", "Speciale", "Cocktail",
  "Aperitivo", "Karaoke", "Quiz Night", "Silent Disco", "Stand-up Comedy", "Vinyl Night", "Workshop",
];

// Stesse città usate dal filtro pubblico in /events — devono corrispondere
// esattamente, altrimenti un evento sparisce dal filtro senza errore.
const CITIES = ["Roma", "Ostia", "Fregene", "Ladispoli"];

type EditingEvent = EventInput & { id: string | null };

function emptyEvent(): EditingEvent {
  return {
    id: null,
    title: "",
    eventDate: "",
    eventEndDate: "",
    startTime: "18:00",
    location: "",
    image: "",
    gallery: [],
    category: CATEGORIES[0]!,
    description: "",
    slug: "",
    capacity: null,
  };
}

// Il campo "location" è "Città" o "Città, Zona" — separiamo le due parti per il form.
function splitLocation(location: string): { city: string; zone: string } {
  const [first, ...rest] = location.split(",");
  const city = first?.trim() ?? "";
  return { city: CITIES.includes(city) ? city : CITIES[0]!, zone: rest.join(",").trim() };
}

export function EventsManager() {
  const { user } = useAuth();
  const [restaurant, setRestaurant] = useState<RestaurantRow | null>(null);
  const [events, setEvents] = useState<EventItem[]>([]);
  const [participants, setParticipants] = useState<Record<string, number>>({});
  const [occupancy, setOccupancy] = useState<Record<string, EventOccupancy>>({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [editing, setEditing] = useState<EditingEvent | null>(null);
  const [eventDate, setEventDate] = useState(todayInputValue());
  const [eventEndDate, setEventEndDate] = useState("");
  const [eventTime, setEventTime] = useState("18:00");
  const [eventCity, setEventCity] = useState(CITIES[0]!);
  const [eventZone, setEventZone] = useState("");
  const [expandedEventId, setExpandedEventId] = useState<string | null>(null);
  const [viewingList, setViewingList] = useState<EventParticipant[]>([]);
  const [viewingLoading, setViewingLoading] = useState(false);
  const [updatingId, setUpdatingId] = useState<string | null>(null);
  const [decliningId, setDecliningId] = useState<string | null>(null);
  const [declineMessage, setDeclineMessage] = useState("");
  const [formError, setFormError] = useState<string | null>(null);
  const [deleteTarget, setDeleteTarget] = useState<EventItem | null>(null);
  const [deleteStep, setDeleteStep] = useState<1 | 2>(1);
  const [deleting, setDeleting] = useState(false);

  async function load() {
    if (!user) return;
    setLoading(true);
    try {
      const r = await getMyRestaurant(user.id);
      setRestaurant(r);
      if (r) {
        const evs = await listMyEvents(r.id);
        setEvents(evs);
        const counts = await Promise.all(evs.map((e) => getParticipantsForEvent(e.id)));
        setParticipants(Object.fromEntries(evs.map((e, i) => [e.id, counts[i]!])));
        const occ = await Promise.all(evs.map((e) => getEventOccupancy(e.id)));
        setOccupancy(Object.fromEntries(evs.map((e, i) => [e.id, occ[i]!])));
      }
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => { load(); }, [user]); // eslint-disable-line react-hooks/exhaustive-deps

  function openNew() {
    if (!restaurant) return;
    setEditing(emptyEvent());
    setEventDate(todayInputValue());
    setEventEndDate("");
    setEventTime("18:00");
    setEventCity(CITIES[0]!);
    setEventZone("");
    setFormError(null);
  }

  function openEdit(e: EventItem) {
    const { city, zone } = splitLocation(e.location);
    setEventCity(city);
    setEventZone(zone);
    const date = e.eventDateRaw ?? "";
    const endDate = e.eventEndDateRaw ?? "";
    const time = (e.startTimeRaw ?? "18:00").slice(0, 5);
    setEditing({
      id: e.id,
      title: e.title,
      eventDate: date,
      eventEndDate: endDate,
      startTime: time,
      location: e.location,
      image: e.image,
      gallery: e.gallery ?? [],
      category: e.category,
      description: e.description,
      slug: e.slug,
      capacity: e.capacity ?? null,
    });
    setEventDate(date || todayInputValue());
    setEventEndDate(endDate);
    setEventTime(time);
    setFormError(null);
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!user || !restaurant || !editing) return;
    if (!editing.title.trim() || !eventDate || !editing.image) {
      setFormError("Compila titolo, data e immagine di copertina: senza questi campi l'evento non può essere creato.");
      return;
    }
    setFormError(null);
    setSaving(true);
    try {
      const slug = editing.slug || slugify(editing.title);
      const location = eventZone.trim() ? `${eventCity}, ${eventZone.trim()}` : eventCity;
      await upsertEvent(editing.id, { ...editing, slug, location, eventDate, eventEndDate, startTime: eventTime }, restaurant.id);
      await load();
      setEditing(null);
    } finally {
      setSaving(false);
    }
  }

  function handleDelete(e: EventItem) {
    setDeleteTarget(e);
    setDeleteStep(1);
  }

  async function confirmDeleteEvent() {
    if (!deleteTarget) return;
    setDeleting(true);
    try {
      await deleteEvent(deleteTarget.id);
      await load();
      setDeleteTarget(null);
      setDeleteStep(1);
    } finally {
      setDeleting(false);
    }
  }

  async function toggleRequests(e: EventItem) {
    if (expandedEventId === e.id) {
      setExpandedEventId(null);
      return;
    }
    setExpandedEventId(e.id);
    setDecliningId(null);
    setViewingLoading(true);
    try {
      setViewingList(await getEventParticipants(e.id));
    } finally {
      setViewingLoading(false);
    }
  }

  async function refreshCount(eventId: string) {
    const [counts, occ] = await Promise.all([getParticipantsForEvent(eventId), getEventOccupancy(eventId)]);
    setParticipants((prev) => ({ ...prev, [eventId]: counts }));
    setOccupancy((prev) => ({ ...prev, [eventId]: occ }));
  }

  async function handleAccept(id: string) {
    setUpdatingId(id);
    try {
      await updateTicketRequestStatus(id, "confirmed");
      setViewingList((prev) => prev.map((p) => (p.id === id ? { ...p, status: "confirmed" } : p)));
      if (expandedEventId) await refreshCount(expandedEventId);
      // Fire-and-forget: non deve bloccare l'interfaccia se l'email fallisce.
      fetch("/api/ticket-confirm-email", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ticketId: id }),
      }).catch(() => {});
    } finally {
      setUpdatingId(null);
    }
  }

  function startDecline(id: string) {
    setDecliningId(id);
    setDeclineMessage("");
  }

  async function confirmDecline(id: string) {
    setUpdatingId(id);
    try {
      await updateTicketRequestStatus(id, "cancelled");
      // Fire-and-forget: non deve bloccare l'interfaccia se l'email fallisce.
      fetch("/api/ticket-decline-email", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ticketId: id, message: declineMessage }),
      }).catch(() => {});
      setViewingList((prev) => prev.map((p) => (p.id === id ? { ...p, status: "cancelled" } : p)));
      if (expandedEventId) await refreshCount(expandedEventId);
    } finally {
      setUpdatingId(null);
      setDecliningId(null);
      setDeclineMessage("");
    }
  }

  if (loading) {
    return <div className="dash-loading">Caricamento eventi…</div>;
  }

  return (
    <div className="avail-manager">
      <div className="dashboard-page-header">
        <p className="eyebrow">Eventi</p>
        <h1>Crea i tuoi eventi</h1>
        <p>Pubblica un evento con tutti i dettagli: apparirà nella pagina Eventi del sito.</p>
      </div>

      <div className="avail-summary-bar">
        <div className="avail-summary-item">
          <strong>{events.length}</strong>
          <span>Eventi pubblicati</span>
        </div>
        <button type="button" className="clay-button clay-button--primary avail-save-btn" onClick={openNew} disabled={!restaurant}>
          + Nuovo evento
        </button>
      </div>

      {editing && (
        <div className="dash-card" style={{ padding: "1.5rem", marginBottom: "1.5rem" }}>
          <h3 style={{ marginBottom: "1rem" }}>{editing.id ? "Modifica evento" : "Nuovo evento"}</h3>
          <form onSubmit={handleSave} style={{ display: "flex", flexDirection: "column", gap: "0.9rem", maxWidth: 520 }}>
            <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem" }}>
              Titolo evento
              <input
                value={editing.title}
                onChange={(e) => setEditing({ ...editing, title: e.target.value })}
                placeholder="Es. Sunset Jazz & Spritz"
                required
              />
            </label>
            <div style={{ display: "flex", gap: "0.75rem", alignItems: "flex-end", flexWrap: "wrap" }}>
              <div>
                <span className="auth-form__label" style={{ display: "block", marginBottom: "0.5rem" }}>
                  Data <span style={{ fontWeight: 400, textTransform: "none" }}>(clicca due giorni per un intervallo)</span>
                </span>
                <CalendarDropdown
                  compact
                  value={eventDate}
                  onChange={setEventDate}
                  rangeEnd={eventEndDate}
                  onRangeEndChange={setEventEndDate}
                />
              </div>
              <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem" }}>
                Ora
                <input type="time" value={eventTime} onChange={(e) => setEventTime(e.target.value)} required />
              </label>
            </div>
            <div style={{ display: "flex", gap: "0.75rem", flexWrap: "wrap" }}>
              <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem" }}>
                Città
                <select value={eventCity} onChange={(e) => setEventCity(e.target.value)} required>
                  {CITIES.map((c) => <option key={c} value={c}>{c}</option>)}
                </select>
              </label>
              <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem", flex: 1 }}>
                Zona <span style={{ fontWeight: 400, textTransform: "none" }}>(facoltativo)</span>
                <input
                  value={eventZone}
                  onChange={(e) => setEventZone(e.target.value)}
                  placeholder="Es. Trastevere"
                />
              </label>
            </div>
            <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem", maxWidth: 220 }}>
              Capienza <span style={{ fontWeight: 400, textTransform: "none" }}>(facoltativo)</span>
              <input
                type="number"
                min={1}
                value={editing.capacity ?? ""}
                onChange={(e) => setEditing({ ...editing, capacity: e.target.value ? Number(e.target.value) : null })}
                placeholder="Es. 50"
              />
              <span style={{ fontSize: "0.75rem", opacity: 0.6, fontWeight: 400 }}>
                Posti totali. Lascia vuoto per nessun limite — superata la capienza l&apos;evento mostra &ldquo;Sold out&rdquo; con lista d&apos;attesa.
              </span>
            </label>
            <ImageUploadField
              label="Immagine evento (copertina)"
              value={editing.image}
              onChange={(dataUrl) => setEditing({ ...editing, image: dataUrl })}
            />
            <ImageGalleryUploadField
              label="Galleria (facoltativa) — altre foto mostrate nella pagina evento"
              value={editing.gallery ?? []}
              onChange={(urls) => setEditing({ ...editing, gallery: urls })}
            />
            <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem" }}>
              Categoria
              <select value={editing.category} onChange={(e) => setEditing({ ...editing, category: e.target.value })}>
                {CATEGORIES.map((c) => <option key={c} value={c}>{c}</option>)}
              </select>
            </label>
            <label className="auth-form__label" style={{ display: "flex", flexDirection: "column", gap: "0.35rem" }}>
              Descrizione
              <textarea
                value={editing.description}
                onChange={(e) => setEditing({ ...editing, description: e.target.value })}
                rows={3}
                placeholder="Racconta l'evento in poche righe…"
                required
              />
            </label>

            <div>
              <span className="auth-form__label" style={{ display: "block", marginBottom: "0.5rem" }}>Come si accede all&apos;evento</span>
              <div
                style={{
                  padding: "0.7rem 0.85rem",
                  border: "1.5px solid var(--border, #e5e3dc)",
                  borderRadius: 12,
                  background: "var(--gold-soft, #fbeed3)",
                }}
              >
                <span style={{ display: "block", fontWeight: 700, fontSize: "0.9rem" }}>Prenotazione (waitlist)</span>
                <span style={{ display: "block", fontSize: "0.78rem", opacity: 0.75 }}>
                  Nessun pagamento in app: il cliente richiede un posto, tu confermi la sua presenza. In questa fase i biglietti a pagamento non sono ancora disponibili.
                </span>
              </div>
            </div>

            {formError && (
              <p style={{ color: "#c0392b", fontSize: "0.85rem", fontWeight: 600, margin: 0 }}>{formError}</p>
            )}

            <div style={{ display: "flex", gap: "0.6rem" }}>
              <button type="submit" className="mreg__btn mreg__btn--primary" disabled={saving}>
                {saving ? "Salvataggio…" : "Salva evento"}
              </button>
              <button type="button" className="booking3-back" onClick={() => setEditing(null)}>Annulla</button>
            </div>
          </form>
        </div>
      )}

      <div className="dash-table-card">
        {events.length === 0 ? (
          <div className="dash-empty">
            <p>Nessun evento creato finora.</p>
          </div>
        ) : (
          <table className="dash-table">
            <thead>
              <tr>
                <th>Evento</th>
                <th>Data</th>
                <th>Categoria</th>
                <th>Accesso</th>
                <th>Richieste</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              {events.map((e) => {
                const occ = occupancy[e.id];
                const occupied = (occ?.confirmed ?? 0) + (occ?.pending ?? 0);
                const isSoldOut = e.capacity != null && occupied >= e.capacity;
                return (
                <Fragment key={e.id}>
                  <tr>
                    <td><span className="dash-table__name">{e.title}</span></td>
                    <td className="dash-table__muted">{e.date}</td>
                    <td className="dash-table__muted">{e.category}</td>
                    <td className="dash-table__muted">{e.price}</td>
                    <td className="dash-table__center">
                      {participants[e.id] ?? 0}
                      {e.capacity != null && (
                        <span className={`dash-badge${isSoldOut ? " dash-badge--cancelled" : " dash-badge--pending"}`} style={{ marginLeft: "0.4rem" }}>
                          {isSoldOut ? "Sold out" : `${occupied}/${e.capacity}`}
                        </span>
                      )}
                      {(occ?.waitlist ?? 0) > 0 && (
                        <span className="dash-badge" style={{ marginLeft: "0.4rem" }}>{occ!.waitlist} in lista d&apos;attesa</span>
                      )}
                    </td>
                    <td>
                      <div style={{ display: "flex", gap: "0.4rem", justifyContent: "flex-end" }}>
                        <button
                          type="button"
                          className={`mbk-action-btn${expandedEventId === e.id ? " is-active" : ""}`}
                          onClick={() => toggleRequests(e)}
                        >
                          Gestisci richieste{expandedEventId === e.id ? " ▲" : " ▼"}
                        </button>
                        <button type="button" className="mbk-action-btn" onClick={() => openEdit(e)}>Modifica</button>
                        <button type="button" className="dash-action-btn dash-action-btn--reject" onClick={() => handleDelete(e)}>Elimina</button>
                      </div>
                    </td>
                  </tr>
                  {expandedEventId === e.id && (
                    <tr>
                      <td colSpan={6} style={{ background: "var(--bg-2, #FAFAF7)", padding: 0 }}>
                        <div className="event-requests-panel">
                          {viewingLoading ? (
                            <p className="dash-empty">Caricamento…</p>
                          ) : viewingList.length === 0 ? (
                            <p className="dash-empty">Nessuna richiesta ancora per questo evento.</p>
                          ) : (
                            <div style={{ display: "flex", flexDirection: "column", gap: "0.6rem" }}>
                              {viewingList.map((p) => (
                                <div key={p.id} className="event-requests-panel__row">
                                  <div style={{ minWidth: 0 }}>
                                    <strong style={{ display: "block", fontSize: "0.9rem" }}>{p.buyerName}</strong>
                                    <span style={{ display: "block", fontSize: "0.8rem", opacity: 0.7 }}>{p.buyerEmail}</span>
                                    {p.buyerPhone && <span style={{ display: "block", fontSize: "0.8rem", opacity: 0.7 }}>{p.buyerPhone}</span>}
                                    <span style={{ display: "block", fontSize: "0.78rem", opacity: 0.55, marginTop: "0.2rem" }}>
                                      {p.quantity} {p.quantity === 1 ? "posto" : "posti"} · {p.ticketRef}
                                    </span>
                                  </div>
                                  <div style={{ display: "flex", alignItems: "center", gap: "0.5rem", flexShrink: 0, flexWrap: "wrap", justifyContent: "flex-end" }}>
                                    <span className={`dash-badge dash-badge--${p.status === "confirmed" ? "confirmed" : p.status === "cancelled" ? "cancelled" : "pending"}`}>
                                      {p.status === "confirmed" ? "Confermata" : p.status === "cancelled" ? "Annullata" : p.status === "waitlist" ? "Lista d'attesa" : "In attesa"}
                                    </span>
                                    {p.buyerPhone && (
                                      <a href={`tel:${p.buyerPhone}`} className="mbk-action-btn">📞 Chiama</a>
                                    )}
                                    {p.status === "waitlist" && (
                                      <button
                                        type="button"
                                        className="dash-action-btn dash-action-btn--confirm"
                                        disabled={updatingId === p.id}
                                        onClick={() => handleAccept(p.id)}
                                      >
                                        {updatingId === p.id ? "…" : "Accetta dalla lista"}
                                      </button>
                                    )}
                                    {p.status === "pending" && (
                                      <>
                                        <button
                                          type="button"
                                          className="dash-action-btn dash-action-btn--confirm"
                                          disabled={updatingId === p.id}
                                          onClick={() => handleAccept(p.id)}
                                        >
                                          {updatingId === p.id ? "…" : "Accetta"}
                                        </button>
                                        <button
                                          type="button"
                                          className="dash-action-btn dash-action-btn--reject"
                                          disabled={updatingId === p.id}
                                          onClick={() => startDecline(p.id)}
                                        >
                                          Disdici
                                        </button>
                                      </>
                                    )}
                                  </div>
                                  {decliningId === p.id && (
                                    <div className="event-requests-panel__decline">
                                      <textarea
                                        value={declineMessage}
                                        onChange={(ev) => setDeclineMessage(ev.target.value)}
                                        placeholder="Scrivi un messaggio per il cliente (facoltativo) — es. motivo, data alternativa…"
                                        rows={2}
                                        maxLength={500}
                                      />
                                      <div style={{ display: "flex", gap: "0.5rem", justifyContent: "flex-end" }}>
                                        <button type="button" className="mbk-action-btn" onClick={() => setDecliningId(null)}>Annulla</button>
                                        <button
                                          type="button"
                                          className="dash-action-btn dash-action-btn--reject"
                                          disabled={updatingId === p.id}
                                          onClick={() => confirmDecline(p.id)}
                                        >
                                          {updatingId === p.id ? "…" : "Invia e disdici"}
                                        </button>
                                      </div>
                                    </div>
                                  )}
                                </div>
                              ))}
                            </div>
                          )}
                        </div>
                      </td>
                    </tr>
                  )}
                </Fragment>
              );
              })}
            </tbody>
          </table>
        )}
      </div>

      <Modal
        open={!!deleteTarget}
        onClose={() => { setDeleteTarget(null); setDeleteStep(1); }}
        title={deleteStep === 1 ? "Eliminare l'evento?" : "Sei sicuro?"}
      >
        {deleteTarget && (
          <div style={{ display: "flex", flexDirection: "column", gap: "1rem" }}>
            {deleteStep === 1 ? (
              <>
                <p style={{ margin: 0, fontSize: "0.92rem" }}>
                  {(participants[deleteTarget.id] ?? 0) > 0
                    ? <>"{deleteTarget.title}" ha <strong>{participants[deleteTarget.id]}</strong> {participants[deleteTarget.id] === 1 ? "richiesta" : "richieste"} di prenotazione collegate. Eliminando l'evento, verranno cancellate per sempre insieme ad esso.</>
                    : <>Eliminare &ldquo;{deleteTarget.title}&rdquo;?</>}
                </p>
                <div style={{ display: "flex", gap: "0.6rem", justifyContent: "flex-end" }}>
                  <button type="button" className="mbk-action-btn" onClick={() => setDeleteTarget(null)}>Annulla</button>
                  <button type="button" className="dash-action-btn dash-action-btn--reject" onClick={() => setDeleteStep(2)}>Continua</button>
                </div>
              </>
            ) : (
              <>
                <p style={{ margin: 0, fontSize: "0.95rem", fontWeight: 700, color: "#c0392b" }}>
                  Sei sicuro? L'operazione non si può annullare.
                </p>
                <div style={{ display: "flex", gap: "0.6rem", justifyContent: "flex-end" }}>
                  <button type="button" className="mbk-action-btn" onClick={() => setDeleteStep(1)}>Indietro</button>
                  <button
                    type="button"
                    className="dash-action-btn dash-action-btn--reject"
                    style={{ background: "#c0392b", color: "#fff", borderColor: "#c0392b" }}
                    disabled={deleting}
                    onClick={confirmDeleteEvent}
                  >
                    {deleting ? "Eliminazione…" : "Elimina definitivamente"}
                  </button>
                </div>
              </>
            )}
          </div>
        )}
      </Modal>
    </div>
  );
}
