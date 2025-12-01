import { defineManifest } from '@crxjs/vite-plugin';
import packageData from '../package.json';

//@ts-expect-error
const isDev = process.env.NODE_ENV == 'development';

/**
 * Builds a CSP string that:
 *   • always meets the MV3 minimum (`'self' 'wasm-unsafe-eval'`)
 *   • whitelists the Vite HMR server only when `isDev` is true
 *
 * NOTE: `'unsafe-eval'` is *omitted* because Chrome blocks it outright.
 */
export function makeExtensionCSP(isDev: boolean): string {
	const scriptSrc = ["'self'", "'wasm-unsafe-eval'"]; // minimum, cannot add more
	const objectSrc = ["'self'"]; // standard
	const connectSrc = ["'self'"]; // WebSocket goes here
	const styleSrc = ["'self'", "'unsafe-inline'", 'https://fonts.googleapis.com'];
	const fontSrc = ["'self'", 'https://fonts.gstatic.com', 'data:'];

	if (isDev) {
		// `ws://` and `http://` use the same host:port → list both
		connectSrc.push('http://localhost:5173', 'ws://localhost:5173');
		// include the 127.0.0.1 loopback in case you switch hosts
		connectSrc.push('http://127.0.0.1:*', 'ws://127.0.0.1:*');
		styleSrc.push('http://localhost:5173', 'http://127.0.0.1:*');
	}

	// Rulfo local LLM server for AI-powered grammar fixes
	connectSrc.push('http://127.0.0.1:7842');

	// Assemble the semicolon-delimited CSP
	return `${[
		`script-src ${scriptSrc.join(' ')}`,
		`object-src ${objectSrc.join(' ')}`,
		`connect-src ${connectSrc.join(' ')}`,
		`style-src ${styleSrc.join(' ')}`,
		`font-src ${fontSrc.join(' ')}`,
	].join('; ')};`;
}

export default defineManifest({
	name: `Rulfo${isDev ? ' ➡️ Dev' : ''}`,
	description: packageData.description,
	version: packageData.version,
	manifest_version: 3,
	action: {
		default_popup: 'popup.html',
	},
	options_page: 'options.html',
	browser_specific_settings: {
		gecko: {
			id: 'rulfo@rulfo.app',
			strict_min_version: '135.0',
		},
	},
	background: {
		service_worker: 'src/background/index.ts',
		scripts: ['src/background/index.ts'],
		type: 'module',
	},
	content_scripts: [
		{
			matches: ['<all_urls>'],
			all_frames: true,
			match_about_blank: true,
			js: ['src/contentScript/index.ts'],
			run_at: 'document_idle',
		},
	],
	web_accessible_resources: [
		{
			matches: ['<all_urls>'],
			resources: ['wasm/harper_wasm_bg.wasm'],
		},
	],
	icons: {
		'16': 'logo-16.png',
		'32': 'logo-32.png',
		'48': 'logo-48.png',
		'128': 'logo-128.png',
	},
	permissions: ['storage', 'tabs'],
	content_security_policy: {
		extension_pages: makeExtensionCSP(isDev),
	},
	host_permissions: [
		'http://127.0.0.1:7842/*',  // Rulfo local LLM server
	],
});
