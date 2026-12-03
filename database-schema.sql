-- ═══════════════════════════════════════════════════════════════════════════
--  ApeHour — Supabase PostgreSQL Schema
--  Versione: 1.0
--
--  ISTRUZIONI:
--  1. Apri Supabase → SQL Editor
--  2. Incolla e lancia questo file intero (Run All)
--  3. Le policy RLS proteggono i dati automaticamente
--
--  ORDINE DI ESECUZIONE:
--  Extensions → Enums → Tables → Indexes → Functions → Triggers → RLS → Policies → Seed
-- ═══════════════════════════════════════════════════════════════════════════


-- ── EXTENSIONS ──────────────────────────────────────────────────────────────
-- uuid_generate_v4() per le chiavi primarie
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";


-- ── ENUMS ───────────────────────────────────────────────────────────────────
CREATE TYPE user_role       AS ENUM ('cliente', 'commerciante');
CREATE TYPE price_range     AS ENUM ('$$', '$$$', '$$$$');  -- Vespa Sprint / Ape Plus / Bombo Queen
CREATE TYPE booking_status  AS ENUM ('pending', 'confirmed', 'cancelled', 'no_show');
CREATE TYPE payment_status  AS ENUM ('not_required', 'pending', 'paid', 'refunded', 'failed');
CREATE TYPE day_of_week     AS ENUM ('lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom');
CREATE TYPE ticket_mode     AS ENUM ('paid', 'free', 'waitlist');  -- fase pilota: solo 'waitlist' è usato dall'app
CREATE TYPE ticket_status   AS ENUM ('pending', 'confirmed', 'cancelled', 'waitlist');


