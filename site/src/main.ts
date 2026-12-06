import "./style.css";
import { animateMark } from "./mark";
import { setupCopy } from "./copy";
import { setupApps } from "./apps";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

const mark = document.querySelector<SVGSVGElement>(".hero .mark");
if (mark) animateMark(mark, reduced);
setupCopy();
setupApps(reduced);
