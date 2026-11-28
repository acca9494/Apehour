"use client";

import { useState } from "react";

export interface VenueMonthlyRow {
  label: string;
  visits: number;
  bookings: number;
}

export interface VenueMonthlyEntry {
  id: string;
  name: string;
  months: VenueMonthlyRow[];
}

export function VenueMonthlyStats({ venues }: { venues: VenueMonthlyEntry[] }) {
  const [selectedId, setSelectedId] = useState(venues[0]?.id ?? "");

  if (venues.length === 0) return null;

  const selected = venues.find((v) => v.id === selectedId) ?? venues[0]!;

  return (
    <div className="dash-card" style={{ marginTop: "1rem" }}>
      <div style={{ display: "flex", alignItems: "center", gap: "0.75rem", marginBottom: "0.75rem", flexWrap: "wrap" }}>
        <label htmlFor="venue-monthly-select" style={{ fontWeight: 700, fontSize: "0.9rem" }}>
          Locale:
        </label>
        <select
          id="venue-monthly-select"
          value={selected.id}
          onChange={(e) => setSelectedId(e.target.value)}
          className="dash-select"
        >
          {venues.map((v) => (
            <option key={v.id} value={v.id}>{v.name}</option>
          ))}
        </select>
      </div>
      <table className="dash-table admin-table">
        <thead>
          <tr>
            <th>Mese</th>
            <th>Visite</th>
            <th>Prenotazioni</th>
          </tr>
        </thead>
        <tbody>
          {selected.months.map((m) => (
            <tr key={m.label} className="admin-table__row">
              <td>{m.label}</td>
              <td>{m.visits}</td>
              <td>{m.bookings}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