-- ═══════════════════════════════════════════════════════════════════════════
--  1. PROFILES (estende auth.users di Supabase)
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.profiles (
  id           UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  name         TEXT        NOT NULL,
  phone        TEXT,
  avatar_url   TEXT,
  date_of_birth DATE,       -- facoltativo, es. verifica maggiore età per servizio legato all'alcol
  role         user_role   NOT NULL DEFAULT 'cliente',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE public.profiles IS
  'Dati utente pubblici. Estende auth.users. Ogni utente ha esattamente un profilo.';

-- Indici
CREATE INDEX idx_profiles_role ON public.profiles(role);


-- ═══════════════════════════════════════════════════════════════════════════
--  2. RESTAURANTS
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.restaurants (
  id               UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  owner_id         UUID        NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,

  -- Identità
  name             TEXT        NOT NULL,
  slug             TEXT        NOT NULL UNIQUE,           -- usato nelle URL /restaurants/[slug]
  description      TEXT,
  cuisine          TEXT        NOT NULL,                  -- es. 'Spritz Bar', 'Wine Bar'
  tags             TEXT[]      DEFAULT '{}',              -- es. ['aperitivo', 'rooftop']
  max_capacity     INTEGER,                                -- coperti massimi del locale (fiducia + capienza)
  menu_url         TEXT,        -- link a carta/menu (PDF o pagina esterna)
  cancellation_policy TEXT,     -- testo libero mostrato ai clienti (standard TheFork/OpenTable)
  payment_methods  TEXT[]      DEFAULT '{}',              -- es. ['contanti', 'carta', 'satispay']
  accessibility_tags TEXT[]    DEFAULT '{}',              -- es. ['parcheggio', 'accesso_disabili']

  -- Posizione
  address          TEXT,
  neighborhood     TEXT,
  city             TEXT        NOT NULL,
  country          TEXT        NOT NULL DEFAULT 'IT',
  lat              NUMERIC(9, 6),
  lng              NUMERIC(9, 6),

  -- Contatti
  phone            TEXT,
  website          TEXT,
  website_label    TEXT,        -- testo del bottone, es. "Prenota il tuo evento" invece del generico "Sito web"
  email            TEXT,
  instagram        TEXT,
  instagram_2      TEXT,        -- secondo profilo IG (es. canale dedicato a eventi/laboratori)
  instagram_2_label TEXT,       -- testo del bottone, es. "@bucoliche_parties" invece del generico "Instagram"
  facebook         TEXT,
  video_url        TEXT,        -- link a un video del locale (YouTube, Instagram Reel, ecc.) — niente upload/hosting

  -- Dati fiscali/legali (necessari per contratto e fatturazione)
  legal_name       TEXT,        -- ragione sociale, può differire dal nome pubblico
  vat_number       TEXT,        -- partita IVA / codice fiscale
  iban             TEXT,        -- per pagamenti/commissioni future
  pec              TEXT,        -- PEC, per fatturazione elettronica
  sdi_code         TEXT,        -- Codice SDI, per fatturazione elettronica

  -- Richiesta di cancellazione account commerciante: non elimina nulla da
  -- sola — avvisa il team (via email), che contatta il locale prima di
  -- procedere con l'eliminazione vera e propria da /admin.
  deletion_requested_at TIMESTAMPTZ,
  deletion_reason       TEXT,

  -- Orari di apertura generali (distinti dagli slot prenotabili)
  opening_hours    JSONB       NOT NULL DEFAULT '[]'::jsonb,  -- [{ "day": "Lun - Ven", "hours": "17:30 - 23:30" }, ...]
  aperitivo_hours  TEXT,        -- fascia aperitivo mostrata accanto agli orari, es. "18:30 - 20:30"

  -- Prenotazione
  price_range      price_range NOT NULL DEFAULT '$$',
  deposit_required BOOLEAN     NOT NULL DEFAULT FALSE,
  deposit_amount   NUMERIC(8, 2),                        -- importo caparra in EUR
  deposit_per_person BOOLEAN   NOT NULL DEFAULT TRUE,
  deposit_policy   TEXT,
  max_party_size   INTEGER     NOT NULL DEFAULT 10,
  booking_window_days INTEGER  NOT NULL DEFAULT 30,      -- quanti giorni avanti si può prenotare

  -- Metriche (aggiornate da trigger)
  rating           NUMERIC(3, 2) DEFAULT 0,
  review_count     INTEGER       DEFAULT 0,

  -- Zone della planimetria tavoli (gestite dal commerciante in dashboard/tavoli)
  zone_names       TEXT[]      NOT NULL DEFAULT ARRAY['Bancone','Interno','Terrazza','Esterno','Privato'],
  -- Giorni della settimana chiusi (es. ARRAY['dom']) — dashboard/disponibilità
  closed_days      day_of_week[] NOT NULL DEFAULT '{}',

  -- Immagine di copertina (URL diretto, in attesa di restaurant_images)
  cover_image_url  TEXT,

  -- Urgency / social proof (gestiti dal commerciante)
  urgency_label    TEXT,                                  -- es. 'Quasi esaurito'
  social_proof     TEXT,                                  -- es. '12 prenotazioni oggi'

  -- Stato
  is_active        BOOLEAN     NOT NULL DEFAULT TRUE,
  is_verified      BOOLEAN     NOT NULL DEFAULT FALSE,    -- verificato dal team ApeHour
  org_type         TEXT        NOT NULL DEFAULT 'locale'
                     CHECK (org_type IN ('locale', 'associazione')), -- associazione: niente prenotazioni/tavoli, solo eventi/attività

  -- "Buzzer virtuale" (pickup_orders): attivabile per singolo locale da
  -- /admin, non visibile/usabile finché non lo accendi tu.
  pickup_enabled   BOOLEAN     NOT NULL DEFAULT FALSE,

  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE public.restaurants IS
  'Locale gestito da un commerciante. Un commerciante può avere più locali.';

-- Indici
CREATE INDEX idx_restaurants_owner    ON public.restaurants(owner_id);
CREATE INDEX idx_restaurants_city     ON public.restaurants(city);
CREATE INDEX idx_restaurants_cuisine  ON public.restaurants(cuisine);
CREATE INDEX idx_restaurants_active   ON public.restaurants(is_active) WHERE is_active = TRUE;
CREATE INDEX idx_restaurants_rating   ON public.restaurants(rating DESC);
-- Ricerca full-text su nome + descrizione
CREATE INDEX idx_restaurants_fts ON public.restaurants
  USING gin(to_tsvector('italian', coalesce(name, '') || ' ' || coalesce(description, '')));


-- ═══════════════════════════════════════════════════════════════════════════
--  FUNZIONI HELPER (parte 1 — dipendono solo da profiles/restaurants,
--  definite qui perché usate dalle policy di tabelle create più sotto)
-- ═══════════════════════════════════════════════════════════════════════════

-- Ruolo dell'utente corrente (usato nelle policy RLS per evitare JOIN ripetuti)
CREATE OR REPLACE FUNCTION public.get_my_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role::TEXT FROM public.profiles WHERE id = auth.uid();
$$;

-- Verifica se un locale è pubblico (attivo + verificato) SENZA esporne le
-- colonne. Usata dalle policy di tables/events/offers/restaurant_images al
-- posto di un EXISTS diretto contro restaurants: un EXISTS diretto è comunque
-- soggetto alla RLS di restaurants, quindi se quella tabella smette di avere
-- una policy SELECT permissiva per anon/cliente (per non esporre IBAN/P.IVA)
-- l'EXISTS smetterebbe di funzionare anche per righe legittimamente pubbliche.
-- SECURITY DEFINER bypassa quel problema restituendo solo un booleano.
CREATE OR REPLACE FUNCTION public.is_restaurant_public(rid UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.restaurants r WHERE r.id = rid AND r.is_active = TRUE AND r.is_verified = TRUE
  );
$$;

GRANT EXECUTE ON FUNCTION public.is_restaurant_public(UUID) TO anon, authenticated;

-- Verifica se uno slug è già usato da QUALSIASI locale (di qualunque proprietario,
-- verificato o no) SENZA esporre i dati altrui. Necessaria perché un commerciante
-- vede via RLS solo i propri locali: senza questa funzione, il controllo di
-- unicità dello slug in fase di creazione vedrebbe "libero" uno slug in realtà
-- già usato da un altro commerciante, causando un errore di vincolo UNIQUE.
CREATE OR REPLACE FUNCTION public.is_slug_taken(s TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.slug = s);
$$;

GRANT EXECUTE ON FUNCTION public.is_slug_taken(TEXT) TO anon, authenticated;


-- ═══════════════════════════════════════════════════════════════════════════
--  3. RESTAURANT_IMAGES
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.restaurant_images (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id  UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  url            TEXT        NOT NULL,
  alt            TEXT,
  position       SMALLINT    NOT NULL DEFAULT 0,   -- ordine di visualizzazione (0 = prima)
  is_cover       BOOLEAN     NOT NULL DEFAULT FALSE,
  category       TEXT        NOT NULL DEFAULT 'gallery' CHECK (category IN ('gallery', 'menu', 'dish')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE public.restaurant_images IS
  'Foto del locale. position determina l''ordine entro ciascuna category. is_cover = immagine hero (solo category=gallery). category: gallery (ambiente), menu (foto del menu cartaceo), dish (foto dei piatti).';

-- Un solo is_cover = TRUE per locale
CREATE UNIQUE INDEX idx_images_cover ON public.restaurant_images(restaurant_id)
  WHERE is_cover = TRUE;

-- Indici
CREATE INDEX idx_images_restaurant ON public.restaurant_images(restaurant_id, position);


-- ═══════════════════════════════════════════════════════════════════════════
--  4. TABLES (tavoli fisici del locale)
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.tables (
  id                   UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id        UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  name                 TEXT        NOT NULL,          -- es. 'Tavolo 1', 'Bancone', 'Terrazza A'
  capacity_min         SMALLINT    NOT NULL DEFAULT 1,
  capacity_max         SMALLINT    NOT NULL DEFAULT 4,
  location_description TEXT,                         -- es. 'Sala interna', 'Dehor'
  zone                 TEXT        NOT NULL DEFAULT 'Interno',  -- zona nella planimetria (dashboard/tavoli)
  pos_x                NUMERIC     NOT NULL DEFAULT 40,          -- posizione libera nell'editor planimetria (px)
  pos_y                NUMERIC     NOT NULL DEFAULT 40,
  pos_width            NUMERIC     NOT NULL DEFAULT 100,
  pos_height           NUMERIC     NOT NULL DEFAULT 90,
  is_outdoor           BOOLEAN     NOT NULL DEFAULT FALSE,
  is_active            BOOLEAN     NOT NULL DEFAULT TRUE,
  notes                TEXT,                         -- note interne del commerciante
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_capacity CHECK (capacity_min <= capacity_max AND capacity_min >= 1)
);

COMMENT ON TABLE public.tables IS
  'Tavoli fisici del locale. Usati per assegnare una prenotazione a un tavolo specifico.';

-- Indici
CREATE INDEX idx_tables_restaurant ON public.tables(restaurant_id);
CREATE INDEX idx_tables_active     ON public.tables(restaurant_id, is_active) WHERE is_active = TRUE;


-- ═══════════════════════════════════════════════════════════════════════════
--  5. AVAILABILITY (slot orari disponibili per le prenotazioni)
--
--  Due livelli:
--  a) availability_schedules — template ricorrenti (es. ogni ven dalle 18 alle 22)
--  b) availability_slots — slot concreti per una data specifica (generati dai template
--     o inseriti manualmente dal commerciante)
-- ═══════════════════════════════════════════════════════════════════════════

-- 5a. Template ricorrenti
CREATE TABLE public.availability_schedules (
  id               UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id    UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  days_of_week     day_of_week[] NOT NULL,    -- es. '{ven, sab, dom}'
  start_time       TIME        NOT NULL,       -- es. '18:00'
  end_time         TIME        NOT NULL,       -- es. '21:00'
  total_seats      SMALLINT    NOT NULL,       -- posti totali per slot
  slot_duration_min SMALLINT   NOT NULL DEFAULT 30, -- durata slot in minuti
  discount_percent SMALLINT    DEFAULT 0,
  label            TEXT,                       -- es. 'Early bird', 'Happy hour'
  is_active        BOOLEAN     NOT NULL DEFAULT TRUE,
  valid_from       DATE,                       -- dal (null = sempre attivo)
  valid_until      DATE,                       -- al  (null = nessuna scadenza)
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_schedule_time  CHECK (start_time < end_time),
  CONSTRAINT chk_discount       CHECK (discount_percent BETWEEN 0 AND 100)
);

-- 5b. Slot concreti (uno per ogni orario prenotabile di una data specifica)
CREATE TABLE public.availability_slots (
  id                UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id     UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  schedule_id       UUID        REFERENCES public.availability_schedules(id) ON DELETE SET NULL,
  date              DATE        NOT NULL,
  start_time        TIME        NOT NULL,
  end_time          TIME        NOT NULL,
  total_seats       SMALLINT    NOT NULL,
  available_seats   SMALLINT    NOT NULL,    -- decresce ad ogni prenotazione
  discount_percent  SMALLINT    DEFAULT 0,
  label             TEXT,
  is_active         BOOLEAN     NOT NULL DEFAULT TRUE,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_slot_time     CHECK (start_time < end_time),
  CONSTRAINT chk_seats         CHECK (available_seats >= 0 AND available_seats <= total_seats),
  CONSTRAINT chk_slot_discount CHECK (discount_percent BETWEEN 0 AND 100),
  UNIQUE (restaurant_id, date, start_time)   -- nessuno slot duplicato per stesso orario
);

COMMENT ON TABLE public.availability_slots IS
  'Slot prenotabili concreti. available_seats si aggiorna ad ogni prenotazione.';

-- Indici (query più frequente: disponibilità per locale + data)
CREATE INDEX idx_slots_restaurant_date ON public.availability_slots(restaurant_id, date);
CREATE INDEX idx_slots_date            ON public.availability_slots(date);
CREATE INDEX idx_slots_active          ON public.availability_slots(restaurant_id, date, is_active)
  WHERE is_active = TRUE;
CREATE INDEX idx_schedules_restaurant  ON public.availability_schedules(restaurant_id);


-- ═══════════════════════════════════════════════════════════════════════════
--  6. BOOKINGS
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.bookings (
  id               UUID           PRIMARY KEY DEFAULT uuid_generate_v4(),
  booking_ref      TEXT           NOT NULL UNIQUE,   -- es. APE-2024-00042 (generato da trigger)
  restaurant_id    UUID           NOT NULL REFERENCES public.restaurants(id),
  slot_id          UUID           REFERENCES public.availability_slots(id) ON DELETE SET NULL,
  table_id         UUID           REFERENCES public.tables(id) ON DELETE SET NULL, -- assegnato dal commerciante
  -- Nullable + SET NULL: se il cliente cancella l'account (diritto all'oblio),
  -- la prenotazione resta nello storico del locale ma si scollega dal profilo
  -- eliminato. I campi customer_name/email/phone sotto vengono anonimizzati
  -- dalla procedura di cancellazione account prima dell'eliminazione.
  customer_id      UUID           REFERENCES public.profiles(id) ON DELETE SET NULL,

  -- Dettagli prenotazione
  date             DATE           NOT NULL,
  start_time       TIME           NOT NULL,
  guests           SMALLINT       NOT NULL,
  status           booking_status NOT NULL DEFAULT 'pending',

  -- Informazioni cliente (snapshot al momento della prenotazione)
  customer_name    TEXT           NOT NULL,
  customer_email   TEXT           NOT NULL,
  customer_phone   TEXT,
  special_requests TEXT,

  -- Caparra
  deposit_required BOOLEAN        NOT NULL DEFAULT FALSE,
  deposit_amount   NUMERIC(8, 2),

  -- Timestamp
  confirmed_at     TIMESTAMPTZ,
  cancelled_at     TIMESTAMPTZ,
  cancel_reason    TEXT,
  created_at       TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
  updated_at       TIMESTAMPTZ    NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_guests CHECK (guests >= 1 AND guests <= 50)
);

COMMENT ON TABLE public.bookings IS
  'Ogni prenotazione fatta da un cliente. booking_ref è il riferimento human-readable.';

-- Indici
CREATE INDEX idx_bookings_customer    ON public.bookings(customer_id);
CREATE INDEX idx_bookings_restaurant  ON public.bookings(restaurant_id);
CREATE INDEX idx_bookings_date        ON public.bookings(restaurant_id, date);
CREATE INDEX idx_bookings_status      ON public.bookings(status);
CREATE INDEX idx_bookings_slot        ON public.bookings(slot_id);


-- ═══════════════════════════════════════════════════════════════════════════
--  7. PAYMENTS
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.payments (
  id                   UUID           PRIMARY KEY DEFAULT uuid_generate_v4(),
  booking_id           UUID           NOT NULL REFERENCES public.bookings(id) ON DELETE RESTRICT,
  customer_id          UUID           REFERENCES public.profiles(id) ON DELETE SET NULL,

  -- Importi
  amount               NUMERIC(10, 2) NOT NULL,
  currency             CHAR(3)        NOT NULL DEFAULT 'EUR',

  -- Stato
  status               payment_status NOT NULL DEFAULT 'pending',

  -- Stripe (o altro provider)
  payment_intent_id    TEXT UNIQUE,               -- Stripe PaymentIntent ID
  payment_method_type  TEXT,                      -- es. 'card', 'sepa_debit'
  payment_method_last4 TEXT,                      -- ultime 4 cifre carta

  -- Rimborso
  refund_id            TEXT,                      -- Stripe Refund ID
  refunded_amount      NUMERIC(10, 2),

  -- Timestamp
  paid_at              TIMESTAMPTZ,
  refunded_at          TIMESTAMPTZ,
  failed_at            TIMESTAMPTZ,
  failure_reason       TEXT,

  -- Metadati extra (webhook Stripe, ecc.)
  metadata             JSONB          DEFAULT '{}',

  created_at           TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ    NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_amount         CHECK (amount > 0),
  CONSTRAINT chk_refund_amount  CHECK (refunded_amount IS NULL OR refunded_amount <= amount)
);

COMMENT ON TABLE public.payments IS
  'Pagamenti caparra. Un booking può avere al massimo un pagamento attivo.';

-- Un solo pagamento attivo (non failed/refunded) per prenotazione
CREATE UNIQUE INDEX idx_payments_booking_active ON public.payments(booking_id)
  WHERE status IN ('pending', 'paid');

-- Indici
CREATE INDEX idx_payments_customer       ON public.payments(customer_id);
CREATE INDEX idx_payments_intent         ON public.payments(payment_intent_id);
CREATE INDEX idx_payments_status         ON public.payments(status);


-- ═══════════════════════════════════════════════════════════════════════════
--  8. REVIEWS
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.reviews (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id  UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  customer_id    UUID        NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  booking_id     UUID        REFERENCES public.bookings(id) ON DELETE SET NULL,  -- verifica visita

  rating         SMALLINT    NOT NULL,
  body           TEXT,
  is_published   BOOLEAN     NOT NULL DEFAULT TRUE,   -- commerciante può rispondere, non nascondere

  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_rating          CHECK (rating BETWEEN 1 AND 5),
  -- Un cliente può lasciare al massimo una recensione per prenotazione
  UNIQUE (booking_id, customer_id)
);

COMMENT ON TABLE public.reviews IS
  'Recensioni dei clienti. Collegate a una prenotazione per verificare la visita.';

-- Indici
CREATE INDEX idx_reviews_restaurant ON public.reviews(restaurant_id, is_published);
CREATE INDEX idx_reviews_customer   ON public.reviews(customer_id);
CREATE INDEX idx_reviews_rating     ON public.reviews(restaurant_id, rating);


-- ═══════════════════════════════════════════════════════════════════════════
--  9. FAVORITES
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.favorites (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  customer_id    UUID        NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  restaurant_id  UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  UNIQUE (customer_id, restaurant_id)   -- no duplicati
);

COMMENT ON TABLE public.favorites IS
  'Locali salvati dal cliente. Toggle: insert = salva, delete = rimuovi.';

-- Indici
CREATE INDEX idx_favorites_customer    ON public.favorites(customer_id);
CREATE INDEX idx_favorites_restaurant  ON public.favorites(restaurant_id);


-- ═══════════════════════════════════════════════════════════════════════════
--  10. EVENTS
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.events (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id  UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,

  title          TEXT        NOT NULL,
  slug           TEXT        NOT NULL UNIQUE,
  category       TEXT        NOT NULL,
  description    TEXT,
  image_url      TEXT,
  gallery_urls   TEXT[]      NOT NULL DEFAULT '{}',  -- immagini aggiuntive, mostrate sotto il contenuto nella pagina evento

  event_date     DATE        NOT NULL,
  event_end_date DATE,                       -- null = evento di un solo giorno
  start_time     TIME        NOT NULL,
  location       TEXT        NOT NULL,        -- testo libero (quartiere/indirizzo), oltre al locale collegato

  ticket_mode    ticket_mode NOT NULL DEFAULT 'waitlist',
  price_label    TEXT        NOT NULL DEFAULT 'Su prenotazione',  -- es. 'da €20', 'Free entry', 'Su prenotazione'
  bees_reward    INTEGER     NOT NULL DEFAULT 0,
  capacity       INTEGER,                        -- posti totali. NULL = nessun limite (niente sold out)
  booking_phone  TEXT,                           -- se valorizzato, la pagina mostra "chiama per prenotare" invece del form in app

  is_active      BOOLEAN     NOT NULL DEFAULT TRUE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_event_dates CHECK (event_end_date IS NULL OR event_end_date >= event_date)
);

COMMENT ON TABLE public.events IS
  'Eventi pubblicati dai locali. In fase pilota ticket_mode è sempre waitlist (nessun pagamento in app).';

CREATE INDEX idx_events_restaurant ON public.events(restaurant_id);
CREATE INDEX idx_events_date       ON public.events(event_date);
CREATE INDEX idx_events_active     ON public.events(is_active, event_date) WHERE is_active = TRUE;
CREATE INDEX idx_events_category   ON public.events(category);


-- ═══════════════════════════════════════════════════════════════════════════
--  11. TICKET_REQUESTS (prenotazioni/waitlist evento — nessun pagamento in app)
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.ticket_requests (
  id             UUID           PRIMARY KEY DEFAULT uuid_generate_v4(),
  ticket_ref     TEXT           NOT NULL UNIQUE,       -- es. APE-TIX-1234
  event_id       UUID           NOT NULL REFERENCES public.events(id) ON DELETE CASCADE,
  customer_id    UUID           REFERENCES public.profiles(id) ON DELETE SET NULL,

  quantity       SMALLINT       NOT NULL DEFAULT 1,
  status         ticket_status  NOT NULL DEFAULT 'pending',

  -- Snapshot cliente al momento della richiesta
  buyer_name     TEXT           NOT NULL,
  buyer_email    TEXT           NOT NULL,
  buyer_phone    TEXT,

  requested_at   TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ    NOT NULL DEFAULT NOW(),

  CONSTRAINT chk_ticket_quantity CHECK (quantity BETWEEN 1 AND 10)
);

COMMENT ON TABLE public.ticket_requests IS
  'Richieste di posto per un evento (waitlist). Il locale conferma/rifiuta cambiando status.';

CREATE INDEX idx_tickets_event    ON public.ticket_requests(event_id);
CREATE INDEX idx_tickets_customer ON public.ticket_requests(customer_id);
CREATE INDEX idx_tickets_status   ON public.ticket_requests(status);


-- ═══════════════════════════════════════════════════════════════════════════
--  11b. PICKUP ORDERS
--  "Buzzer virtuale": per locali con una zona (es. dehor) che non possono
--  servire al tavolo. Il cliente lascia cosa vuole dall'app, il locale
--  segna quando è pronto, il cliente lo ritira di persona e lo porta al suo
--  tavolo (si paga lì, nessun pagamento online). Pensata riusabile da più
--  locali: attivabile per singolo locale via restaurants.pickup_enabled.
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.pickup_orders (
  id               UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_ref        TEXT        NOT NULL UNIQUE,     -- es. APE-ORD-000042 (generato da trigger)
  restaurant_id    UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  -- Nullable + SET NULL: se il cliente cancella l'account (diritto all'oblio),
  -- l'ordine resta nello storico del locale ma si scollega dal profilo eliminato.
  customer_id      UUID        REFERENCES public.profiles(id) ON DELETE SET NULL,

  customer_name    TEXT        NOT NULL,   -- snapshot al momento dell'ordine
  customer_phone   TEXT,

  item_description TEXT        NOT NULL,   -- cosa vuole, testo libero
  status           TEXT        NOT NULL DEFAULT 'richiesto'
                     CHECK (status IN ('richiesto', 'pronto', 'ritirato', 'annullato')),

  requested_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ready_at         TIMESTAMPTZ,
  picked_up_at     TIMESTAMPTZ,
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE public.pickup_orders IS
  'Ordini da ritirare di persona (buzzer virtuale) per locali con pickup_enabled = TRUE.';

CREATE INDEX idx_pickup_orders_restaurant ON public.pickup_orders(restaurant_id);
CREATE INDEX idx_pickup_orders_customer   ON public.pickup_orders(customer_id);
CREATE INDEX idx_pickup_orders_status     ON public.pickup_orders(status);


-- ═══════════════════════════════════════════════════════════════════════════
--  12. OFFERS
--  Nota: questa tabella era stata creata live su Supabase con SQL ad-hoc
--  durante lo sviluppo e non era mai stata sincronizzata in questo file —
--  causa diretta di un bug di moderazione (due policy SELECT con nomi
--  diversi che si somma(va)no in OR, lasciando visibili le offerte di
--  locali non ancora verificati). Definizione riportata qui allineata
--  allo stato reale del database dopo il fix.
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE public.offers (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  restaurant_id  UUID        NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,

  title          TEXT        NOT NULL,
  description    TEXT,
  discount       INTEGER     NOT NULL,
  ape_type       TEXT,                        -- 'vespa-sprint' | 'ape-plus' | 'bombo-queen'
  slot_ids       UUID[]      NOT NULL DEFAULT '{}',  -- id di availability_schedules collegati
  image_url      TEXT,                        -- immagine propria della promozione (es. catalogo prodotti stagionali). NULL = usa la cover del locale
  gallery_urls   TEXT[]      NOT NULL DEFAULT '{}',  -- immagini aggiuntive, mostrate in galleria nella pagina di dettaglio promozione

  is_active      BOOLEAN     NOT NULL DEFAULT TRUE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE public.offers IS
  'Offerte/sconti pubblicati dai locali, opzionalmente collegati a slot di disponibilità specifici.';

CREATE INDEX idx_offers_restaurant ON public.offers(restaurant_id);
CREATE INDEX idx_offers_active     ON public.offers(is_active) WHERE is_active = TRUE;

ALTER TABLE public.offers ENABLE ROW LEVEL SECURITY;

-- Pubblico: solo offerte di locali attivi E verificati dal team
CREATE POLICY "offers: public read"
  ON public.offers FOR SELECT
  USING (public.is_restaurant_public(restaurant_id));

-- Il commerciante proprietario vede anche le proprie offerte non attive
CREATE POLICY "offers: owner read own"
  ON public.offers FOR SELECT
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );

CREATE POLICY "offers: owner insert"
  ON public.offers FOR INSERT
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );

