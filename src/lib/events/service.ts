import { createClient } from "@/lib/supabase/client";
import type { EventItem } from "@/lib/data/events";

interface EventRow {
  id: string;
  restaurant_id: string;
  title: string;
  slug: string;
  category: string;
  description: string | null;
  image_url: string | null;
  gallery_urls: string[] | null;
  event_date: string;
  event_end_date: string | null;
  start_time: string;
  location: string;
  ticket_mode: "paid" | "free" | "waitlist";
  price_label: string;
  bees_reward: number;
  capacity: number | null;
  is_active: boolean;
  booking_phone: string | null;
  restaurants: { slug: string; name: string } | null;
}

const SELECT_WITH_RESTAURANT = "*, restaurants(slug, name)";

function formatDayLabel(iso: string, withMonth = true): string {
  const opts: Intl.DateTimeFormatOptions = withMonth
    ? { weekday: "short", day: "numeric", month: "short" }
    : { day: "numeric" };
  const label = new Date(iso + "T00:00:00").toLocaleDateString("it-IT", opts);
  return `${label.charAt(0).toUpperCase()}${label.slice(1)}`;
}

export function formatEventDateLabel(eventDate: string, eventEndDate: string | null, startTime: string): string {
  const isRange = eventEndDate && eventEndDate !== eventDate;
  const dateLabel = isRange
    ? `Dal ${formatDayLabel(eventDate, false)} al ${formatDayLabel(eventEndDate)}`
    : formatDayLabel(eventDate);
  return `${dateLabel} · ${startTime.slice(0, 5)}`;
}

function mapRow(row: EventRow, restaurant?: { slug: string; name: string }): EventItem {
  const rest = restaurant ?? row.restaurants;
  return {
    id: row.id,
    slug: row.slug,
    title: row.title,
    date: formatEventDateLabel(row.event_date, row.event_end_date, row.start_time),
    location: row.location,
    image: row.image_url ?? "",
    gallery: row.gallery_urls ?? [],
    category: row.category,
    price: row.price_label,
    ticketMode: row.ticket_mode,
    bees: row.bees_reward,
    description: row.description ?? "",
    restaurantSlug: rest?.slug ?? "",
    restaurantName: rest?.name ?? "",
    eventDateRaw: row.event_date,
    eventEndDateRaw: row.event_end_date,
    startTimeRaw: row.start_time,
    capacity: row.capacity,
    bookingPhone: row.booking_phone,
  };
}

export interface EventInput {
  title: string;
  eventDate: string;
  eventEndDate?: string;
  startTime: string;
  location: string;
  image: string;
  gallery?: string[];
  category: string;
  description: string;
  slug: string;
  capacity?: number | null;
}

export async function listMyEvents(restaurantId: string): Promise<EventItem[]> {
  const supabase = createClient();
  const { data, error } = await supabase
    .from("events")
    .select(SELECT_WITH_RESTAURANT)
    .eq("restaurant_id", restaurantId)
    .order("event_date", { ascending: true });
  if (error) throw new Error(error.message);
  return ((data ?? []) as unknown as EventRow[]).map((r) => mapRow(r));
}

export async function upsertEvent(id: string | null, input: EventInput, restaurantId: string): Promise<void> {
  const supabase = createClient();
  const payload = {
    restaurant_id: restaurantId,
    title: input.title,
    slug: input.slug,
    category: input.category,
    description: input.description,
    image_url: input.image,
    gallery_urls: input.gallery ?? [],
    event_date: input.eventDate,
    event_end_date: input.eventEndDate || null,
    start_time: input.startTime,
    location: input.location,
    ticket_mode: "waitlist" as const,
    price_label: "Su prenotazione",
    bees_reward: 20,
    capacity: input.capacity ?? null,
  };

  if (id) {
    const { error } = await supabase.from("events").update(payload).eq("id", id);
    if (error) throw new Error(error.message);
  } else {
    const { error } = await supabase.from("events").insert(payload);
    if (error) throw new Error(error.message);
  }
}

