// Copies the pages the site shows from where they live in the repository
// (docs/format, docs/mcp.md, the skill, the privacy policy) into
// src/content/docs, the way Starlight wants them: the first heading
// becomes the page's title, and links between pages point to their routes.
// For an AI, it also writes into public/ a Markdown copy of each page
// (format/bases.md beside format/bases/), llms.txt, the index of those
// copies (https://llmstxt.org), and llms-full.txt, all of them in one file.
// The pages stay written for GitHub, where they are read too; what this
// makes is made again at every build and isn't committed.
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import { root } from '../where.mjs';

const site = join(dirname(fileURLToPath(import.meta.url)), '..');
const repo = join(site, '..');
const out = join(site, 'src/content/docs');

// Each page: where it is in the repository, and its route on the site.
const pages = [
	['docs/format/README.md', 'format', 'The layout of a vault, in short'],
	['docs/format/vault.md', 'format/vault', 'The folder, its bases and categories, .agate/vault.json'],
	['docs/format/notes.md', 'format/notes', 'Note files, frontmatter, tags, links, images'],
	['docs/format/bases.md', 'format/bases', 'base.json: icons, colors, templates, the values of PDFs and images'],
	['docs/format/fields.md', 'format/fields', 'The ten field types and the shape of their values'],
	['docs/format/views.md', 'format/views', 'List, cards, table, board, checklist; sorts, filters, groups'],
	['docs/format/locking.md', 'format/locking', 'What encryption writes to disk, and what never to touch'],
	['docs/format/sync.md', 'format/sync', 'iCloud Drive, conflict copies, deleted items, earlier versions'],
	['docs/format/writing-safely.md', 'format/writing-safely', 'The rules for any tool that writes to a vault'],
	['docs/format/recipes.md', 'format/recipes', 'Complete examples: a reading list, a task board, importing notes'],
	['docs/mcp.md', 'mcp', 'Install agate-mcp, connect Claude Code, Claude Desktop or Codex, the tools'],
	['skills/agate-vault/SKILL.md', 'skill', 'The format and the rules in one page, for an AI that works on the files'],
	['docs/PRIVACY.md', 'privacy'],
	['docs/PRIVACY.fr.md', 'privacy-fr'],
];
const routeOf = new Map(pages.map(([file, route]) => [file, route]));

// Files that are linked to but aren't pages: copied as they are.
const files = [
	['docs/format/schema/base.schema.json', 'format/schema/base.schema.json'],
	['docs/format/schema/vault.schema.json', 'format/schema/vault.schema.json'],
	['skills/agate-vault/SKILL.md', 'skills/agate-vault/SKILL.md'],
];
const fileOf = new Map(files);

const github = 'https://github.com/zakblf/Agate/blob/main/';

/**
 * The link to `target` (a path in the repository): relative to the page
 * at the route `from` on the site, or with `from` null, the whole address
 * of its Markdown copy.
 */
function link(from, target, hash) {
	if (from === null) {
		if (routeOf.has(target)) return `${root}${routeOf.get(target)}.md${hash}`;
		if (fileOf.has(target)) return root + fileOf.get(target) + hash;
		return github + target + hash;
	}
	let to;
	if (routeOf.has(target)) to = routeOf.get(target) + '/';
	else if (fileOf.has(target)) to = fileOf.get(target);
	else return github + target + hash;
	let path = posix.relative(from || '.', to) || '.';
	if (to.endsWith('/') && !path.endsWith('/')) path += '/';
	return path + hash;
}

/** `body` with its links to other files of the repository, outside code, made by `make`. */
function relink(file, body, make) {
	const dir = posix.dirname(file);
	const parts = body.split(/(```[\s\S]*?```|`[^`\n]*`)/);
	for (let i = 0; i < parts.length; i += 2) {
		parts[i] = parts[i].replace(/\]\(([^)\s]+?)(#[^)]*)?\)/g, (whole, target, hash = '') => {
			if (/^[a-z]+:/.test(target) || target.startsWith('#')) return whole;
			const resolved = posix.normalize(posix.join(dir, decodeURI(target)));
			if (!existsSync(join(repo, resolved))) throw new Error(`${file} links to ${target}, which doesn't exist`);
			return `](${make(resolved, hash)})`;
		});
	}
	return parts.join('');
}

function yamlString(text) {
	return JSON.stringify(text);
}

