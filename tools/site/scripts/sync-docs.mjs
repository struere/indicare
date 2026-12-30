#!/usr/bin/env node
// Syncs Indicare's authoritative markdown sources into Starlight's content tree
// and extracts structured metadata for the landing page.

import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { REPO_BRANCH, REPO_URL, withBase } from '../src/lib/site.mjs';

const SITE_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ROOT = path.resolve(SITE_DIR, '../..');
const REPO_BLOB = `${REPO_URL}/blob/${REPO_BRANCH}`;

function fail(message) {
	throw new Error(message);
}

function assert(condition, message) {
	if (!condition) fail(message);
}

function readText(rel) {
	return readFileSync(path.join(ROOT, rel), 'utf8').replace(/\r\n/g, '\n');
}

function writeOut(absPath, content) {
	mkdirSync(path.dirname(absPath), { recursive: true });
	writeFileSync(absPath, content.endsWith('\n') ? content : `${content}\n`, 'utf8');
}

function writeJson(rel, value) {
	writeOut(path.join(SITE_DIR, rel), JSON.stringify(value, null, '\t'));
}

// ---------------------------------------------------------------------------
// Markdown scanner
// ---------------------------------------------------------------------------

function classify(lines) {
	const kinds = new Array(lines.length).fill('text');
	let fence = null;
	for (let i = 0; i < lines.length; i++) {
		const m = lines[i].match(/^ {0,3}(`{3,}|~{3,})/);
		if (fence) {
			kinds[i] = 'fence';
			if (m && m[1][0] === fence[0] && m[1].length >= fence.length) fence = null;
		} else if (m) {
			kinds[i] = 'fence';
			fence = m[1];
		}
	}
	return kinds;
}

function headingsOf(lines) {
	const kinds = classify(lines);
	const out = [];
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] !== 'text') continue;
		const m = lines[i].match(/^(#{1,6})\s+(.+?)\s*#*\s*$/);
		if (m) out.push({ level: m[1].length, text: m[2], index: i });
	}
	return out;
}

function trimBlank(lines) {
	let a = 0;
	let b = lines.length;
	while (a < b && lines[a].trim() === '') a++;
	while (b > a && lines[b - 1].trim() === '') b--;
	return lines.slice(a, b);
}

function section(markdown, level, matcher, label) {
	const lines = markdown.split('\n');
	const heads = headingsOf(lines);
	const found = heads.filter((h) => h.level === level && (typeof matcher === 'string' ? h.text === matcher : matcher(h.text)));
	assert(found.length === 1, `expected exactly one ${'#'.repeat(level)} section "${label ?? matcher}", found ${found.length}`);
	const head = found[0];
	const next = heads.find((h) => h.index > head.index && h.level <= level);
	const end = next ? next.index : lines.length;
	return { title: head.text, level, body: trimBlank(lines.slice(head.index + 1, end)).join('\n') };
}

function stripH1(markdown, file) {
	const lines = markdown.split('\n');
	let first = 0;
	while (first < lines.length && lines[first].trim() === '') first++;
	assert(/^# \S/.test(lines[first] ?? ''), `${file} does not start with a "# Title" line`);
	const rest = lines.slice(first + 1);
	const others = headingsOf(rest).filter((h) => h.level === 1);
	assert(others.length === 0, `${file} has a second level-1 heading: "${others[0]?.text}"`);
	return trimBlank(rest).join('\n');
}

function fencedBlocks(markdown) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	const blocks = [];
	let i = 0;
	while (i < lines.length) {
		if (kinds[i] === 'fence') {
			const open = lines[i].match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
			const info = (open?.[2] ?? '').trim();
			const start = i + 1;
			i++;
			while (i < lines.length && kinds[i] === 'fence') {
				const close = lines[i].match(/^ {0,3}(`{3,}|~{3,})\s*$/);
				if (close && close[1][0] === open[1][0] && close[1].length >= open[1].length) break;
				i++;
			}
			blocks.push({ info, code: lines.slice(start, i).join('\n') });
		}
		i++;
	}
	return blocks;
}

// ---------------------------------------------------------------------------
// Link rewriting & markdown transforms
// ---------------------------------------------------------------------------

const FILE_ROUTES = new Map([
	['benchmarks/bench.luau', `${REPO_BLOB}/benchmarks/bench.luau`],
	['LICENSE', `${REPO_BLOB}/LICENSE`],
]);

