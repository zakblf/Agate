// The documentation site: docs/format, agate-mcp and the skill, built
// with Starlight. Pages are copied in by scripts/sync.mjs, so each stays
// in one place in the repository. SITE_URL and SITE_BASE say where the
// site is served (where.mjs). scripts/sync.mjs also writes llms.txt,
// llms-full.txt and a Markdown copy of each page, for an AI to read.
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import { base, site } from './where.mjs';

export default defineConfig({
	site,
	base,
	trailingSlash: 'always',
	integrations: [
		starlight({
			title: 'Agate',
			description:
				'Agate keeps a vault as plain files: Markdown notes with YAML frontmatter, in bases with a base.json. How those files work, and how to connect an AI to them.',
			logo: {
				light: './src/assets/lockup-black.svg',
				dark: './src/assets/lockup-white.svg',
				replacesTitle: true,
			},
			favicon: '/favicon.svg',
			social: [{ icon: 'github', label: 'GitHub', href: 'https://github.com/zakblf/Agate' }],
			customCss: ['./src/styles/agate.css'],
			lastUpdated: false,
			sidebar: [
				{
					label: 'Connect an AI',
					items: [
						{ label: 'agate-mcp', slug: 'mcp' },
						{ label: 'Agent skill', slug: 'skill' },
					],
				},
				{
					label: 'File format',
					items: [
						{ label: 'Overview', slug: 'format' },
						'format/vault',
						'format/notes',
						'format/bases',
						'format/fields',
						'format/views',
						'format/locking',
						'format/sync',
						'format/writing-safely',
						'format/recipes',
					],
				},
				{ label: 'Privacy', slug: 'privacy' },
			],
		}),
	],
});
