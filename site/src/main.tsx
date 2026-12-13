import "@fontsource-variable/geist";
import "@fontsource-variable/geist-mono";
import "./style.css";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { App } from "./App";

const el = document.getElementById("root")!;
createRoot(el).render(<StrictMode><App src={el.dataset.source!} /></StrictMode>);