// The benchmark writes plain, unquoted fields. Compare all four runs by case
// and verify the README subset before publishing any downloads.
function syncBenchmarks(markdown) {
	const runs = [];
	for (const mode of ['interpreted', 'native']) {
		for (const phase of ['before', 'after']) {
			const file = `${phase}-${mode}.csv`;
			const source = `benchmarks/results/${file}`;
			const csv = readText(source);
			const [header, ...lines] = csv.trim().split('\n');
			assert(header === 'mode,case,iterations,rounds,median_ms,heap_bytes_per_op,casts,deliveries,mask', source);
			const rows = new Map();
			for (const line of lines) {
				const [runtime, name, iterations, rounds, ms, heap, casts, deliveries, mask] = line.split(',');
				assert(runtime === mode && iterations === '2000' && rounds === '11' && mask === '0x5555', line);
				assert(name && !rows.has(name) && Number(ms) > 0 && Number(heap) >= 0, line);
				const counts = `${casts}/${deliveries}`;
				if (runs.length) assert(runs[0].get(name)?.counts === counts, `${source} count drift for ${name}`);
				rows.set(name, { ms, heap, counts });
			}
			assert(rows.size === 25, `${source} needs 25 cases`);
			runs.push(rows);
			writeOut(path.join(SITE_DIR, 'public/data', file), csv);
			FILE_ROUTES.set(source, withBase(`/data/${file}`));
		}
	}
	const shown = markdown.split('\n').filter((line) => line.startsWith('| `'));
	assert(shown.length > 0, 'Missing README benchmark rows');
	for (const line of shown) {
		const name = line.split('`')[1];
		const [a, b, c, d] = runs.map((run) => run.get(name));
		assert(a && line === `| \`${name}\` | ${a.ms} / ${b.ms} | ${c.ms} / ${d.ms} | ${a.heap} / ${b.heap} |`, `Stale README benchmark: ${name}`);
	}
}

let rewrittenLinkCount = 0;

function rewriteHref(href, { srcFile }) {
	if (/^(https?:|mailto:|data:)/i.test(href)) return href;
	if (href === '#checking-it-against-the-real-mouse') {
		rewrittenLinkCount++;
		return withBase('/studio-verification/#checking-it-against-the-real-mouse');
	}
	if (href.startsWith('#')) return href;

	const [rawPath, hash = ''] = href.split('#');
	const resolved = path.posix.normalize(path.posix.join(path.posix.dirname(srcFile), rawPath));
	const mapped = FILE_ROUTES.get(resolved);
	assert(mapped !== undefined, `${srcFile}: unmapped relative link "${href}" (resolved "${resolved}")`);
	rewrittenLinkCount++;
	return hash ? `${mapped}#${hash}` : mapped;
}

function rewriteInlineLinks(line, ctx) {
	let out = '';
	let i = 0;
	while (i < line.length) {
		if (line[i] === '`') {
			let tickEnd = i;
			while (tickEnd < line.length && line[tickEnd] === '`') tickEnd++;
			const ticks = line.slice(i, tickEnd);
			const close = line.indexOf(ticks, tickEnd);
			if (close !== -1) {
				out += line.slice(i, close + ticks.length);
				i = close + ticks.length;
				continue;
			}
		}
		if (line[i] === '[' && (i === 0 || line[i - 1] !== '!')) {
			const closeBracket = line.indexOf('](', i);
			if (closeBracket !== -1) {
				let depth = 1;
				let j = closeBracket + 2;
				while (j < line.length && depth > 0) {
					if (line[j] === '(') depth++;
					else if (line[j] === ')') depth--;
					j++;
				}
				if (depth === 0) {
					const label = line.slice(i + 1, closeBracket);
					const href = line.slice(closeBracket + 2, j - 1).trim();
					const rewritten = rewriteHref(href, ctx);
					out += `[${label}](${rewritten})`;
					i = j;
					continue;
				}
			}
		}
		out += line[i];
		i++;
	}
	return out;
}

