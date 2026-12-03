"use client";

import { useEffect, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useParams } from "next/navigation";
import { getEventBySlug, isEventPast } from "@/lib/events/service";
import { getRestaurantBySlugClient } from "@/lib/services/restaurants.client";
import { TicketPurchaseForm } from "@/components/booking/ticket-purchase-form";
import type { EventItem } from "@/lib/data/events";
import type { Restaurant } from "@/lib/types";
import { PRICE_INFO } from "@/lib/price-tiers";

export default function EventDetailPage() {
  const params = useParams<{ slug: string }>();
  const [event, setEvent] = useState<EventItem | null | undefined>(undefined);
  const [restaurant, setRestaurant] = useState<Restaurant | null>(null);

  useEffect(() => {
    window.scrollTo(0, 0);
    const slug = params.slug;
    getEventBySlug(slug).then(async (ev) => {
      setEvent(ev);
      if (ev?.restaurantSlug) {
        setRestaurant(await getRestaurantBySlugClient(ev.restaurantSlug));
      }
    });
  }, [params.slug]);

  if (event === undefined) return null;

  if (!event) {
    return (
      <div className="event-detail">
        <div className="event-detail__body" style={{ paddingTop: "3rem" }}>
          <div className="dash-empty">
            <p>Evento non trovato.</p>
            <div style={{ marginTop: "0.75rem" }}>
              <Link href="/events" className="clay-button clay-button--primary">← Tutti gli eventi</Link>
            </div>
          </div>
        </div>
      </div>
    );
  }

  const eventPast = isEventPast(event.eventDateRaw, event.eventEndDateRaw);

  return (
    <div className="event-detail">

      {/* ── Hero ── */}
      <div className="event-detail__hero">
        <Link href="/events" className="detail-back-btn" aria-label="Torna agli eventi">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round">
            <path d="m15 18-6-6 6-6" />
          </svg>
        </Link>
        <Image
          src={event.image}
          alt=""
          aria-hidden="true"
          fill
          sizes="100vw"
          className="event-detail__hero-bg"
        />
        <Image
          src={event.image}
          alt={event.title}
          fill
          priority
          sizes="100vw"
          className="event-detail__hero-img"
        />
        <div className="event-detail__hero-overlay" />
        <div className="event-detail__hero-content">
          <span className="event-detail__category">{event.category}</span>
          <h1 className="event-detail__title">{event.title}</h1>
          <p className="event-detail__meta">{event.date} · {event.location}</p>
          <div className="event-detail__badges">
            {eventPast ? (
              <span className="event-detail__price event-detail__price--past">Evento passato</span>
            ) : (
              <span className="event-detail__price">{event.price}</span>
            )}
          </div>
        </div>
      </div>

      <div className="event-detail__body">

        {/* ── Description ── */}
        <section className="event-detail__section">
          <h2>L&apos;evento</h2>
          <p className="event-detail__desc">{event.description}</p>
        </section>

        {/* ── Gallery ── */}
        {event.gallery && event.gallery.length > 0 && (
          <section className="event-detail__section">
            <h2>Galleria</h2>
            <div className="event-detail__gallery">
              {event.gallery.map((src, i) => (
                <div key={i} className="event-detail__gallery-img-wrap">
                  <Image
                    src={src}
                    alt={`${event.title} - foto ${i + 2}`}
                    fill
                    sizes="(max-width: 768px) 50vw, 300px"
                    className="event-detail__gallery-img"
                  />
                </div>
              ))}
            </div>
          </section>
        )}

        {/* ── Details ── */}
        <section className="event-detail__section">
          <h2>Dettagli</h2>
          <div className="event-detail__info-grid">
            <div className="event-detail__info-item">
              <span className="event-detail__info-label">📅 Data e ora</span>
              <span className="event-detail__info-value">{event.date}</span>
            </div>
            <div className="event-detail__info-item">
              <span className="event-detail__info-label">📍 Dove</span>
              <span className="event-detail__info-value">{event.location}</span>
            </div>
            <div className="event-detail__info-item">
              <span className="event-detail__info-label">🎟️ Prezzo</span>
              <span className="event-detail__info-value">{event.price}</span>
            </div>
          </div>
        </section>

        {/* ── Associated restaurant ── */}
        {restaurant && (
          <section className="event-detail__section">
            <h2>Il locale</h2>
            <Link href={`/restaurants/${restaurant.slug}`} className="event-detail__venue-card">
              <div className="event-detail__venue-img-wrap">
                <Image
                  src={restaurant.heroImage}
                  alt={restaurant.name}
                  fill
                  sizes="(max-width: 768px) 100vw, 400px"
                  className="event-detail__venue-img"
                />
              </div>
              <div className="event-detail__venue-info">
                <h3>{restaurant.name}</h3>
                <p className="event-detail__venue-address">{restaurant.address}</p>
                <div className="event-detail__venue-meta">
                  <span>⭐ {restaurant.rating} ({restaurant.reviewCount})</span>
                  <span>{PRICE_INFO[restaurant.priceRange].budget}</span>
                  {restaurant.discount && (
                    <span className="event-detail__venue-discount">−{restaurant.discount}%</span>
                  )}
                </div>
              </div>
            </Link>
          </section>
        )}

        {/* ── Prenotazione ── */}
        <section className="event-detail__section" id="biglietti">
          {eventPast ? (
            <div className="event-detail__past-notice">
              <p>Questo evento si è già svolto, non è più possibile prenotare.</p>
            </div>
          ) : event.bookingPhone ? (
            <aside className="booking-panel" aria-label="Prenota telefonicamente">
              <div className="bp-header">
                <p className="eyebrow">Prenotazione telefonica</p>
                <p className="bp-social-proof">{event.date} · {event.location}</p>
                <p className="bp-cancel-note">Posti limitati: chiama o scrivi su WhatsApp per prenotare il tuo posto.</p>
              </div>
              <a href={`tel:${event.bookingPhone.replace(/\s+/g, "")}`} className="clay-button clay-button--primary bp-cta">
                Chiama {event.bookingPhone}
              </a>
            </aside>
          ) : (
            <TicketPurchaseForm event={event} />
          )}
        </section>

        {/* ── Back link ── */}
        <div className="event-detail__cta">
          <Link href="/events" className="event-detail__back">← Tutti gli eventi</Link>
        </div>

      </div>
    </div>
  );
}
