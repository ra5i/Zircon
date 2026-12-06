// Supported apps: search by name and filter by status, with an underline that slides to the chosen
// filter. The tools stay hidden until the list is long enough to need them.

export function setupApps(reduced: boolean): void {
  const list = document.getElementById("apps");
  const search = document.getElementById("app-search") as HTMLInputElement | null;
  const empty = document.getElementById("apps-empty");
  const count = document.getElementById("app-count");
  const group = document.querySelector<HTMLElement>(".filters");
  const tools = document.querySelector<HTMLElement>(".tools");
  if (!list || !search || !empty || !count || !group || !tools) return;

  const rows = Array.from(list.querySelectorAll<HTMLLIElement>(".app"));
  const buttons = Array.from(group.querySelectorAll<HTMLButtonElement>("button"));
  const pill = group.querySelector<HTMLElement>(".pill");
  let filter = "all";
  tools.hidden = rows.length < 6;

  // Hide filters that would show nothing, so every choice leads somewhere.
  for (const b of buttons) {
    const f = b.dataset.filter!;
    if (f !== "all" && !rows.some((r) => r.dataset.status === f)) b.hidden = true;
  }
  if (rows.length < 2) group.hidden = true;

  const movePill = () => {
    const on = buttons.find((b) => b.getAttribute("aria-checked") === "true");
    if (!on || !pill || tools.hidden || group.hidden) return;
    pill.style.width = `${on.offsetWidth}px`;
    pill.style.transform = `translateX(${on.offsetLeft}px)`;
  };

  const apply = () => {
    const q = search.value.trim().toLowerCase();
    let shown = 0;
    for (const row of rows) {
      const match = (!q || row.dataset.name!.includes(q)) && (filter === "all" || row.dataset.status === filter);
      row.hidden = !match;
      if (match) shown++;
    }
    empty.hidden = shown > 0;
    count.textContent = shown === rows.length ? `${rows.length}` : `${shown}/${rows.length}`;
  };

  search.addEventListener("input", apply);
  group.addEventListener("click", (event) => {
    const b = (event.target as HTMLElement).closest("button");
    if (!b) return;
    filter = b.dataset.filter!;
    buttons.forEach((x) => x.setAttribute("aria-checked", String(x === b)));
    b.scrollIntoView({ block: "nearest", inline: "nearest", behavior: reduced ? "auto" : "smooth" });
    movePill();
    apply();
  });
  // Arrow keys move between filters, as in a radio group.
  group.addEventListener("keydown", (event) => {
    if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
    const visible = buttons.filter((b) => !b.hidden);
    const i = visible.findIndex((b) => b === document.activeElement);
    const next = visible[(i + (event.key === "ArrowRight" ? 1 : visible.length - 1)) % visible.length];
    next.focus();
    next.click();
  });
  addEventListener("resize", movePill);
  document.fonts?.ready.then(movePill);
  movePill();
  apply();
}
