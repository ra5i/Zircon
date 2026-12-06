import "./style.css";
import { mountMark } from "./mark3d";
import { setupCopy } from "./copy";
import { setupApps } from "./apps";
import { setupButtons } from "./buttons";

const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;

const mark = document.querySelector<HTMLElement>(".mark3d");
if (mark) mountMark(mark, reduced);
setupCopy(reduced);
setupApps(reduced);
setupButtons(reduced);
