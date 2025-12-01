/** biome-ignore-all lint/complexity/useArrowFunction: It cannot be an arrow function for the logic to work. */
import { type IconDefinition, icon } from '@fortawesome/fontawesome-svg-core';
import { faBan, faGear } from '@fortawesome/free-solid-svg-icons';
import type { VNode } from 'virtual-dom';
import h from 'virtual-dom/h';
import bookDownSvg from '../assets/bookDownSvg';
import type { IgnorableLintBox, LintBox } from './Box';
import { type LintKind, lintKindColor, lintKindTextColor } from './lintKindColor';
// Decoupled: actions passed in by framework consumer
import { SuggestionKind } from 'harper.js';
import type { UnpackedLint, UnpackedSuggestion } from './unpackLint';

function iconSvg(definition: IconDefinition): string {
	return icon(definition).html.join('');
}

const settingsIconSvg = iconSvg(faGear);
const disableIconSvg = iconSvg(faBan);

// Sparkles icon for AI
const aiSparklesSvg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor" width="16" height="16"><path d="M9.813 15.904L9 18.75l-.813-2.846a4.5 4.5 0 00-3.09-3.09L2.25 12l2.846-.813a4.5 4.5 0 003.09-3.09L9 5.25l.813 2.846a4.5 4.5 0 003.09 3.09L15.75 12l-2.846.813a4.5 4.5 0 00-3.09 3.09zM18.259 8.715L18 9.75l-.259-1.035a3.375 3.375 0 00-2.455-2.456L14.25 6l1.036-.259a3.375 3.375 0 002.455-2.456L18 2.25l.259 1.035a3.375 3.375 0 002.456 2.456L21.75 6l-1.035.259a3.375 3.375 0 00-2.456 2.456zM16.894 20.567L16.5 21.75l-.394-1.183a2.25 2.25 0 00-1.423-1.423L13.5 18.75l1.183-.394a2.25 2.25 0 001.423-1.423l.394-1.183.394 1.183a2.25 2.25 0 001.423 1.423l1.183.394-1.183.394a2.25 2.25 0 00-1.423 1.423z"/></svg>`;

var FocusHook: any = function () {};
FocusHook.prototype.hook = function (node: any, _propertyName: any, _previousValue: any) {
	if ((node as any).__harperAutofocused) {
		return;
	}

	requestAnimationFrame(() => {
		node.focus();
		Object.defineProperty(node, '__harperAutofocused', {
			value: true,
			enumerable: false,
			configurable: false,
		});
	});
};

var CloseOnEscapeHook: any = function (this: any, onClose: () => void) {
	this.onClose = onClose;
};

CloseOnEscapeHook.prototype.hook = function (this: { onClose: () => void }, node: HTMLElement) {
	const handler = (e: KeyboardEvent) => {
		if (e.key === 'Escape') {
			this.onClose();
		}
	};
	window.addEventListener('keydown', handler);
	(node as any).__harperCloseOnEscapeHandler = handler;
};

CloseOnEscapeHook.prototype.unhook = function (this: any, node: HTMLElement) {
	const handler = (node as any).__harperCloseOnEscapeHandler;
	if (handler) {
		window.removeEventListener('keydown', handler);
		delete (node as any).__harperCloseOnEscapeHandler;
	}
};

function header(
	title: string,
	color: string,
	onClose: () => void,
	openOptions?: () => Promise<void>,
	rule?: string,
	setRuleEnabled?: (ruleId: string, enabled: boolean) => Promise<void> | void,
): any {
	const closeButton = h(
		'button',
		{
			className: 'harper-close-btn',
			onclick: onClose,
			title: 'Close',
			'aria-label': 'Close',
		},
		'×',
	);

	const settingsButton = openOptions
		? h(
				'button',
				{
					className: 'harper-gear-btn',
					onclick: () => {
						openOptions();
					},
					title: 'Settings',
					'aria-label': 'Settings',
					innerHTML: settingsIconSvg,
				},
				[],
			)
		: undefined;

	const disableRuleButton =
		setRuleEnabled && rule
			? h(
					'button',
					{
						className: 'harper-disable-btn',
						onclick: () => {
							Promise.resolve(setRuleEnabled(rule, false)).finally(() => {
								onClose();
							});
						},
						title: `Disable the ${rule} rule`,
						'aria-label': 'Disable this lint rule',
						innerHTML: disableIconSvg,
					},
					[],
				)
			: undefined;

	const controlsChildren = [disableRuleButton, settingsButton, closeButton].filter(
		(node): node is VNode => node != null,
	);
	const controls = h('div', { className: 'harper-controls' }, controlsChildren);
	const titleEl = h('span', { className: 'harper-title' }, [title]);

	return h(
		'div',
		{
			className: 'harper-header',
			style: { borderBottom: `2px solid ${color}` },
		},
		[titleEl, controls],
	);
}