function transform(markdown, ctx) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	return lines
		.map((line, i) => {
			if (kinds[i] === 'fence') {
				const open = line.match(/^( {0,3}`{3,})lua(\s*)$/);
				if (open) return `${open[1]}luau${open[2]}`;
				return line;
			}
			return rewriteInlineLinks(line, ctx);
		})
		.join('\n');
}

function frontmatter({ title, description, template }) {
	const lines = [
		'---',
		`title: ${JSON.stringify(title)}`,
		`description: ${JSON.stringify(description)}`,
	];
	if (template) lines.push(`template: ${template}`);
	lines.push('editUrl: false');
	lines.push('---', '');
	return lines.join('\n');
}

function assertMdxSafe(filename, content) {
	const lines = content.split('\n');
	const kinds = classify(lines);
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] === 'fence') continue;
		if (/^import\s/.test(lines[i]) || /^export\s/.test(lines[i])) continue;
		if (/<\w/.test(lines[i]) && !/^<\/?(HomeLanding|MdFragment)\b/.test(lines[i].trim())) {
			fail(`${filename}:${i + 1}: unexpected raw HTML/JSX in MDX: ${lines[i]}`);
		}
	}
}

// ---------------------------------------------------------------------------
// Metadata extraction
// ---------------------------------------------------------------------------

function readVersion(changelog) {
	const heads = headingsOf(changelog.split('\n')).filter((h) => h.level === 2);
	const releaseHead = heads.find((h) => /^\d+\.\d+\.\d+/.test(h.text));
	assert(releaseHead, 'CHANGELOG.md must have a release heading like "## 0.1.0 - 10 December 2026"');
	const m = releaseHead.text.match(/^(\d+\.\d+\.\d+)/);
	return m[1];
}

function classifyRule(member) {
	const m = member.toLowerCase();
	if (m.includes('`x`') || m.includes('viewsize') || m.includes('icon')) return 'screen';
	if (
		m.includes('unitray') ||
		m.includes('origin') ||
		m.includes('`hit`') ||
		m.includes('`target`') ||
		m.includes('reach') ||
		m.includes('skips') ||
		m.includes('targetsurface') ||
		m.includes('targetfilter')
	) {
		return 'ray';
	}
	if (
		m.includes('button') ||
		m.includes('wheel') ||
		m.includes('move') ||
		m.includes('keydown') ||
		m.includes('idle') ||
		m.includes('gui')
	) {
		return 'events';
	}
	return 'identity';
}

function parseRulesTable(readme) {
	const behaviourBody = section(readme, 2, 'Behaviour', 'README Behaviour').body;
	const rows = [];
	for (const line of behaviourBody.split('\n')) {
		if (!line.startsWith('|')) continue;
		const cells = line
			.split('|')
			.slice(1, -1)
			.map((c) => c.trim());
		if (cells.length < 2) continue;
		if (cells[0] === 'Member' || /^[-:\s]+$/.test(cells[0])) continue;
		rows.push({ member: cells[0], rule: cells[1], category: classifyRule(cells[0]) });
	}
	assert(rows.length >= 15, `expected at least 15 behaviour rows in README, found ${rows.length}`);
	return rows;
}

function buildQuickStart(readme) {
	const topBlocks = fencedBlocks(readme);
	assert(topBlocks.length >= 3, `expected at least 3 fenced blocks in README, found ${topBlocks.length}`);

	const dropIn = topBlocks[0].code;
	const typed = topBlocks[2].code;
	const sourceBuild = topBlocks[1].code;

	return {
		tabs: [
			{
				id: 'drop-in',
				label: 'Drop-in replacement',
				title: 'StarterPlayerScripts.AimController.client.luau',
				code: dropIn,
			},
			{
				id: 'typed',
				label: 'Strict Luau types',
				title: 'ReplicatedStorage.AimHelper.luau',
				code: typed,
			},
			{
				id: 'build',
				label: 'Build & verify',
				title: 'Shell',
				code: sourceBuild,
			},
		],
		lead: 'Replace Players.LocalPlayer:GetMouse() with require(ReplicatedStorage.Indicare) — every property, raycast quirk, and event keeps working.',
	};
}

function main() {
	for (const rel of ['src/content/docs', 'src/content/fragments', 'public/data']) {
		rmSync(path.join(SITE_DIR, rel), { recursive: true, force: true });
	}

	const readme = readText('README.md');
	const changelog = readText('CHANGELOG.md');
	const upstream = JSON.parse(readText('docs/nuntiare-upstream.json')).upstream;
	const version = readVersion(changelog);
	const rules = parseRulesTable(readme);

	const checkMatch = changelog.match(/(\d+)\s+checks,\s+no mismatches,\s+in Studio on\s+(\d{4}-\d{2}-\d{2})/);
	assert(checkMatch, 'CHANGELOG.md must mention Studio check count and date');
	const studioChecks = Number(checkMatch[1]);
	const studioDate = checkMatch[2];

	const siteData = {
		version,
		repoUrl: REPO_URL,
		studioChecks,
		studioDate,
		nuntiareVersion: upstream.version,
		reachStuds: 2048,
		missStuds: 10000,
		rules,
	};
	const quickstart = buildQuickStart(readme);
	writeJson('src/data/site-data.json', siteData);
	writeJson('src/data/quickstart.json', quickstart);

	const changelogHeads = headingsOf(changelog.split('\n')).filter((h) => h.level === 2);
	assert(changelogHeads.length >= 1, 'CHANGELOG.md must have at least one ## section');
	const latestSection = section(changelog, 2, changelogHeads[0].text, 'CHANGELOG latest').body;
	writeOut(
		path.join(SITE_DIR, 'src/content/fragments/whats-new.md'),
		transform(latestSection, { srcFile: 'CHANGELOG.md' })
	);

	// 1. Home page
	const indexMdx = [
		frontmatter({
			title: 'Legacy Roblox Mouse rebuilt from UserInputService',
			description: 'Strictly typed, lazy-cached drop-in replacement for Players.LocalPlayer:GetMouse(), matched quirk-for-quirk against the real Mouse in Studio.',
			template: 'splash',
		}),
		"import HomeLanding from '../../components/HomeLanding.astro';",
		"import MdFragment from '../../components/MdFragment.astro';",
		"import siteData from '../../data/site-data.json';",
		"import quickstart from '../../data/quickstart.json';",
		'',
		'<HomeLanding data={siteData} quickstart={quickstart}>',
		'\t<MdFragment slot="whats-new" id="whats-new" />',
		'</HomeLanding>',
	].join('\n');
	assertMdxSafe('index.mdx', indexMdx);
	writeOut(path.join(SITE_DIR, 'src/content/docs/index.mdx'), indexMdx);

	// 2. Getting started
	const whyBody = section(readme, 2, 'Why Indicare', 'README Why Indicare').body;
	const installBody = section(readme, 2, 'Install', 'README Install').body;
	const perfBody = section(readme, 2, 'Performance', 'README Performance').body;
	syncBenchmarks(perfBody);
	const gettingStartedMd = [
		frontmatter({
			title: 'Getting started',
			description: 'Install Indicare and replace Players.LocalPlayer:GetMouse() with a strictly typed UserInputService module.',
		}),
		'## Why Indicare\n\n' + transform(whyBody, { srcFile: 'README.md' }),
		'\n## Install\n\n' + transform(installBody, { srcFile: 'README.md' }),
		'\n## Performance & lazy raycasting\n\n' + transform(perfBody, { srcFile: 'README.md' }),
		`\n## Next steps\n\n- Moving existing scripts off \`GetMouse()\`? Read [Migrating from GetMouse](${withBase('/migrating/')}).\n- Inspect every measured property, event, and quirk in [Behaviour & quirks](${withBase('/behaviour/')}).\n- Learn how Indicare is verified against the real \`Mouse\` in [Studio verification](${withBase('/studio-verification/')}).`,
	].join('\n');
	writeOut(path.join(SITE_DIR, 'src/content/docs/getting-started.md'), gettingStartedMd);

	// 3. Migrating from GetMouse
	const migratingBody = section(readme, 2, 'Migrating from GetMouse', 'README Migrating from GetMouse').body;
	const migratingMd = [
		frontmatter({
			title: 'Migrating from GetMouse',
			description: 'One-line migration steps, Tool.Equipped notes, and strict Luau typing when replacing Players.LocalPlayer:GetMouse().',
		}),
		transform(migratingBody, { srcFile: 'README.md' }),
		`\n## Next steps\n\n- Check the full member-by-member rule table in [Behaviour & quirks](${withBase('/behaviour/')}).\n- Review how the Studio comparison harness validates parity in [Studio verification](${withBase('/studio-verification/')}).`,
	].join('\n');
	writeOut(path.join(SITE_DIR, 'src/content/docs/migrating.md'), migratingMd);

	// 4. Behaviour & quirks
	const behaviourBody = section(readme, 2, 'Behaviour', 'README Behaviour').body;
	const behaviourMd = [
		frontmatter({
			title: 'Behaviour & quirks',
			description: 'Every property, raycast rule, event, error message, and intentional boundary of Indicare compared to the real Roblox Mouse.',
		}),
		transform(behaviourBody, { srcFile: 'README.md' }),
		'\n## Performance\n\n' + transform(perfBody, { srcFile: 'README.md' }),
	].join('\n');
	writeOut(path.join(SITE_DIR, 'src/content/docs/behaviour.md'), behaviourMd);

	// 5. Studio verification & Development
	const devBody = section(readme, 2, 'Development', 'README Development').body;
	const licenceBody = section(readme, 2, 'Licence', 'README Licence').body;
	const studioMd = [
		frontmatter({
			title: 'Studio verification',
			description: 'Release checks, fake-client unit specs, Nuntiare vendor pinning, and the automated Roblox Studio Mouse comparison tool.',
		}),
		transform(devBody, { srcFile: 'README.md' }),
		'\n## Licence\n\n' + transform(licenceBody, { srcFile: 'README.md' }),
	].join('\n');
	writeOut(path.join(SITE_DIR, 'src/content/docs/studio-verification.md'), studioMd);

	// 6. Changelog
	writeOut(
		path.join(SITE_DIR, 'src/content/docs/changelog.md'),
		frontmatter({
			title: 'Changelog',
			description: 'Release history for Indicare.',
		}) + transform(stripH1(changelog, 'CHANGELOG.md'), { srcFile: 'CHANGELOG.md' })
	);

	console.log(`sync-docs: v${version}, 6 pages, ${rules.length} behaviour rules, ${studioChecks} Studio checks, ${rewrittenLinkCount} rewritten link(s)`);
}

main();
