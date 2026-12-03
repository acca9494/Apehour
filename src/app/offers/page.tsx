"use client";

import { useEffect, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { getAllActiveOffers, type PublicOffer } from "@/lib/offers/service";
import { ScrollHintGrid } from "@/components/home/home-sections";

const APE_LABEL: Record<string, string> = {
  "vespa-sprint": "Vespa Sprint",
  "ape-plus": "Ape Plus",
  "bombo-queen": "Bombo Queen",
};

export default function OffersPage() {
  const [offers, setOffers] = useState<PublicOffer[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    getAllActiveOffers()
      .then(setOffers)
      .catch(() => {})
      .finally(() => setLoading(false));
  }, []);

  return (
    <div className="offers-page">

      <div className="offers-page__header">
        <span className="eyebrow">Promozioni attive</span>
        <h1>Le promozioni dei locali</h1>
        <p className="offers-page__sub">Sconti, novità stagionali e proposte speciali dai locali del Lazio.</p>
      </div>

      {loading ? (
        <p className="dash-empty">Caricamento…</p>
      ) : offers.length === 0 ? (
        <p className="dash-empty">Nessuna offerta attiva al momento.</p>
      ) : (
        <ScrollHintGrid className="offers-page__grid">
          {offers.map((promo) => (
            <Link
              key={promo.id}
              href={promo.image ? `/offers/${promo.id}` : `/restaurants/${promo.restaurantSlug}`}
              className="offer-detail-card"
            >
              <div className="offer-detail-card__img-wrap">
                <Image
                  src={promo.image ?? promo.restaurantImage}
                  alt={promo.title}
                  fill
                  sizes="(max-width: 768px) 100vw, (max-width: 1200px) 50vw, 33vw"
                  className="offer-detail-card__img"
                />
                {!promo.image && promo.discount > 0 && (
                  <span className="discount-badge">-{promo.discount}%</span>
                )}
                {promo.apeType && (
                  <span className="offer-detail-card__ape-badge">
                    {APE_LABEL[promo.apeType]}
                  </span>
                )}
              </div>
              <div className="offer-detail-card__body">
                <div className="offer-detail-card__venue">
                  <h2>{promo.restaurantName}</h2>
                </div>
                <h3 className="offer-detail-card__promo-title">{promo.title}</h3>
                <p className="offer-detail-card__desc">{promo.description}</p>
                <div className="offer-detail-card__meta">
                  <span className="offer-detail-card__rating">⭐ {promo.restaurantRating} ({promo.restaurantReviewCount})</span>
                  <span className="offer-detail-card__address">{promo.restaurantAddress}</span>
                </div>
                <span className="offer-detail-card__cta">Scopri di più →</span>
              </div>
            </Link>
          ))}
        </ScrollHintGrid>
      )}

    </div>
  );
}
