import { createClient as createServerClient } from "@/lib/supabase/server";
import { formatEventDateLabel } from "@/lib/events/service";
import { todayInputValue } from "@/lib/utils";

export interface RestaurantEvent {
  id: string;
  slug: string;
  title: string;
  date: string;
  location: string;
  image: string;
  category: string;
  priceLabel: string;
}

// Eventi futuri di UN locale, per la sezione "Prossimi eventi" nella sua
// pagina pubblica (distinta dalla vetrina generale /events con tutti i locali).
export async function getUpcomingEventsForRestaurant(restaurantId: string): Promise<RestaurantEvent[]> {
  const supabase = await createServerClient();
  const { data, error } = await supabase
    .from("events")
    .select("id, slug, title, image_url, event_date, event_end_date, start_time, location, category, price_label")
    .eq("restaurant_id", restaurantId)
    .eq("is_active", true)
    .gte("event_date", todayInputValue())
    .order("event_date", { ascending: true });
  if (error) throw new Error(error.message);
  return (data ?? []).map((row) => ({
    id: row.id,
    slug: row.slug,
    title: row.title,
    date: formatEventDateLabel(row.event_date, row.event_end_date, row.start_time),
    location: row.location,
    image: row.image_url ?? "",
    category: row.category,
    priceLabel: row.price_label,
  }));
}
