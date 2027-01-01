// @ts-check
import { readFileSync } from 'node:fs';
import starlight from '@astrojs/starlight';
import { defineConfig } from 'astro/config';
import starlightLinksValidator from 'starlight-links-validator';

const { guides, modules } = JSON.parse(readFileSync(new URL('./src/sidebar.json', import.meta.url), 'utf8'));

export default defineConfig({
	site: 'https://andrian-syh.github.io',
	base: '/twill',
	integrations: [
		starlight({
			title: 'Twill',
			description: 'A Luau framework for Roblox.',
			logo: { light: './src/assets/logo-light.svg', dark: './src/assets/logo-dark.svg', alt: '' },
			head: [
				{ tag: 'meta', attrs: { property: 'og:image', content: 'https://andrian-syh.github.io/twill/social.png' } },
				{ tag: 'meta', attrs: { property: 'og:image:alt', content: 'Twill, a Luau framework for Roblox' } },
			],
			customCss: ['./src/styles/site.css'],
			expressiveCode: { themes: ['github-dark-default', 'github-light-default'] },
			plugins: [starlightLinksValidator()],
			social: [{ icon: 'github', label: 'GitHub', href: 'https://github.com/andrian-syh/twill' }],
			sidebar: [
				{ label: 'Get started', slug: 'start' },
				{ label: 'Guides', items: guides },
				{ label: 'Modules', items: [{ label: 'All modules', slug: 'reference' }, ...modules] },
				{ label: 'Changelog', slug: 'changelog' },
			],
		}),
	],
});