export async function deleteEvent(id: string): Promise<void> {
  const supabase = createClient();
  const { error } = await supabase.from("events").delete().eq("id", id);
  if (error) throw new Error(error.message);
}

// Nota: niente embedding "events.restaurants(...)" per il pubblico — quel join
// passa comunque dalla tabella restaurants, che non ha più una policy SELECT
// pubblica (per non esporre iban/vat_number/legal_name). Il locale va letto
// separatamente dalla vista pubblica restaurants_public.
async function attachRestaurants(rows: EventRow[]): Promise<EventItem[]> {
  if (rows.length === 0) return [];
  const supabase = createClient();
  const restaurantIds = [...new Set(rows.map((r) => r.restaurant_id))];
  const { data: restaurants, error } = await supabase
    .from("restaurants_public")
    .select("id, slug, name")
    .in("id", restaurantIds);
  if (error) throw new Error(error.message);
  const byId = new Map((restaurants ?? []).map((r) => [r.id as string, { slug: r.slug as string, name: r.name as string }]));
  return rows.map((row) => mapRow(row, byId.get(row.restaurant_id)));
}

export async function getAllActiveEvents(): Promise<EventItem[]> {
  const supabase = createClient();
  const today = new Date().toISOString().slice(0, 10);
  const { data, error } = await supabase
    .from("events")
    .select("*")
    .eq("is_active", true)
    // Non mostrare eventi già passati: valido se l'evento finisce oggi o dopo
    // (o, per eventi senza intervallo, se la data stessa è oggi o dopo).
    .or(`event_end_date.gte.${today},and(event_end_date.is.null,event_date.gte.${today})`)
    .order("event_date", { ascending: true });
  if (error) throw new Error(error.message);
  return attachRestaurants((data ?? []) as EventRow[]);
}

export function isEventPast(eventDateRaw?: string, eventEndDateRaw?: string | null): boolean {
  if (!eventDateRaw) return false;
  const today = new Date().toISOString().slice(0, 10);
  const lastDay = eventEndDateRaw ?? eventDateRaw;
  return lastDay < today;
}

export async function getEventBySlug(slug: string): Promise<EventItem | null> {
  const supabase = createClient();
  const { data, error } = await supabase
    .from("events")
    .select("*")
    .eq("slug", slug)
    .maybeSingle();
  if (error) throw new Error(error.message);
  if (!data) return null;
  const [item] = await attachRestaurants([data as EventRow]);
  return item ?? null;
}

export async function getParticipantsForEvent(eventId: string): Promise<number> {
  const supabase = createClient();
  const { data, error } = await supabase
    .from("ticket_requests")
    .select("quantity")
    .eq("event_id", eventId)
    .neq("status", "cancelled");
  if (error) throw new Error(error.message);
  return (data ?? []).reduce((sum, r) => sum + (r.quantity as number), 0);
}

export interface EventOccupancy {
  confirmed: number;
  pending: number;
  waitlist: number;
}

// Posti occupati per stato. "confirmed"+"pending" contano verso la capienza
// (un posto richiesto è comunque tenuto da parte finché il locale non lo
// rifiuta), "waitlist" no — è gente in coda nel caso si liberi un posto.
export async function getEventOccupancy(eventId: string): Promise<EventOccupancy> {
  const supabase = createClient();
  const { data, error } = await supabase
    .from("ticket_requests")
    .select("status, quantity")
    .eq("event_id", eventId)
    .neq("status", "cancelled");
  if (error) throw new Error(error.message);
  const result: EventOccupancy = { confirmed: 0, pending: 0, waitlist: 0 };
  for (const r of data ?? []) {
    const q = r.quantity as number;
    if (r.status === "confirmed") result.confirmed += q;
    else if (r.status === "pending") result.pending += q;
    else if (r.status === "waitlist") result.waitlist += q;
  }
  return result;
}