/** The first paragraph, as plain text, for the page's description. */
function description(body) {
	const paragraph = body
		.split(/\n\s*\n/)
		.map((block) => block.trim())
		.find((block) => block && !/^[#>|`*\-!<]/.test(block));
	if (!paragraph) return undefined;
	const text = paragraph
		.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/[*_`]/g, '')
		.replace(/\s+/g, ' ')
		.trim();
	return text.length > 200 ? text.slice(0, text.lastIndexOf(' ', 197)) + '…' : text;
}

const publicDir = join(site, 'public');
rmSync(out, { recursive: true, force: true });
for (const made of ['format', 'skills', 'mcp.md', 'skill.md', 'llms.txt', 'llms-full.txt']) {
	rmSync(join(publicDir, made), { recursive: true, force: true });
}

const forAI = [];
for (const [file, route, about] of pages) {
	let text = readFileSync(join(repo, file), 'utf8');
	// A skill's own frontmatter (its name and description for an agent).
	let skill = false;
	if (text.startsWith('---\n')) {
		skill = true;
		text = text.slice(text.indexOf('\n---\n', 4) + 5);
	}
	const heading = text.match(/^# (.+)\n/m);
	if (!heading) throw new Error(`${file} has no title`);
	const title = heading[1].trim();
	const source = text.slice(heading.index + heading[0].length).trimStart();

	let body = relink(file, source, (target, hash) => link(route + '/', target, hash));
	if (skill) {
		body =
			`This page is also a skill an agent can load: [SKILL.md](${link(route + '/', file, '')}). ` +
			`For Claude Code, copy its folder into \`~/.claude/skills/agate-vault/\`.\n\n` +
			body;
	}

	const frontmatter = [`title: ${yamlString(title)}`];
	const summary = description(source);
	if (summary) frontmatter.push(`description: ${yamlString(summary)}`);
	frontmatter.push(`editUrl: ${github.replace('/blob/', '/edit/')}${file}`);
	if (!about) frontmatter.push('pagefind: false');

	const target = join(out, route === 'format' ? 'format/index.md' : `${route}.md`);
	mkdirSync(dirname(target), { recursive: true });
	writeFileSync(target, `---\n${frontmatter.join('\n')}\n---\n\n${body}`);

	if (about) {
		const markdown = `# ${title}\n\n${relink(file, source, (target, hash) => link(null, target, hash))}`;
		const copy = join(publicDir, `${route}.md`);
		mkdirSync(dirname(copy), { recursive: true });
		writeFileSync(copy, markdown);
		forAI.push({ route, title, about, markdown });
	}
}

cpSync(join(site, 'src/home.mdx'), join(out, 'index.mdx'));

for (const [file, route] of files) {
	mkdirSync(dirname(join(publicDir, route)), { recursive: true });
	cpSync(join(repo, file), join(publicDir, route));
}

// llms.txt: what Agate is, then each page's Markdown copy, by section.
const summary =
	'Agate is a notes app for Mac and iPhone that keeps a vault as plain files: Markdown notes with YAML frontmatter, in bases (folders at the top of the vault), each with a base.json that defines its fields and views. These pages describe the files exactly, so that an AI or a script can read and change a vault and the app still opens it as meant. The format may change before 1.0.';
const entry = (route) => {
	const page = forAI.find((page) => page.route === route);
	return `- [${page.title}](${root}${route}.md): ${page.about}`;
};
const sections = [
	['Connecting an AI', ['mcp', 'skill']],
	[
		'The format',
		['format', 'format/vault', 'format/notes', 'format/bases', 'format/fields', 'format/views', 'format/writing-safely', 'format/recipes'],
	],
];
const listed = sections.flatMap(([, routes]) => routes);
const rest = forAI.map((page) => page.route).filter((route) => !listed.includes(route));
const llms = [
	'# Agate',
	'',
	`> ${summary}`,
	'',
	'An AI can work on a vault through agate-mcp, Agate\'s own tools over the Model Context Protocol, which read views as the app does and check every write, or on the files themselves by following "Changing a vault safely". It never touches what is locked.',
	'',
	`All the pages below in one file: ${root}llms-full.txt`,
	'',
	...sections.flatMap(([name, routes]) => [`## ${name}`, '', ...routes.map(entry), '']),
	'## Schemas',
	'',
	`- [base.schema.json](${root}format/schema/base.schema.json): JSON Schema 2020-12 of a base.json`,
	`- [vault.schema.json](${root}format/schema/vault.schema.json): JSON Schema 2020-12 of .agate/vault.json`,
	'',
	'## Optional',
	'',
	...rest.map(entry),
	'',
].join('\n');
writeFileSync(join(publicDir, 'llms.txt'), llms);
writeFileSync(
	join(publicDir, 'llms-full.txt'),
	`# Agate\n\n> ${summary}\n\n` +
		forAI.map((page) => `<!-- ${root}${page.route}/ -->\n\n${page.markdown.trimEnd()}\n`).join('\n---\n\n'),
);
console.log(`sync: ${pages.length} pages, ${forAI.length} Markdown copies, llms.txt and llms-full.txt`);
