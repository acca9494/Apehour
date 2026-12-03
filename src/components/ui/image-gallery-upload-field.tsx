"use client";

import { useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";

const BUCKET = "uploads";
const MAX_SIZE_BYTES = 5 * 1024 * 1024;

export function ImageGalleryUploadField({
  label,
  value,
  onChange,
}: {
  label: string;
  value: string[];
  onChange: (urls: string[]) => void;
}) {
  const [dragOver, setDragOver] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);

  async function uploadFiles(files: FileList | File[]) {
    setError(null);
    const list = Array.from(files);
    const tooBig = list.find((f) => f.size > MAX_SIZE_BYTES);
    if (tooBig) {
      setError("Immagine troppo grande (max 5MB)");
      return;
    }
    setUploading(true);
    try {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("Devi essere loggato per caricare un'immagine");

      const uploaded: string[] = [];
      for (const file of list) {
        const ext = file.name.split(".").pop() ?? "jpg";
        const path = `${user.id}/${Date.now()}-${Math.random().toString(36).slice(2)}.${ext}`;
        const { error: uploadErr } = await supabase.storage.from(BUCKET).upload(path, file, { upsert: false });
        if (uploadErr) throw uploadErr;
        uploaded.push(supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl);
      }
      onChange([...value, ...uploaded]);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Caricamento fallito");
    } finally {
      setUploading(false);
    }
  }

  function handleDrop(e: React.DragEvent) {
    e.preventDefault();
    setDragOver(false);
    if (e.dataTransfer.files?.length) uploadFiles(e.dataTransfer.files);
  }

  function removeAt(i: number) {
    onChange(value.filter((_, idx) => idx !== i));
  }

  return (
    <div>
      <span className="auth-form__label" style={{ display: "block", marginBottom: "0.5rem" }}>{label}</span>

      {value.length > 0 && (
        <div style={{ display: "flex", flexWrap: "wrap", gap: "0.5rem", marginBottom: "0.5rem" }}>
          {value.map((url, i) => (
            <div key={url} style={{ position: "relative", width: 90, height: 90, borderRadius: 10, overflow: "hidden", border: "1.5px solid var(--border)" }}>
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={url} alt="" style={{ width: "100%", height: "100%", objectFit: "cover", display: "block" }} />
              <button
                type="button"
                onClick={() => removeAt(i)}
                aria-label="Rimuovi immagine"
                style={{
                  position: "absolute", top: 2, right: 2, width: 20, height: 20, borderRadius: "50%",
                  background: "rgba(0,0,0,0.65)", color: "#fff", border: "none", cursor: "pointer",
                  fontSize: "0.75rem", lineHeight: 1,
                }}
              >
                ×
              </button>
            </div>
          ))}
        </div>
      )}

      <div
        className={`apejobs-cv-drop${dragOver ? " is-dragover" : ""}`}
        onDragOver={(e) => { e.preventDefault(); setDragOver(true); }}
        onDragLeave={() => setDragOver(false)}
        onDrop={handleDrop}
        onClick={() => !uploading && inputRef.current?.click()}
      >
        {uploading ? <span>Caricamento…</span> : <span>Trascina qui una o più immagini, o clicca per selezionarle</span>}
      </div>
      {error && <p style={{ color: "#e04c4c", fontSize: "0.8rem", marginTop: "0.4rem" }}>{error}</p>}
      <input
        ref={inputRef}
        type="file"
        accept="image/*"
        multiple
        style={{ display: "none" }}
        onChange={(e) => { if (e.target.files?.length) uploadFiles(e.target.files); e.target.value = ""; }}
      />
    </div>
  );
}