CREATE POLICY "offers: owner update"
  ON public.offers FOR UPDATE
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );

CREATE POLICY "offers: owner delete"
  ON public.offers FOR DELETE
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.offers TO anon, authenticated;


-- ═══════════════════════════════════════════════════════════════════════════
--  FUNZIONI HELPER (parte 2 — usate da trigger/generatori più sotto)
-- ═══════════════════════════════════════════════════════════════════════════

-- Contatore atomico per anno: evita collisioni quando una prenotazione viene
-- cancellata/eliminata (MAX(booking_ref)+1 su bookings può riassegnare un
-- numero già usato) o sotto richieste concorrenti (race condition su MAX()).
CREATE TABLE IF NOT EXISTS public.booking_ref_counters (
  year        INTEGER PRIMARY KEY,
  next_value  INTEGER NOT NULL DEFAULT 1
);

-- Genera booking_ref nel formato APE-YYYY-NNNNN
-- SECURITY DEFINER: booking_ref_counters è una tabella puramente interna
-- (nessun input utente, solo l'anno corrente), va scritta a prescindere dal
-- ruolo del chiamante — RLS sulla tabella bookings resta comunque invariata.
CREATE OR REPLACE FUNCTION public.generate_booking_ref()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  seq     INTEGER;
  yr      TEXT;
BEGIN
  yr := TO_CHAR(NOW(), 'YYYY');
  INSERT INTO public.booking_ref_counters (year, next_value)
    VALUES (CAST(yr AS INTEGER), 2)
  ON CONFLICT (year) DO UPDATE SET next_value = public.booking_ref_counters.next_value + 1
  RETURNING next_value - 1 INTO seq;
  RETURN 'APE-' || yr || '-' || LPAD(seq::TEXT, 5, '0');
END;
$$;

-- Contatore atomico globale per i biglietti: il generatore precedente usava
-- un numero casuale a 4 cifre senza controllo di unicità (RANDOM() * 9000),
-- destinato a collidere e far fallire l'acquisto con un errore generico.
CREATE SEQUENCE IF NOT EXISTS public.ticket_ref_seq;

-- Genera ticket_ref nel formato APE-TIX-NNNNNN
CREATE OR REPLACE FUNCTION public.generate_ticket_ref()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  RETURN 'APE-TIX-' || LPAD(NEXTVAL('public.ticket_ref_seq')::TEXT, 6, '0');
END;
$$;

-- Contatore atomico globale per gli ordini ritiro, stesso schema di ticket_ref_seq.
CREATE SEQUENCE IF NOT EXISTS public.pickup_order_ref_seq;

-- Genera order_ref nel formato APE-ORD-NNNNNN
CREATE OR REPLACE FUNCTION public.generate_pickup_order_ref()
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  RETURN 'APE-ORD-' || LPAD(NEXTVAL('public.pickup_order_ref_seq')::TEXT, 6, '0');
END;
$$;

-- Aggiorna updated_at automaticamente
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$;

-- Aggiorna rating e review_count su restaurants dopo ogni review
CREATE OR REPLACE FUNCTION public.refresh_restaurant_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rid UUID;
BEGIN
  rid := COALESCE(NEW.restaurant_id, OLD.restaurant_id);
  UPDATE public.restaurants
  SET
    rating       = (SELECT ROUND(AVG(rating)::NUMERIC, 2) FROM public.reviews WHERE restaurant_id = rid AND is_published = TRUE),
    review_count = (SELECT COUNT(*)                        FROM public.reviews WHERE restaurant_id = rid AND is_published = TRUE),
    updated_at   = NOW()
  WHERE id = rid;
  RETURN NULL;
END;
$$;

-- Aggiorna available_seats su availability_slots dopo ogni booking
CREATE OR REPLACE FUNCTION public.update_slot_availability()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Prenotazione creata o confermata: scala i posti
  IF TG_OP = 'INSERT' AND NEW.slot_id IS NOT NULL THEN
    UPDATE public.availability_slots
    SET available_seats = GREATEST(available_seats - NEW.guests, 0),
        updated_at      = NOW()
    WHERE id = NEW.slot_id;

  -- Prenotazione cancellata: restituisci i posti
  ELSIF TG_OP = 'UPDATE'
    AND OLD.status NOT IN ('cancelled', 'no_show')
    AND NEW.status IN ('cancelled', 'no_show')
    AND NEW.slot_id IS NOT NULL
  THEN
    UPDATE public.availability_slots
    SET available_seats = LEAST(available_seats + NEW.guests, total_seats),
        updated_at      = NOW()
    WHERE id = NEW.slot_id;
  END IF;

  RETURN NULL;
END;
$$;


-- ═══════════════════════════════════════════════════════════════════════════
--  TRIGGER
-- ═══════════════════════════════════════════════════════════════════════════

-- updated_at automatico
CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_restaurants_updated_at
  BEFORE UPDATE ON public.restaurants
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_tables_updated_at
  BEFORE UPDATE ON public.tables
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_slots_updated_at
  BEFORE UPDATE ON public.availability_slots
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_bookings_updated_at
  BEFORE UPDATE ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_payments_updated_at
  BEFORE UPDATE ON public.payments
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_reviews_updated_at
  BEFORE UPDATE ON public.reviews
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_events_updated_at
  BEFORE UPDATE ON public.events
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_tickets_updated_at
  BEFORE UPDATE ON public.ticket_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER trg_pickup_orders_updated_at
  BEFORE UPDATE ON public.pickup_orders
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ticket_ref auto-generato
CREATE OR REPLACE FUNCTION public.set_ticket_ref()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.ticket_ref IS NULL OR NEW.ticket_ref = '' THEN
    NEW.ticket_ref := public.generate_ticket_ref();
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_tickets_ref
  BEFORE INSERT ON public.ticket_requests
  FOR EACH ROW EXECUTE FUNCTION public.set_ticket_ref();

-- order_ref auto-generato
CREATE OR REPLACE FUNCTION public.set_pickup_order_ref()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.order_ref IS NULL OR NEW.order_ref = '' THEN
    NEW.order_ref := public.generate_pickup_order_ref();
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_pickup_orders_ref
  BEFORE INSERT ON public.pickup_orders
  FOR EACH ROW EXECUTE FUNCTION public.set_pickup_order_ref();

-- Stesso tipo di protezione già applicata a bookings/ticket_requests: un
-- cliente può solo annullare il proprio ordine, non riscriverne i dati
-- restando dentro la UPDATE di "annullamento" permessa dalla RLS.
CREATE OR REPLACE FUNCTION public.restrict_customer_pickup_order_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF auth.uid() = OLD.customer_id THEN
    IF NEW.restaurant_id      IS DISTINCT FROM OLD.restaurant_id
      OR NEW.customer_id      IS DISTINCT FROM OLD.customer_id
      OR NEW.customer_name    IS DISTINCT FROM OLD.customer_name
      OR NEW.customer_phone   IS DISTINCT FROM OLD.customer_phone
      OR NEW.item_description IS DISTINCT FROM OLD.item_description
      OR NEW.order_ref        IS DISTINCT FROM OLD.order_ref
      OR NEW.ready_at         IS DISTINCT FROM OLD.ready_at
      OR NEW.picked_up_at     IS DISTINCT FROM OLD.picked_up_at
    THEN
      RAISE EXCEPTION 'Puoi solo annullare il tuo ordine, non modificarne i dati.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_restrict_customer_pickup_order_update
  BEFORE UPDATE ON public.pickup_orders
  FOR EACH ROW EXECUTE FUNCTION public.restrict_customer_pickup_order_update();

-- booking_ref auto-generato
CREATE OR REPLACE FUNCTION public.set_booking_ref()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.booking_ref IS NULL OR NEW.booking_ref = '' THEN
    NEW.booking_ref := public.generate_booking_ref();
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_bookings_ref
  BEFORE INSERT ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.set_booking_ref();

-- Rating su restaurants
CREATE TRIGGER trg_reviews_rating
  AFTER INSERT OR UPDATE OR DELETE ON public.reviews
  FOR EACH ROW EXECUTE FUNCTION public.refresh_restaurant_rating();

-- Disponibilità slot
CREATE TRIGGER trg_bookings_availability
  AFTER INSERT OR UPDATE OF status ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.update_slot_availability();

-- ─────────────────────────────────────────────────────────────────────────
-- Protezione ruolo profilo: un utente autenticato non può cambiarsi da solo
-- il ruolo chiamando direttamente la tabella (bypasserebbe sia la
-- registrazione commerciante con verifica, sia /api/merchant-signup).
-- Il cambio resta possibile solo con la service role key (admin API, route
-- server) o dal trigger handle_new_user alla creazione dell'account.
-- ─────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.protect_profile_role()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.role IS DISTINCT FROM OLD.role AND auth.role() = 'authenticated' THEN
    RAISE EXCEPTION 'Non puoi cambiare il tuo ruolo direttamente.';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_protect_profile_role
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.protect_profile_role();

-- ─────────────────────────────────────────────────────────────────────────
-- Il cliente che cancella una prenotazione può solo impostare
-- status='cancelled' (+cancelled_at/cancel_reason): la policy RLS "bookings:
-- customer cancel" lo richiede ma non impedisce, nella stessa UPDATE, di
-- riscrivere anche guests/date/customer_name/ecc. Questo trigger lo blocca.
-- Non si applica al commerciante (che aggiorna le proprie prenotazioni per
-- altri motivi, es. assegnare un tavolo).
-- ─────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.restrict_customer_booking_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF auth.uid() = OLD.customer_id THEN
    IF NEW.restaurant_id     IS DISTINCT FROM OLD.restaurant_id
      OR NEW.customer_id     IS DISTINCT FROM OLD.customer_id
      OR NEW.date            IS DISTINCT FROM OLD.date
      OR NEW.start_time      IS DISTINCT FROM OLD.start_time
      OR NEW.guests          IS DISTINCT FROM OLD.guests
      OR NEW.customer_name   IS DISTINCT FROM OLD.customer_name
      OR NEW.customer_email  IS DISTINCT FROM OLD.customer_email
      OR NEW.customer_phone  IS DISTINCT FROM OLD.customer_phone
      OR NEW.deposit_required IS DISTINCT FROM OLD.deposit_required
      OR NEW.deposit_amount  IS DISTINCT FROM OLD.deposit_amount
      OR NEW.booking_ref     IS DISTINCT FROM OLD.booking_ref
      OR NEW.table_id        IS DISTINCT FROM OLD.table_id
      OR NEW.slot_id         IS DISTINCT FROM OLD.slot_id
    THEN
      RAISE EXCEPTION 'Puoi solo cancellare la tua prenotazione, non modificarne i dati.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_restrict_customer_booking_update
  BEFORE UPDATE ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.restrict_customer_booking_update();

-- Stesso buco, stessa soluzione, ma su ticket_requests: la policy "tickets:
-- customer cancel" controlla solo customer_id/status nel WITH CHECK, quindi
-- un cliente potrebbe approfittare della UPDATE di "cancellazione" per
-- riscrivere quantity/event_id/buyer_* restando dentro la RLS.
CREATE OR REPLACE FUNCTION public.restrict_customer_ticket_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF auth.uid() = OLD.customer_id THEN
    IF NEW.event_id       IS DISTINCT FROM OLD.event_id
      OR NEW.customer_id  IS DISTINCT FROM OLD.customer_id
      OR NEW.quantity     IS DISTINCT FROM OLD.quantity
      OR NEW.buyer_name   IS DISTINCT FROM OLD.buyer_name
      OR NEW.buyer_email  IS DISTINCT FROM OLD.buyer_email
      OR NEW.buyer_phone  IS DISTINCT FROM OLD.buyer_phone
      OR NEW.ticket_ref   IS DISTINCT FROM OLD.ticket_ref
    THEN
      RAISE EXCEPTION 'Puoi solo annullare la tua richiesta, non modificarne i dati.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_restrict_customer_ticket_update
  BEFORE UPDATE ON public.ticket_requests
  FOR EACH ROW EXECUTE FUNCTION public.restrict_customer_ticket_update();

-- ─────────────────────────────────────────────────────────────────────────
-- Capienza reale a livello di database: oggi il controllo "ci sono posti?"
-- (checkAvailability) e l'inserimento della prenotazione sono due chiamate
-- separate dal client, senza alcun blocco nel mezzo — due richieste quasi
-- simultanee per l'ultimo posto potrebbero passare entrambe il controllo e
-- creare un overbooking. pg_advisory_xact_lock serializza le prenotazioni
-- sullo stesso locale/data/orario (rilasciato automaticamente a fine
-- transazione), così la seconda richiesta aspetta che la prima abbia
-- davvero inserito la sua riga prima di contare i posti occupati.
-- ─────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.check_booking_capacity()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_day_key     day_of_week;
  v_total_seats INTEGER;
  v_booked      INTEGER;
BEGIN
  IF NEW.status = 'cancelled' THEN
    RETURN NEW;
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(NEW.restaurant_id::text || NEW.date::text || NEW.start_time::text, 0)
  );

  v_day_key := (ARRAY['dom','lun','mar','mer','gio','ven','sab']::day_of_week[])[extract(dow FROM NEW.date)::int + 1];

  SELECT COALESCE(SUM(total_seats), 0) INTO v_total_seats
  FROM public.availability_schedules
  WHERE restaurant_id = NEW.restaurant_id
    AND is_active = TRUE
    AND v_day_key = ANY(days_of_week)
    AND start_time = NEW.start_time;

  SELECT COALESCE(SUM(guests), 0) INTO v_booked
  FROM public.bookings
  WHERE restaurant_id = NEW.restaurant_id
    AND date = NEW.date
    AND start_time = NEW.start_time
    AND status <> 'cancelled'
    AND id <> NEW.id;

  IF v_total_seats = 0 THEN
    RAISE EXCEPTION 'Orario non disponibile per questo locale.';
  END IF;

  IF v_booked + NEW.guests > v_total_seats THEN
    RAISE EXCEPTION 'Posti esauriti per questo orario.';
  END IF;

  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_check_booking_capacity
  BEFORE INSERT ON public.bookings
  FOR EACH ROW EXECUTE FUNCTION public.check_booking_capacity();

