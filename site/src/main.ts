import "./style.css";
import { setupCopy } from "./copy";
import { setupScroll } from "./scroll";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
setupCopy();
setupScroll();

// three.js loads in its own chunk so the page paints first.
const mark = document.querySelector<HTMLElement>(".mark3d");
if (mark) import("./mark3d").then(({ mountMark }) => mountMark(mark, reduced)).catch(() => mark.classList.add("flat"));