function body(message_html: string): any {
	return h('div', { className: 'harper-body', innerHTML: message_html }, []);
}

function button(
	label: string,
	extraStyle: { [key: string]: string },
	onClick: (event: Event) => void,
	description?: string,
	extraProps: Record<string, unknown> = {},
): any {
	const desc = description || label;
	return h(
		'button',
		{
			className: 'harper-btn',
			style: extraStyle,
			onclick: onClick,
			title: desc,
			type: 'button',
			'aria-label': desc,
			...extraProps,
		},
		label,
	);
}

function footer(leftChildren: any, rightChildren: any) {
	const left = h('div', { className: 'harper-child-cont' }, leftChildren);
	const right = h('div', { className: 'harper-child-cont' }, rightChildren);
	return h('div', { className: 'harper-footer' }, [left, right]);
}

function hintDrawer(hint: string | null): any {
	if (!hint) return undefined;
	return h('div', { className: 'harper-hint-drawer', role: 'note', 'aria-live': 'polite' }, [
		h('div', { className: 'harper-hint-content' }, [
			h('div', { className: 'harper-hint-icon', 'aria-hidden': 'true' }, '💡'),
			h('div', {}, [
				h('div', { className: 'harper-hint-title' }, 'Tip'),
				h('div', {}, String(hint)),
			]),
		]),
	]);
}

function addToDictionary(
	box: LintBox,
	addToUserDictionary?: (words: string[]) => Promise<void>,
): any {
	return h(
		'button',
		{
			className: 'harper-btn',
			onclick: () => {
				addToUserDictionary?.([box.lint.problem_text]);
			},
			title: 'Add word to user dictionary',
			'aria-label': 'Add word to user dictionary',
			innerHTML: bookDownSvg,
		},
		[],
	);
}

function suggestions(
	lintKind: LintKind,
	suggestions: UnpackedSuggestion[],
	apply: (s: UnpackedSuggestion) => void,
): any {
	return suggestions.map((s: UnpackedSuggestion, i: number) => {
		const label = s.replacement_text !== '' ? s.replacement_text : String(s.kind);
		const desc = `Replace with "${label}"`;
		const props = i === 0 ? { hook: new FocusHook() } : {};
		return button(
			label,
			{ background: lintKindColor(lintKind), color: lintKindTextColor(lintKind) },
			() => apply(s),
			desc,
			props,
		);
	});
}

function reportProblemButton(reportError?: () => Promise<void>): any {
	if (!reportError) {
		return undefined;
	}

	return h(
		'button',
		{
			className: 'harper-report-link',
			type: 'button',
			onclick: () => {
				reportError();
			},
			title: 'Report an issue with this lint',
			'aria-label': 'Report an issue with this lint',
		},
		'Report',
	);
}

