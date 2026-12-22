/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: { extend: {
    colors: { canvas: '#ffffff', ink: '#19212d', brand: '#176357', muted: '#626d7d', line: '#e4e8ee', input: '#d7dce5', soft: '#f7f8fa' },
    fontFamily: { sans: ['DM Sans', 'ui-sans-serif', 'system-ui', 'sans-serif'] },
  } },
  plugins: [],
};
