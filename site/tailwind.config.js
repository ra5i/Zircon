const v = (name) => `rgb(var(--${name}) / <alpha-value>)`;

export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: { bg: v("bg"), card: v("card"), fg: v("fg"), dim: v("dim") },
      fontFamily: {
        sans: ["Geist Variable", "-apple-system", "system-ui", "sans-serif"],
        mono: ["Geist Mono Variable", "ui-monospace", "monospace"],
      },
    },
  },
};