function styleTag(lintKind: LintKind) {
	return h('style', { id: 'harper-suggestion-style' }, [
		`code{
      text-decoration: underline solid ${lintKindColor(lintKind)} 2px;
      padding:0.125rem;
      border-radius:0.25rem
      }
      .harper-container{
      max-width:420px;
      max-height:400px;
      overflow-y:auto;
      background:#ffffff;
      border:1px solid #d0d7de;
      border-radius:8px;
      box-shadow:0 4px 12px rgba(140,149,159,0.3);
      padding:8px;
      display:flex;
      flex-direction:column;
      z-index:5000;
      font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;
      pointer-events:auto
      }
      .harper-header{
      display:flex;
      align-items:center;
      justify-content:space-between;
      font-weight:600;
      font-size:14px;
      line-height:20px;
      color:#1f2328;
      padding-bottom:4px;
      margin-bottom:4px;
      user-select:none
      }
      .harper-title{
      display:flex;
      align-items:center;
      gap:6px;
      }
      .harper-body{
      font-size:14px;
      line-height:20px;
      color:#57606a
      }
      .harper-btn{
      display:inline-flex;
      align-items:center;
      justify-content:center;
      gap:4px;
      cursor:pointer;
      border:none;
      border-radius:6px;
      padding:3px 6px;
      min-height:28px;
      font-size:13px;
      font-weight:600;
      line-height:20px;
      transition:background 120ms ease,transform 80ms ease
      }
      .harper-btn:hover{filter:brightness(0.92)}
      .harper-btn:active{transform:scale(0.97)}
      .harper-close-btn{background:transparent;border:none;cursor:pointer;font-size:20px;line-height:1;color:#57606a;padding:0 4px;}
      .harper-close-btn:hover{color:#1f2328;}
      .harper-disable-btn,
      .harper-gear-btn{
      background:transparent;
      border:none;
      cursor:pointer;
      font-size:18px;
      line-height:1;
      color:#57606a;
      padding:0 4px;
      display:inline-flex;
      align-items:center;
      justify-content:center;
      }
      .harper-disable-btn:hover,
      .harper-gear-btn:hover{color:#1f2328;}
      .harper-disable-btn svg,
      .harper-gear-btn svg{
      width:18px;
      height:18px;
      display:block;
      }
      .harper-controls{display:flex;align-items:center;gap:3px;}
      .harper-child-cont{
      display:flex;
      flex-wrap:wrap;
      justify-content:flex-end;
      gap:8px
      }
      .harper-footer{
      display:flex;
      flex-wrap:wrap;
      justify-content:space-between;
      padding:2px;
      gap:16px
      }

      /* Hint drawer styles */
      .harper-hint-drawer{
        margin-top:6px;
        border-top:1px solid #eaeef2;
        background:#f6f8fa;
        color:#3e4c59;
        border-radius:0 0 6px 6px;
      }
      .harper-hint-content{
        display:flex;
        gap:8px;
        align-items:flex-start;
        padding:8px 10px;
        font-size:13px;
        line-height:18px;
      }
      .harper-hint-icon{
        flex:0 0 auto;
        width:18px;height:18px;
        border-radius:50%;
        background:#fff3c4;
        color:#7c5e10;
        display:flex;align-items:center;justify-content:center;
        font-weight:700;
      }
      .harper-hint-title{ font-weight:600; margin-right:6px; color:#1f2328; }

    .fade-in {
      animation: fadeIn 100ms ease-in-out forwards;
    }

      @keyframes fadeIn {
        from {
          opacity: 0;
          transform: scale(0.95);
        }
        to {
          opacity: 1;
          transform: scale(1);
        }
      }

      @media (prefers-color-scheme:dark){
      code{background-color:#1f2d3d;color:#c9d1d9}
      .harper-container{
      background:#0d1117;
      border-color:#30363d;
      box-shadow:0 4px 12px rgba(1,4,9,0.85)
      }
      .harper-header{color:#e6edf3}
      .harper-body{color:#8b949e}
      .harper-btn{
      background:#21262d;
      color:#c9d1d9
      }
      .harper-btn:hover{filter:brightness(1.15)}
      .harper-close-btn{color:#8b949e;}
      .harper-close-btn:hover{color:#e6edf3;}
      .harper-disable-btn,
      .harper-gear-btn{color:#8b949e;}
      .harper-disable-btn:hover,
      .harper-gear-btn:hover{color:#e6edf3;}
      .harper-btn[style*="background: #2DA44E"]{background:#238636}
      .harper-btn[style*="background: #e5e5e5"]{
      background:#4b4b4b;
      color:#ffffff
      }
      .harper-hint-drawer{ border-top-color:#30363d; background:#151b23; color:#9aa4af; }
      .harper-hint-icon{ background:#3a2f0b; color:#f2cc60; }
      .harper-hint-title{ color:#e6edf3; }
      }
      .harper-report-link{
      margin-top:8px;
      align-self:flex-start;
      background:none;
      border:none;
      padding:0;
      color:#0969da;
      font-size:13px;
      font-weight:600;
      cursor:pointer;
      }
      .harper-report-link:hover{text-decoration:underline;}
      .harper-report-link:focus{outline:2px solid #0969da; outline-offset:2px;}
      @media (prefers-color-scheme:dark){
      .harper-report-link{color:#58a6ff;}
      }`,
	]);
}

function ignoreLint(onIgnore: () => void | Promise<void>): any {
	return button(
		'Dismiss',
		{ background: '#e5e5e5', color: '#000000', fontWeight: 'lighter' },
		onIgnore,
		'Ignore this lint',
	);
}

// Lint kinds that benefit from stylistic AI improvements (vs simple fixes)
const STYLE_LINT_KINDS = new Set([
	'Readability',
	'Redundancy',
	'WordChoice',
	'Style',
	'Enhancement',
	'Repetition',
]);

