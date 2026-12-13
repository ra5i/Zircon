// Fade sections in once, and keep the phone screen in step with the text beside it.
export function setupScroll(): void {
  const reveals = document.querySelectorAll<HTMLElement>(".reveal");
  const seen = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting && entry.boundingClientRect.top > 0) continue;
      entry.target.classList.add("in");
      seen.unobserve(entry.target);
    }
  }, { rootMargin: "0px 0px -8% 0px" });
  reveals.forEach((el) => seen.observe(el));

  const steps = document.querySelectorAll<HTMLElement>(".step");
  const shots = document.querySelectorAll<HTMLImageElement>(".screen img");
  const middle = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      const n = Number((entry.target as HTMLElement).dataset.step);
      steps.forEach((s, i) => s.classList.toggle("on", i === n));
      shots.forEach((s, i) => s.classList.toggle("on", i === n));
    }
  }, { rootMargin: "-45% 0px -45% 0px" });
  steps.forEach((s) => middle.observe(s));
}
