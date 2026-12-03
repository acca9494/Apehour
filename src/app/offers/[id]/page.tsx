"use client";

import { useEffect, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useParams } from "next/navigation";
import { getOfferById, type PublicOffer } from "@/lib/offers/service";

export default function OfferDetailPage() {
  const params = useParams<{ id: string }>();
  const [offer, setOffer] = useState<PublicOffer | null | undefined>(undefined);

  useEffect(() => {
    window.scrollTo(0, 0);
    getOfferById(params.id).then(setOffer).catch(() => setOffer(null));
  }, [params.id]);

  if (offer === undefined) return null;

  if (!offer) {
    return (
      <div className="event-detail">
        <div className="event-detail__body" style={{ paddingTop: "3rem" }}>
          <div className="dash-empty">
            <p>Promozione non trovata.</p>
            <div style={{ marginTop: "0.75rem" }}>
              <Link href="/offers" className="clay-button clay-button--primary">← Tutte le promozioni</Link>
            </div>
          </div>
        </div>
      </div>
    );
  }

  const cover = offer.image ?? offer.restaurantImage;

  return (
    <div className="event-detail">

      <div className="event-detail__hero">
        <Link href="/offers" className="detail-back-btn" aria-label="Torna alle promozioni">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round">
            <path d="m15 18-6-6 6-6" />
          </svg>
        </Link>
        <Image src={cover} alt="" aria-hidden="true" fill sizes="100vw" className="event-detail__hero-bg" />
        <Image src={cover} alt={offer.title} fill priority sizes="100vw" className="event-detail__hero-img" />
        <div className="event-detail__hero-overlay" />
        <div className="event-detail__hero-content">
          <span className="event-detail__category">{offer.restaurantName}</span>
          <h1 className="event-detail__title">{offer.title}</h1>
        </div>
      </div>

      <div className="event-detail__body">

        <section className="event-detail__section">
          <h2>La promozione</h2>
          <p className="event-detail__desc" style={{ whiteSpace: "pre-line" }}>{offer.description}</p>
        </section>

        {offer.gallery && offer.gallery.length > 0 && (
          <section className="event-detail__section">
            <h2>Galleria</h2>
            <div className="event-detail__gallery">
              {offer.gallery.map((src, i) => (
                <div key={i} className="event-detail__gallery-img-wrap">
                  <Image
                    src={src}
                    alt={`${offer.title} - foto ${i + 2}`}
                    fill
                    sizes="(max-width: 768px) 50vw, 300px"
                    className="event-detail__gallery-img"
                  />
                </div>
              ))}
            </div>
          </section>
        )}

        <section className="event-detail__section">
          <h2>Il locale</h2>
          <Link href={`/restaurants/${offer.restaurantSlug}`} className="event-detail__venue-card">
            <div className="event-detail__venue-img-wrap">
              <Image
                src={offer.restaurantImage}
                alt={offer.restaurantName}
                fill
                sizes="(max-width: 768px) 100vw, 400px"
                className="event-detail__venue-img"
              />
            </div>
            <div className="event-detail__venue-info">
              <h3>{offer.restaurantName}</h3>
              <p className="event-detail__venue-address">{offer.restaurantAddress}</p>
              <div className="event-detail__venue-meta">
                <span>⭐ {offer.restaurantRating} ({offer.restaurantReviewCount})</span>
              </div>
            </div>
          </Link>
        </section>

        <div className="event-detail__cta">
          <Link href="/offers" className="event-detail__back">← Tutte le promozioni</Link>
        </div>

      </div>
    </div>
  );
}