-- Profilo automatico alla registrazione
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, name, role)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'name', split_part(NEW.email, '@', 1)),
    COALESCE((NEW.raw_user_meta_data->>'role')::user_role, 'cliente')
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ─────────────────────────────────────────────────────────────────────────
-- Sincronizza profiles.role -> auth.users.raw_user_meta_data.role, nell'altro
-- verso rispetto a handle_new_user. Serve perché l'app lato client legge il
-- ruolo dai metadata della sessione Auth (JWT), non dalla tabella profiles:
-- se profiles.role viene cambiato (sempre e solo con la service role, vedi
-- protect_profile_role sopra) senza toccare i metadata, l'utente resta
-- "cliente" lato app anche se nel database è "commerciante" — bug reale
-- successo per due locali creati/corretti a mano (Freeda Mood, Freeda Roma)
-- più l'account di test. Questo trigger lo rende impossibile da ripetere,
-- qualunque sia la strada con cui profiles.role viene scritto.
CREATE OR REPLACE FUNCTION public.sync_role_to_auth_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE auth.users
  SET raw_user_meta_data = COALESCE(raw_user_meta_data, '{}'::jsonb) || jsonb_build_object('role', NEW.role)
  WHERE id = NEW.id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sync_role_to_auth_metadata
  AFTER INSERT OR UPDATE OF role ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.sync_role_to_auth_metadata();


