export function Nav() {
  return (
    <header className="fixed inset-x-0 z-20 px-3" style={{ top: "max(12px, env(safe-area-inset-top))" }}>
      <nav className="glass mx-auto flex h-12 max-w-xl items-center gap-1 rounded-full pl-5 pr-2 text-sm">
        <a href="#top" className="mr-auto font-semibold" translate="no">Zircon</a>
        <a href="#how" className="rounded-full px-3 py-2 text-dim hover:text-fg">How it works</a>
        <a href="#packages" className="rounded-full px-3 py-2 text-dim hover:text-fg">Packages</a>
        <a href="https://github.com/ra5i/Zircon" className="hidden rounded-full px-3 py-2 text-dim hover:text-fg sm:block">GitHub</a>
      </nav>
    </header>
  );
}
