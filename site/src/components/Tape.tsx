const WORDS = ["New bundle ID", "New app icon", "Open from AirDrop", "Rootless", "Rootful", "roothide", "Sileo", "Zebra"];

export function Tape() {
  const run = (hide: boolean) => (
    <ul aria-hidden={hide} className="flex shrink-0 items-center">
      {WORDS.map((w) => (
        <li key={w} className="flex items-center whitespace-nowrap text-4xl font-medium tracking-[-0.03em] md:text-7xl">
          <span className="px-5 md:px-8">{w}</span>
          <img src="./favicon.svg" alt="" className="h-5 w-5 opacity-40 md:h-8 md:w-8" />
        </li>
      ))}
    </ul>
  );
  return (
    <div className="overflow-hidden py-6">
      <div className="-mx-3 -rotate-2 overflow-hidden bg-fg py-4 text-bg md:py-6">
        <div className="slide flex w-max">{run(false)}{run(true)}</div>
      </div>
    </div>
  );
}