-- ═══════════════════════════════════════════════════════════════════════════
--  ROW LEVEL SECURITY (RLS)
-- ═══════════════════════════════════════════════════════════════════════════

ALTER TABLE public.profiles           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.restaurants        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.restaurant_images  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tables             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.availability_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.availability_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bookings           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reviews            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.favorites          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.events             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_requests    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pickup_orders      ENABLE ROW LEVEL SECURITY;


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: profiles
-- ═══════════════════════════════════════════════════════════════════════════
-- Lettura: ognuno vede solo il proprio profilo
CREATE POLICY "profiles: select own"
  ON public.profiles FOR SELECT
  USING (auth.uid() = id);

-- Aggiornamento: ognuno modifica solo il proprio
CREATE POLICY "profiles: update own"
  ON public.profiles FOR UPDATE
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- Inserimento: gestito dal trigger handle_new_user
CREATE POLICY "profiles: insert own"
  ON public.profiles FOR INSERT
  WITH CHECK (auth.uid() = id);


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: restaurants
-- ═══════════════════════════════════════════════════════════════════════════
-- NOTA: nessuna policy SELECT pubblica sulla tabella base. Selezionare "*" su
-- questa tabella espone anche legal_name/vat_number/iban (dati fiscali del
-- commerciante) a chiunque abbia la anon key — che è per forza pubblica lato
-- client. Il pubblico legge i locali attivi/verificati tramite la vista
-- public.restaurants_public (solo colonne non sensibili, vedi sotto), mentre
-- l'esistenza/stato di un locale per le policy di tabelle collegate passa da
-- public.is_restaurant_public().

