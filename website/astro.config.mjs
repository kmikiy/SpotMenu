// @ts-check

import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'astro/config';

import react from '@astrojs/react';

// https://astro.build/config
export default defineConfig({
  site: 'https://kmikiy.github.io',
  base: '/SpotMenu',
  compressHTML: true, // Astro 7's 'jsx' default drops spaces between inline elements
  vite: {
    plugins: [tailwindcss()],
  },
  integrations: [react()],
});