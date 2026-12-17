const LIST = [
  ["What do I need?", "A jailbroken iPhone on iOS 16 (rootless, rootful or roothide), TrollStore or TrollStore Lite, and a decrypted IPA of an app you own."],
  ["Will every app work?", "No. Some newer features have no iOS 16 version. Zircon checks every import and names what is missing instead of guessing."],
  ["Does it change my original app?", "No. It patches a copy and leaves the file you picked as it was. Copies are saved in /var/mobile/Documents/Zircon."],
  ["Does it remove DRM or sign-in checks?", "No. Zircon does not bypass DRM, sign-in or other security checks, and no patched apps are shared here."],
  ["Something broke. What now?", "Open an issue with the log from Settings, then Debug logs, plus your device, iOS version and jailbreak. Do not attach IPAs."],
];

export function Faq() {
  return (
    <section id="faq" aria-labelledby="faq-title" className="mx-auto grid max-w-6xl scroll-mt-20 gap-8 px-5 py-14 md:grid-cols-[1fr_1.6fr] md:py-24">
      <h2 id="faq-title" className="text-[clamp(2.25rem,8vw,4rem)] font-semibold leading-[1.05] tracking-[-0.04em]">Questions</h2>
      <div>
        {LIST.map(([q, a]) => (
          <details key={q} className="group border-t border-fg/10 last:border-b">
            <summary className="flex cursor-pointer list-none items-center justify-between gap-4 py-5 text-[17px] font-medium [&::-webkit-details-marker]:hidden">
              {q}
              <svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" aria-hidden className="shrink-0 text-dim transition-transform duration-300 group-open:rotate-45">
                <path d="M8 3v10M3 8h10" />
              </svg>
            </summary>
            <p className="pb-5 pr-8 text-pretty leading-relaxed text-dim">{a}</p>
          </details>
        ))}
      </div>
    </section>
  );
}