-- Il commerciante proprietario vede anche i propri locali non attivi
CREATE POLICY "restaurants: owner read all own"
  ON public.restaurants FOR SELECT
  USING (auth.uid() = owner_id);

-- Solo commercianti possono creare locali
CREATE POLICY "restaurants: commerciante insert"
  ON public.restaurants FOR INSERT
  WITH CHECK (
    auth.uid() = owner_id
    AND public.get_my_role() = 'commerciante'
  );

-- Solo il proprietario può aggiornare/eliminare
CREATE POLICY "restaurants: owner update"
  ON public.restaurants FOR UPDATE
  USING (auth.uid() = owner_id)
  WITH CHECK (auth.uid() = owner_id);

CREATE POLICY "restaurants: owner delete"
  ON public.restaurants FOR DELETE
  USING (auth.uid() = owner_id);

-- Vista pubblica: solo le colonne non sensibili dei locali attivi/verificati.
-- Le query pubbliche (ricerca, pagina locale, mappa) leggono da qui, mai
-- direttamente dalla tabella restaurants — così legal_name/vat_number/iban
-- non finiscono mai in una risposta anonima, indipendentemente da come viene
-- interrogata (app o chiamata REST diretta con la anon key).
CREATE OR REPLACE VIEW public.restaurants_public AS
  SELECT r.id, r.name, r.slug, r.description, r.cuisine, r.tags, r.address, r.neighborhood, r.city, r.country,
         r.lat, r.lng, r.phone, r.website, r.email, r.instagram, r.facebook, r.video_url, r.opening_hours,
         r.price_range, r.deposit_required, r.deposit_amount, r.deposit_per_person, r.deposit_policy,
         r.max_party_size, r.booking_window_days, r.rating, r.review_count,
         r.max_capacity, r.menu_url, r.cancellation_policy, r.payment_methods, r.accessibility_tags,
         r.zone_names, r.closed_days, COALESCE(r.cover_image_url, img.url) AS cover_image_url,
         r.urgency_label, r.social_proof,
         r.is_active, r.is_verified, r.created_at, r.updated_at, r.pickup_enabled, r.website_label,
         r.instagram_2, r.instagram_2_label, r.aperitivo_hours
  FROM public.restaurants r
  LEFT JOIN public.restaurant_images img
    ON img.restaurant_id = r.id AND img.is_cover = TRUE
  WHERE r.is_active = TRUE AND r.is_verified = TRUE AND r.org_type = 'locale';

GRANT SELECT ON public.restaurants_public TO anon, authenticated;


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: restaurant_images
-- ═══════════════════════════════════════════════════════════════════════════
CREATE POLICY "images: public read"
  ON public.restaurant_images FOR SELECT
  USING (public.is_restaurant_public(restaurant_id));

CREATE POLICY "images: owner manage"
  ON public.restaurant_images FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: tables
-- ═══════════════════════════════════════════════════════════════════════════
-- Tavoli pubblici (lettura): visibili a tutti per i locali attivi
CREATE POLICY "tables: public read"
  ON public.tables FOR SELECT
  USING (public.is_restaurant_public(restaurant_id));

-- Solo il proprietario del locale gestisce i tavoli
CREATE POLICY "tables: owner manage"
  ON public.tables FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: availability_schedules
