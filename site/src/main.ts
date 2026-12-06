import "./style.css";
import { mountMark } from "./mark3d";
import { setupCopy } from "./copy";
import { setupApps } from "./apps";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

const mark = document.querySelector<HTMLElement>(".mark3d");
if (mark) mountMark(mark, reduced);
setupCopy(reduced);
setupApps(reduced);
