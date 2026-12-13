import { useRef, useState } from "react";

export function Get({ src }: { src: string }) {
  const [done, setDone] = useState(false);
  const ref = useRef<HTMLElement>(null);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(src);
    } catch {
      const r = document.createRange();
      r.selectNodeContents(ref.current!);
      getSelection()?.removeAllRanges();
      getSelection()?.addRange(r);
      if (!document.execCommand("copy")) return;
    }
    setDone(true);
    setTimeout(() => setDone(false), 1600);
  };
  return (
    <div className="max-w-md">
      <div className="grid grid-cols-2 gap-3">
        <a className="btn bg-fg text-bg hover:opacity-90" href={`sileo://source/${src}`}>Add to Sileo</a>
        <a className="btn border border-fg/10 bg-fg/5 hover:bg-fg/10" href={`zbra://sources/add/${src}`}>Add to Zebra</a>
      </div>
      <div className="mt-3 flex items-center gap-3 rounded-2xl border border-fg/10 py-1.5 pl-4 pr-1.5">
        <code ref={ref} translate="no" className="min-w-0 flex-1 truncate font-mono text-[13px] text-dim">{src}</code>
        <button type="button" onClick={copy} className="btn h-9 rounded-xl bg-fg/5 px-4 text-[13px] hover:bg-fg/10" aria-live="polite">
          {done ? "Copied" : "Copy"}
        </button>
      </div>
    </div>
  );
}