-- ═══════════════════════════════════════════════════════════════════════════
CREATE POLICY "schedules: public read"
  ON public.availability_schedules FOR SELECT
  USING (is_active = TRUE AND public.is_restaurant_public(restaurant_id));

CREATE POLICY "schedules: owner manage"
  ON public.availability_schedules FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: availability_slots
-- ═══════════════════════════════════════════════════════════════════════════
CREATE POLICY "slots: public read active future"
  ON public.availability_slots FOR SELECT
  USING (is_active = TRUE AND date >= CURRENT_DATE AND public.is_restaurant_public(restaurant_id));

-- Il commerciante vede tutti i propri slot (anche passati)
CREATE POLICY "slots: owner read all"
  ON public.availability_slots FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

CREATE POLICY "slots: owner insert"
  ON public.availability_slots FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

CREATE POLICY "slots: owner update"
  ON public.availability_slots FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

CREATE POLICY "slots: owner delete"
  ON public.availability_slots FOR DELETE
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: bookings
-- ═══════════════════════════════════════════════════════════════════════════
-- Cliente: vede solo le proprie prenotazioni
CREATE POLICY "bookings: customer read own"
  ON public.bookings FOR SELECT
  USING (auth.uid() = customer_id);

-- Commerciante: vede le prenotazioni dei propri locali
CREATE POLICY "bookings: owner read venue"
  ON public.bookings FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

-- Cliente autenticato può creare prenotazioni
CREATE POLICY "bookings: customer insert"
  ON public.bookings FOR INSERT
  WITH CHECK (
    auth.uid() = customer_id
    AND public.get_my_role() = 'cliente'
  );

-- Cliente: può cancellare solo le proprie prenotazioni (cambia status)
CREATE POLICY "bookings: customer cancel"
  ON public.bookings FOR UPDATE
  USING (auth.uid() = customer_id)
  WITH CHECK (
    auth.uid() = customer_id
    AND status = 'cancelled'   -- il cliente può solo cancellare (RLS non usa NEW/OLD, riferisce la riga direttamente)
  );

-- Commerciante: può aggiornare status (confermare, assegnare tavolo, ecc.)
CREATE POLICY "bookings: owner update"
  ON public.bookings FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  VIEW: booking_occupancy
-- ═══════════════════════════════════════════════════════════════════════════
-- La tabella bookings è protetta da RLS (un cliente vede solo le proprie
-- prenotazioni, il commerciante solo quelle del proprio locale): per calcolare
-- i posti disponibili di uno slot serve però il totale ospiti di TUTTI i
-- clienti. Questa vista espone solo l'aggregato (nessun dato personale) ed è
-- leggibile pubblicamente, ignorando la RLS di riga sulla tabella sottostante
-- (comportamento di default di una VIEW: esegue coi permessi del proprietario).
CREATE VIEW public.booking_occupancy AS
  SELECT restaurant_id, date, start_time, SUM(guests) AS booked_guests
  FROM public.bookings
  WHERE status <> 'cancelled'
  GROUP BY restaurant_id, date, start_time;

GRANT SELECT ON public.booking_occupancy TO anon, authenticated;


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: payments
-- ═══════════════════════════════════════════════════════════════════════════
-- Cliente vede solo i propri pagamenti
CREATE POLICY "payments: customer read own"
  ON public.payments FOR SELECT
  USING (auth.uid() = customer_id);

-- Commerciante vede i pagamenti delle proprie prenotazioni
CREATE POLICY "payments: owner read"
  ON public.payments FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.bookings b
      JOIN public.restaurants r ON r.id = b.restaurant_id
      WHERE b.id = booking_id AND r.owner_id = auth.uid()
    )
  );

-- I pagamenti vengono creati solo via service_role (webhook Stripe)
-- I clienti non possono inserire pagamenti direttamente


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: reviews
-- ═══════════════════════════════════════════════════════════════════════════
-- Tutti leggono le recensioni pubblicate
CREATE POLICY "reviews: public read published"
  ON public.reviews FOR SELECT
  USING (is_published = TRUE);

-- Il cliente vede anche le proprie non pubblicate
CREATE POLICY "reviews: customer read own"
  ON public.reviews FOR SELECT
  USING (auth.uid() = customer_id);

-- Cliente: lascia recensione solo se ha una prenotazione confermata
-- booking_id obbligatorio e verificato: senza questo, "booking_id IS NULL"
-- permetteva a chiunque di inserire una recensione falsa, senza aver mai
-- prenotato — il commento della tabella ("collegate a una prenotazione per
-- verificare la visita") era smentito dalla policy stessa.
CREATE POLICY "reviews: customer insert"
  ON public.reviews FOR INSERT
  WITH CHECK (
    auth.uid() = customer_id
    AND public.get_my_role() = 'cliente'
    AND EXISTS (
      SELECT 1 FROM public.bookings b
      WHERE b.id = booking_id
        AND b.customer_id = auth.uid()
        AND b.status = 'confirmed'
    )
  );

-- Cliente: può modificare solo le proprie recensioni
CREATE POLICY "reviews: customer update own"
  ON public.reviews FOR UPDATE
  USING (auth.uid() = customer_id)
  WITH CHECK (auth.uid() = customer_id);

-- Cliente: può eliminare le proprie recensioni
CREATE POLICY "reviews: customer delete own"
  ON public.reviews FOR DELETE
  USING (auth.uid() = customer_id);


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: favorites
-- ═══════════════════════════════════════════════════════════════════════════
CREATE POLICY "favorites: customer read own"
  ON public.favorites FOR SELECT
  USING (auth.uid() = customer_id);

CREATE POLICY "favorites: customer insert"
  ON public.favorites FOR INSERT
  WITH CHECK (
    auth.uid() = customer_id
    AND public.get_my_role() = 'cliente'
  );

CREATE POLICY "favorites: customer delete own"
  ON public.favorites FOR DELETE
  USING (auth.uid() = customer_id);

-- Il commerciante conta i preferiti ricevuti dal proprio locale ("Likes ricevuti")
CREATE POLICY "favorites: owner read venue"
  ON public.favorites FOR SELECT
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: events
-- ═══════════════════════════════════════════════════════════════════════════
-- Chiunque (anche anonimo) legge gli eventi attivi di un locale verificato
CREATE POLICY "events: public read active"
  ON public.events FOR SELECT
  USING (is_active = TRUE AND public.is_restaurant_public(restaurant_id));

-- Il commerciante proprietario vede anche i propri eventi non attivi
CREATE POLICY "events: owner read own"
  ON public.events FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

-- Solo il proprietario del locale crea/modifica/elimina i propri eventi
CREATE POLICY "events: owner insert"
  ON public.events FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

CREATE POLICY "events: owner update"
  ON public.events FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );

CREATE POLICY "events: owner delete"
  ON public.events FOR DELETE
  USING (
    EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: ticket_requests
-- ═══════════════════════════════════════════════════════════════════════════
-- Cliente vede solo le proprie richieste
CREATE POLICY "tickets: customer read own"
  ON public.ticket_requests FOR SELECT
  USING (auth.uid() = customer_id);

-- Il commerciante vede le richieste per i propri eventi
CREATE POLICY "tickets: owner read venue"
  ON public.ticket_requests FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.events e
      JOIN public.restaurants r ON r.id = e.restaurant_id
      WHERE e.id = event_id AND r.owner_id = auth.uid()
    )
  );

-- Cliente autenticato può richiedere un posto
CREATE POLICY "tickets: customer insert"
  ON public.ticket_requests FOR INSERT
  WITH CHECK (
    auth.uid() = customer_id
    AND public.get_my_role() = 'cliente'
  );

-- Cliente: può solo annullare la propria richiesta
CREATE POLICY "tickets: customer cancel"
  ON public.ticket_requests FOR UPDATE
  USING (auth.uid() = customer_id)
  WITH CHECK (auth.uid() = customer_id AND status = 'cancelled');

-- Commerciante: conferma/rifiuta le richieste per i propri eventi
CREATE POLICY "tickets: owner update status"
  ON public.ticket_requests FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM public.events e
      JOIN public.restaurants r ON r.id = e.restaurant_id
      WHERE e.id = event_id AND r.owner_id = auth.uid()
    )
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  POLICY: pickup_orders
-- ═══════════════════════════════════════════════════════════════════════════
-- Cliente vede solo i propri ordini
CREATE POLICY "pickup_orders: customer read own"
  ON public.pickup_orders FOR SELECT
  USING (auth.uid() = customer_id);

