import gsap from "gsap";
import { ScrollTrigger } from "gsap/ScrollTrigger";

gsap.registerPlugin(ScrollTrigger);
ScrollTrigger.config({ ignoreMobileResize: true });

export const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
export { gsap, ScrollTrigger };