function aiRewriteButton(
	onAiRewrite: () => void | Promise<void>,
	lintKind: string,
	isLoading: boolean = false,
): any {
	const isStyleFix = STYLE_LINT_KINDS.has(lintKind);
	const buttonText = isStyleFix ? 'Improve with AI' : 'Fix with AI';
	const loadingText = isStyleFix ? 'Improving...' : 'Fixing...';
	const title = isStyleFix ? 'Improve with local AI (Rulfo)' : 'Fix with local AI (Rulfo)';

	return h(
		'button',
		{
			className: 'harper-btn harper-ai-btn',
			style: {
				background: 'linear-gradient(135deg, #667eea 0%, #764ba2 100%)',
				color: '#ffffff',
				display: 'inline-flex',
				alignItems: 'center',
				gap: '4px',
			},
			onclick: onAiRewrite,
			title,
			'aria-label': title,
			disabled: isLoading,
		},
		[
			h('span', { innerHTML: aiSparklesSvg, style: { display: 'flex' } }, []),
			isLoading ? loadingText : buttonText,
		],
	);
}

export default function SuggestionBox(
	box: IgnorableLintBox,
	actions: {
		openOptions?: () => Promise<void>;
		addToUserDictionary?: (words: string[]) => Promise<void>;
		reportError?: (lint: UnpackedLint, ruleId: string) => Promise<void>;
		setRuleEnabled?: (ruleId: string, enabled: boolean) => Promise<void> | void;
		aiRewrite?: (
			text: string,
			before: string,
			after: string,
			lintKind: string,
		) => Promise<{ success: boolean; rewrittenText?: string }>;
		onSuggestionApplied?: (originalText?: string, replacementText?: string) => void;
	},
	hint: string | null,
	close: () => void,
) {
	const top = box.y + box.height + 3;
	let bottom: number | undefined;
	const left = box.x;

	if (top + 400 > window.innerHeight) {
		bottom = window.innerHeight - box.y - 3;
	}

	const positionStyle: { [key: string]: string } = {
		position: 'fixed',
		top: bottom ? '' : `${top}px`,
		bottom: bottom ? `${bottom}px` : '',
		left: `${left}px`,
		transformOrigin: `${bottom ? 'bottom' : 'top'} left`,
	};

	return h(
		'div',
		{
			className: 'harper-container fade-in',
			style: positionStyle,
			'harper-close-on-escape': new CloseOnEscapeHook(close),
		},
		[
			styleTag(box.lint.lint_kind),
			header(
				box.lint.lint_kind_pretty,
				lintKindColor(box.lint.lint_kind),
				close,
				actions.openOptions,
				box.rule,
				actions.setRuleEnabled,
			),
			body(box.lint.message_html),
			footer(
				[
					...suggestions(box.lint.lint_kind, box.lint.suggestions, (v) => {
						const originalText = box.lint.problem_text;
						const replacementText = v.replacement_text;
						box.applySuggestion(v);
						actions.onSuggestionApplied?.(originalText, replacementText);
						close();
					}),
					actions.aiRewrite
						? aiRewriteButton(
								async () => {
									// Send before/after context (~100 chars each) so LLM knows position
									const contextWindow = 100;
									const before = box.lint.source.slice(
										Math.max(0, box.lint.span.start - contextWindow),
										box.lint.span.start,
									);
									const after = box.lint.source.slice(
										box.lint.span.end,
										Math.min(box.lint.source.length, box.lint.span.end + contextWindow),
									);

									const result = await actions.aiRewrite!(
										box.lint.problem_text,
										before,
										after,
										box.lint.lint_kind,
									);
									if (result.success && result.rewrittenText) {
										const originalText = box.lint.problem_text;
										box.applySuggestion({
											kind: SuggestionKind.Replace,
											replacement_text: result.rewrittenText,
										});
										actions.onSuggestionApplied?.(originalText, result.rewrittenText);
										close();
									}
								},
								box.lint.lint_kind,
							)
						: undefined,
				].filter(Boolean),
				[
					box.lint.lint_kind === 'Spelling' && actions.addToUserDictionary
						? addToDictionary(box, actions.addToUserDictionary)
						: undefined,
					box.ignoreLint ? ignoreLint(box.ignoreLint) : undefined,
				],
			),
			hintDrawer(hint),
			actions.reportError
				? reportProblemButton(() => actions.reportError!(box.lint, box.rule))
				: undefined,
		],
	);
}