-- Il commerciante vede gli ordini del proprio locale
CREATE POLICY "pickup_orders: owner read venue"
  ON public.pickup_orders FOR SELECT
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );

-- Cliente autenticato può ordinare, solo se il locale ha attivato la funzione
CREATE POLICY "pickup_orders: customer insert"
  ON public.pickup_orders FOR INSERT
  WITH CHECK (
    auth.uid() = customer_id
    AND public.get_my_role() = 'cliente'
    AND EXISTS (
      SELECT 1 FROM public.restaurants r
      WHERE r.id = restaurant_id AND r.pickup_enabled = TRUE AND r.is_active = TRUE AND r.is_verified = TRUE
    )
  );

-- Cliente: può solo annullare il proprio ordine
CREATE POLICY "pickup_orders: customer cancel"
  ON public.pickup_orders FOR UPDATE
  USING (auth.uid() = customer_id)
  WITH CHECK (auth.uid() = customer_id AND status = 'annullato');

-- Commerciante: aggiorna lo stato degli ordini del proprio locale
CREATE POLICY "pickup_orders: owner update status"
  ON public.pickup_orders FOR UPDATE
  USING (
    EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = restaurant_id AND r.owner_id = auth.uid())
  );


-- ═══════════════════════════════════════════════════════════════════════════
--  VIEWS UTILI (read-only, sicure)
-- ═══════════════════════════════════════════════════════════════════════════

-- (vista restaurants_public unica, definita sopra subito dopo la tabella restaurants:
--  is_active + is_verified, con fallback copertina dalla galleria se non impostata)

-- La vista public.available_slots (su availability_slots, tabella legacy mai
-- letta dal codice live — la disponibilità reale viene da availability_schedules,
-- vedi src/lib/availability/service.ts) è stata rimossa perché inutilizzata e
-- segnalata come "Security Definer View" dal linter di Supabase senza alcun
-- beneficio: DROP VIEW IF EXISTS public.available_slots;


-- ═══════════════════════════════════════════════════════════════════════════
--  SEED DATA — dati di esempio per sviluppo
--  !! Rimuovere in produzione !!
-- ═══════════════════════════════════════════════════════════════════════════
/*
  Per usare i seed:
  1. Crea prima due utenti in Supabase Auth:
     - cliente@demo.com  / Demo1234! → ruolo: cliente
     - bar@demo.com      / Demo1234! → ruolo: commerciante
  2. Copia i loro UUID da Authentication → Users
  3. Sostituisci i placeholder qui sotto e lancia

  -- Esempio (decommentare e compilare):

  DO $$
  DECLARE
    v_cliente_id    UUID := 'UUID-DEL-CLIENTE-QUI';
    v_merchant_id   UUID := 'UUID-DEL-COMMERCIANTE-QUI';
    v_restaurant_id UUID;
  BEGIN
    -- Aggiorna profili (creati dal trigger handle_new_user)
    UPDATE public.profiles SET role = 'cliente'       WHERE id = v_cliente_id;
    UPDATE public.profiles SET role = 'commerciante'  WHERE id = v_merchant_id;

    -- Crea locale demo
    INSERT INTO public.restaurants (
      owner_id, name, slug, description, cuisine, neighborhood, city,
      price_range, rating, review_count, cover_image_url, urgency_label, social_proof
    )
    VALUES (
      v_merchant_id,
      'Spritz Brera',
      'spritz-brera',
      'Il miglior Aperol Spritz del quartiere, con cicchetti veneziani.',
      'Spritz Bar',
      'Brera',
      'Milano',
      '$$',
      4.8,
      124,
      'https://images.unsplash.com/photo-1551024709-8f23befc6f87?auto=format&fit=crop&w=800&q=80',
      'Quasi esaurito',
      '12 prenotazioni oggi'
    )
    RETURNING id INTO v_restaurant_id;

    -- Crea tavoli
    INSERT INTO public.tables (restaurant_id, name, capacity_min, capacity_max, is_outdoor)
    VALUES
      (v_restaurant_id, 'Bancone',      1, 4,  FALSE),
      (v_restaurant_id, 'Tavolo A',     2, 4,  FALSE),
      (v_restaurant_id, 'Tavolo B',     2, 6,  FALSE),
      (v_restaurant_id, 'Dehor 1',      2, 4,  TRUE),
      (v_restaurant_id, 'Dehor 2',      4, 8,  TRUE);

    -- Crea template disponibilità (ven-dom, 17:30–21:00)
    INSERT INTO public.availability_schedules (
      restaurant_id, days_of_week, start_time, end_time,
      total_seats, slot_duration_min, label
    )
    VALUES (
      v_restaurant_id,
      ARRAY['ven','sab','dom']::day_of_week[],
      '17:30', '21:00',
      40, 30,
      'Aperitivo serale'
    );

    -- Crea slot concreti per i prossimi 7 giorni
    INSERT INTO public.availability_slots (
      restaurant_id, date, start_time, end_time,
      total_seats, available_seats, discount_percent, label
    )
    VALUES
      (v_restaurant_id, CURRENT_DATE + 1, '17:30', '18:30', 40, 40, 15, 'Early bird'),
      (v_restaurant_id, CURRENT_DATE + 1, '18:30', '19:30', 40, 28, 0,  NULL),
      (v_restaurant_id, CURRENT_DATE + 1, '19:30', '20:30', 40, 12, 0,  'Quasi esaurito'),
      (v_restaurant_id, CURRENT_DATE + 2, '17:30', '18:30', 40, 40, 15, 'Early bird'),
      (v_restaurant_id, CURRENT_DATE + 2, '18:30', '19:30', 40, 35, 0,  NULL);

  END $$;
*/


-- ═══════════════════════════════════════════════════════════════════════════
--  RICHIESTE DI CALL (form "Ho un locale", step 3)
--  Accesso solo lato server (service role): nessuna policy = nessun accesso
--  da anon/authenticated, quindi i contatti dei locali non sono leggibili
--  dal client. La route /api/call-request scrive qui e manda la mail.
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.call_requests (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  contact_name TEXT NOT NULL,
  email        TEXT NOT NULL,
  phone        TEXT NOT NULL,
  venue_name   TEXT NOT NULL,
  address      TEXT,
  city         TEXT,
  avg_spend    TEXT,
  slot_date    DATE NOT NULL,
  slot_time    TEXT NOT NULL,
  event_source TEXT,
  status       TEXT NOT NULL DEFAULT 'new'
);
ALTER TABLE public.call_requests ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.call_requests TO service_role;


-- ═══════════════════════════════════════════════════════════════════════════
--  TRAFFICO SITO (analytics interne, anonime)
--  Nessun IP, nessuna cookie persistente: session_id è generato lato client
--  in sessionStorage (si azzera a fine sessione del browser) solo per
--  distinguere "visite" da "pagine viste" nello stesso giro di navigazione.
--  Accesso solo lato server (service role): la route /api/track scrive qui,
--  la dashboard /admin/traffico legge qui.
-- ═══════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.page_views (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  path         TEXT NOT NULL,
  referrer     TEXT,
  session_id   TEXT NOT NULL
);
ALTER TABLE public.page_views ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.page_views TO service_role;
CREATE INDEX idx_page_views_created_at ON public.page_views(created_at);
CREATE INDEX idx_page_views_path       ON public.page_views(path);


-- ═══════════════════════════════════════════════════════════════════════════
--  RIEPILOGO PERMESSI
-- ═══════════════════════════════════════════════════════════════════════════
/*
  Tabella               | Anonimo      | Cliente           | Commerciante (proprio)
  ─────────────────────────────────────────────────────────────────────────────────
  profiles              | –            | read/update own   | read/update own
  restaurants           | read active  | read active       | CRUD own
  restaurant_images     | read active  | read active       | CRUD own locale
  tables                | read active  | read active       | CRUD own locale
  availability_schedules| read active  | read active       | CRUD own locale
  availability_slots    | read future  | read future       | CRUD own / read all
  bookings              | –            | insert + own CRUD | read own venue / update status
  payments              | –            | read own          | read own venue
  reviews               | read public  | CRUD own          | –
  favorites             | –            | CRUD own          | –
  events                | read active  | read active       | CRUD own
  ticket_requests       | –            | insert+cancel own | read own venue / update status
*/
