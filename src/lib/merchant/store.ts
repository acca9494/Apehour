// ─────────────────────────────────────────────────────────────────────────────
//  Merchant localStorage store (mock — sostituire con Supabase)
//  Gestisce: config locale, tavoli, disponibilità override, impostazioni caparra
// ─────────────────────────────────────────────────────────────────────────────

export type TableStatus = "active" | "inactive";

export interface MerchantTable {
  id: string;
  name: string;      // es. "Tavolo 1", "Terrazza A"
  capacity: number;
  zone: string;      // es. "Interno", "Esterno", "Terrazza"
  status: TableStatus;
  x: number;         // posizione libera in sala, px
  y: number;
  width: number;     // dimensione libera, px
  height: number;
}

export type DayKey = "lun" | "mar" | "mer" | "gio" | "ven" | "sab" | "dom";

export interface SlotConfig {
  id: string;
  time: string;
  label: string;
  totalSeats: number;
  discount?: number;
  active: boolean;
}

export interface DayConfig {
  day: DayKey;
  label: string;
  open: boolean;
  slots: SlotConfig[];
}

export interface DepositSettings {
  required: boolean;
  amount: number;        // in euro
  perPerson: boolean;    // true = per persona, false = fisso
  policy: string;
}

export type ApeType = "vespa-sprint" | "ape-plus" | "bombo-queen";

export interface MerchantOffer {
  id: string;
  title: string;
  description: string;
  discount: number;
  apeType?: ApeType;
  slotIds: string[]; // id degli slot di disponibilità a cui si applica l'offerta
  image?: string;     // immagine propria della promozione (es. catalogo prodotti). Assente = usa la cover del locale
  gallery?: string[]; // altre immagini, mostrate nella pagina di dettaglio promozione
}

export interface OpeningHoursRow {
  day: string;    // es. "Lun - Ven", "Sab - Dom"
  hours: string;  // es. "17:30 - 23:30", "Chiuso"
}

export interface VenueSettings {
  restaurantId: string;
  name: string;
  description: string;
  address: string;
  city: string;
  phone: string;
  email: string;
  website?: string;
  websiteLabel?: string;
  instagram?: string;
  instagram2?: string;
  instagram2Label?: string;
  facebook?: string;
  videoUrl?: string;
  heroImage: string;
  deposit: DepositSettings;
  legalName?: string;   // ragione sociale (può differire dal nome pubblico del locale)
  vatNumber?: string;   // partita IVA / codice fiscale, per fatturazione
  iban?: string;        // per pagamenti/commissioni future
  pec?: string;         // per fatturazione elettronica
  sdiCode?: string;     // per fatturazione elettronica
  openingHours: OpeningHoursRow[];
  aperitivoHours?: string;      // fascia aperitivo (es. "18:30 - 20:30"), mostrata accanto agli orari normali
  tags: string[];
  cuisine: string;              // categoria/tipo di locale (es. "Spritz Bar", "Wine Bar")
  maxCapacity?: number;         // coperti massimi
  menuUrl?: string;             // link a carta/menu (PDF o pagina esterna)
  cancellationPolicy?: string;  // testo libero mostrato ai clienti
  paymentMethods: string[];     // es. ["contanti", "carta", "satispay"]
  accessibilityTags: string[];  // es. ["parcheggio", "accesso_disabili"]
}

// ── Keys localStorage ────────────────────────────────────────────────────────

function settingsKey(uid: string)     { return `appape_merchant_settings_${uid}`; }

// ── Default data (demo account: Spritz Brera rst-001) ───────────────────────

const DEFAULT_SETTINGS: VenueSettings = {
  restaurantId: "rst-001",
  name: "Spritz Brera",
  description:
    "Il punto di riferimento per l'aperitivo nel cuore di Brera. Spritz artigianali, cicchetti d'autore e lista di vini naturali.",
  address: "Via Solferino 22, Milano",
  city: "Milano",
  phone: "+39 02 1234567",
  email: "info@spritzbrera.it",
  website: "https://spritzbrera.it",
  instagram: "@spritzbrera",
  videoUrl: "",
  heroImage:
    "https://images.unsplash.com/photo-1555396273-367ea4eb4db5?auto=format&fit=crop&w=1600&q=80",
  openingHours: [],
  tags: [],
  cuisine: "Spritz Bar",
  paymentMethods: [],
  accessibilityTags: [],
  deposit: {
    required: false,
    amount: 5,
    perPerson: true,
    policy: "La caparra viene trattenuta in caso di no-show senza preavviso.",
  },
};

// ── Venue Settings ───────────────────────────────────────────────────────────

export function getVenueSettings(userId: string): VenueSettings {
  try {
    const raw = localStorage.getItem(settingsKey(userId));
    return raw ? (JSON.parse(raw) as VenueSettings) : DEFAULT_SETTINGS;
  } catch {
    return DEFAULT_SETTINGS;
  }
}

export function saveVenueSettings(settings: VenueSettings, userId: string): void {
  localStorage.setItem(settingsKey(userId), JSON.stringify(settings));
}
