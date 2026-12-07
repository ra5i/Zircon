import "./style.css";
import { setupCopy } from "./copy";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
setupCopy();

// three.js loads in its own chunk so the page paints first.
const mark = document.querySelector<HTMLElement>(".mark3d");
if (mark) import("./mark3d").then(({ mountMark }) => mountMark(mark, reduced)).catch(() => mark.classList.add("flat"));
