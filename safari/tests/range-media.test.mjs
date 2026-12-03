import assert from "node:assert/strict";
import "../Extension/Resources/rules/range-media-convert.js";
const { convert } = globalThis.zirconRangeMedia;
const cases = [
  ["(width>=768px)", "(min-width: 768px)"],
  ["screen and (width<=543px)", "screen and (max-width: 543px)"],
  ["(width < 768px)", "(max-width: 767.99px)"],
  ["(width > 543px)", "(min-width: 543.01px)"],
  ["(width>=48rem)", "(min-width: 768px)"],
  ["screen and (width<=calc(48rem - .02px))", "screen and (max-width: 767.98px)"],
  ["(400px <= width <= 4000px)", "(min-width: 400px) and (max-width: 4000px)"],
  ["(1012px > width >= 768px)", "(max-width: 1011.99px) and (min-width: 768px)"],
  ["(768px <= width)", "(min-width: 768px)"],
  ["(min-width: 1px)", null],
  ["print", null],
  ["(prefers-reduced-motion: reduce) and (width >= 1px)", "(prefers-reduced-motion: reduce) and (min-width: 1px)"],
  ["(width>=768px), (orientation: landscape)", "(min-width: 768px), (orientation: landscape)"],
  ["(height <= 600px)", "(max-height: 600px)"],
  ["(resolution >= 2dppx)", "(min-resolution: 2dppx)"],
  ["(aspect-ratio >= 16/9)", "(min-aspect-ratio: 16/9)"],
  ["(aspect-ratio > 16/9)", null],           // no exact strict ratio form
  ["(width >= 10vw)", null],                 // unknown unit: leave alone
  ["(color-gamut: p3) and (width >= 1px)", "(color-gamut: p3) and (min-width: 1px)"],
  ["not all and (width >= 768px)", "not all and (min-width: 768px)"],
];
let n = 0;
for (const [input, want] of cases) { assert.equal(convert(input), want, input); n++; }
console.log(`range-media: ${n} cases pass`);
