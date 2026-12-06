import "./style.css";
import { animateMark } from "./mark";
import { refractGlass, trackLight } from "./glass";
import { setupCopy } from "./copy";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

const mark = document.querySelector<SVGSVGElement>(".hero .mark");
if (mark) animateMark(mark, reduced);
refractGlass(document.querySelectorAll<HTMLElement>(".glass"));
if (!reduced) trackLight(document.documentElement);
setupCopy();
