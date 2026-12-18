// @ts-check
import { defineConfig } from 'astro/config';

// https://astro.build/config
export default defineConfig({
  site: 'https://kmikiy.github.io',
  base: '/SpotMenu',
  compressHTML: true, // Astro 7's 'jsx' default drops spaces between inline elements
});
