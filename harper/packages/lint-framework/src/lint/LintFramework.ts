import type { IgnorableLintBox } from './Box';
import computeLintBoxes from './computeLintBoxes';
import { isVisible } from './domUtils';
import Highlights from './Highlights';
import PopupHandler from './PopupHandler';
import type { UnpackedLint, UnpackedLintGroups } from './unpackLint';

type ActivationKey = 'off' | 'shift' | 'control';

/** AI lint from Rulfo */
type AILint = {
	start: number;
	end: number;
	message: string;
	kind: string;
	text?: string;
	fix?: string;  // The suggested fix to apply immediately
};

/** Events on an input (any kind) that can trigger a re-render. */
const INPUT_EVENTS = ['focus', 'keyup', 'paste', 'change', 'scroll'];
/** Events on the window that can trigger a re-render. */
const PAGE_EVENTS = ['resize', 'scroll'];

/** Orchestrates linting and rendering in response to events on the page. */
export default class LintFramework {
	private highlights: Highlights;
	private popupHandler: PopupHandler;
	private targets: Set<Node>;
	private scrollableAncestors: Set<HTMLElement>;
	private lintRequested = false;
	private renderRequested = false;
	private lastLints: { target: HTMLElement; lints: UnpackedLintGroups }[] = [];
	private lastLintBoxes: IgnorableLintBox[] = [];

	/** The function to be called to re-render the highlights. This is a variable because it is used to register/deregister event listeners. */
	private updateEventCallback: () => void;

	/** Function used to fetch lints for a given text/domain. */
	private lintProvider: (text: string, domain: string) => Promise<UnpackedLintGroups>;
	/** AI lints from async Rulfo calls */
	private aiLints: Map<HTMLElement, UnpackedLint[]> = new Map();
	/** Track pending AI lint requests to avoid duplicates */
	private pendingAILint: Set<HTMLElement> = new Set();
	/** Last text we linted with AI to avoid re-linting unchanged text */
	private lastAILintText: Map<HTMLElement, string> = new Map();
	/** Track text that has been fixed by AI to avoid re-highlighting (stores both original and replacement) */
	private fixedTexts: Set<string> = new Set();
	/** Track accepted AI replacement text - never re-lint these exact phrases */
	private acceptedAIText: Set<string> = new Set();
	/** Cooldown timestamp - skip AI linting until this time */
	private aiLintCooldownUntil: number = 0;
	/** Actions wired by host environment (extension/app). */
	private actions: {
		ignoreLint?: (hash: string) => Promise<void>;
		getActivationKey?: () => Promise<ActivationKey>;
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
		aiLint?: (
			text: string,
			domain?: string,
		) => Promise<{ success: boolean; lints: AILint[]; error?: string }>;
	};

	constructor(
		lintProvider: (text: string, domain: string) => Promise<UnpackedLintGroups>,
		actions: {
			ignoreLint?: (hash: string) => Promise<void>;
			getActivationKey?: () => Promise<ActivationKey>;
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
			aiLint?: (
				text: string,
				domain?: string,
			) => Promise<{ success: boolean; lints: AILint[]; error?: string }>;
		},
	) {
		this.lintProvider = lintProvider;
		this.actions = actions;
		this.highlights = new Highlights();

		// Wrap aiRewrite to track fixed text AND the replacement
		const wrappedAiRewrite = actions.aiRewrite
			? async (
					text: string,
					before: string,
					after: string,
					lintKind: string,
				) => {
					const result = await actions.aiRewrite!(text, before, after, lintKind);
					if (result.success && result.rewrittenText && result.rewrittenText !== text) {
						// Record the original text as "fixed" so we don't highlight it again
						this.fixedTexts.add(text.toLowerCase());
						// ALSO record the replacement text - never suggest changes to AI-accepted text
						this.acceptedAIText.add(result.rewrittenText.toLowerCase().trim());
						// Clear AI lints to force re-evaluation without the fixed text
						this.aiLints.clear();
						this.lastAILintText.clear();
					}
					return result;
				}
			: undefined;

		this.popupHandler = new PopupHandler({
			getActivationKey: actions.getActivationKey,
			openOptions: actions.openOptions,
			addToUserDictionary: actions.addToUserDictionary,
			reportError: actions.reportError,
			setRuleEnabled: actions.setRuleEnabled,
			aiRewrite: wrappedAiRewrite,
			onSuggestionApplied: (originalText?: string, replacementText?: string) => {
				// Set cooldown to prevent immediate re-linting after any fix
				this.aiLintCooldownUntil = Date.now() + 5000;
				this.lastAILintText.clear();

				// Track the accepted text so we don't re-lint it
				if (originalText) {
					this.fixedTexts.add(originalText.toLowerCase());
				}
				if (replacementText) {
					// Never suggest changes to text the user accepted
					this.acceptedAIText.add(replacementText.toLowerCase().trim());
				}

				// Clear AI lints to force fresh evaluation
				this.aiLints.clear();
			},
		});
		this.targets = new Set();
		this.scrollableAncestors = new Set();
		this.lastLints = [];

		this.updateEventCallback = () => {
			this.update();
		};

		const timeoutCallback = () => {
			this.update();

			setTimeout(timeoutCallback, 100);
		};

		timeoutCallback();

		this.attachWindowListeners();
	}

	/** Returns the currents targets that are visible on-screen. */
	onScreenTargets(): Node[] {
		const onScreen = [] as Node[];

		for (const target of this.targets) {
			if (isVisible(target)) {
				onScreen.push(target);
			}
		}

		return onScreen;
	}

	async update() {
		this.requestRender();
		this.requestLintUpdate();
	}

	async requestLintUpdate() {
		if (this.lintRequested) {
			return;
		}

		// Avoid duplicate requests in the queue
		this.lintRequested = true;

		const lintResults = await Promise.all(
			this.onScreenTargets().map(async (target) => {
				if (!document.contains(target)) {
					this.targets.delete(target);
					return { target: null as HTMLElement | null, lints: {}, text: '' };
				}

				const text =
					target instanceof HTMLTextAreaElement || target instanceof HTMLInputElement
						? target.value
						: target.textContent;

				if (!text || text.length > 120000) {
					return { target: null as HTMLElement | null, lints: {}, text: '' };
				}

				const lintsBySource = await this.lintProvider(text, window.location.hostname);
				return { target: target as HTMLElement, lints: lintsBySource, text };
			}),
		);

		this.lastLints = lintResults.filter((r) => r.target != null) as any;
		this.lintRequested = false;
		this.requestRender();

		// Trigger AI lint asynchronously (Harper first, AI second)
		if (this.actions.aiLint) {
			for (const { target, text } of lintResults) {
				if (target && text && text.length >= 30) {
					this.requestAILint(target, text);
				}
			}
		}
	}

	/** Split text into chunks for linting (split at sentence boundaries only) */
	private splitIntoParagraphs(text: string): { paragraph: string; offset: number }[] {
		const chunks: { paragraph: string; offset: number }[] = [];
		const maxChunkSize = 400;

		// First split on double newlines
		const parts = text.split(/\n\n+/);
		let globalOffset = 0;

		for (const part of parts) {
			if (part.trim().length < 20) {
				globalOffset += part.length + 2;
				continue;
			}

			const partOffset = text.indexOf(part, globalOffset);
			const actualOffset = partOffset >= 0 ? partOffset : globalOffset;

			// If this part is small enough, add it directly
			if (part.length <= maxChunkSize) {
				chunks.push({ paragraph: part, offset: actualOffset });
			} else {
				// Split ONLY at sentence boundaries (. ! ? followed by space and capital or end)
				// Find all sentence endings
				const sentenceEndRegex = /[.!?]\s+(?=[A-Z]|$)/g;
				const sentenceEnds: number[] = [];
				let match;
				while ((match = sentenceEndRegex.exec(part)) !== null) {
					sentenceEnds.push(match.index + match[0].length);
				}

				if (sentenceEnds.length === 0) {
					// No clear sentence boundaries, send as one chunk (even if large)
					chunks.push({ paragraph: part, offset: actualOffset });
				} else {
					// Group sentences into chunks under maxChunkSize
					let chunkStart = 0;
					for (let i = 0; i < sentenceEnds.length; i++) {
						const sentenceEnd = sentenceEnds[i];
						const chunkLength = sentenceEnd - chunkStart;

						// If this chunk is big enough, or it's the last sentence
						if (chunkLength >= maxChunkSize || i === sentenceEnds.length - 1) {
							const chunk = part.slice(chunkStart, sentenceEnd);
							if (chunk.trim().length >= 20) {
								chunks.push({ paragraph: chunk.trim(), offset: actualOffset + chunkStart });
							}
							chunkStart = sentenceEnd;
						}
					}

					// Handle any remaining text after the last sentence boundary
					if (chunkStart < part.length) {
						const remaining = part.slice(chunkStart);
						if (remaining.trim().length >= 20) {
							chunks.push({ paragraph: remaining.trim(), offset: actualOffset + chunkStart });
						}
					}
				}
			}

			globalOffset += part.length + 2;
		}

		return chunks;
	}

	/** Request AI linting for a target - lints paragraphs in REVERSE order (most recent text first)
	 *  Cancels any in-progress lint when new text arrives */
	private async requestAILint(target: HTMLElement, text: string) {
		// Skip if in cooldown period (user just applied a fix)
		if (Date.now() < this.aiLintCooldownUntil) return;
		// Skip if text unchanged AND we've already linted it
		if (this.lastAILintText.get(target) === text) return;

		// If already pending, mark that we need to re-lint with new text when done
		// The current lint will continue but we'll start fresh after
		if (this.pendingAILint.has(target)) {
			// Store the new text to lint after current finishes
			// Don't increment generation - let current lint finish, then re-lint
			return;
		}

		this.pendingAILint.add(target);

		// Clear existing AI lints while we fetch new ones (shows loading state)
		this.aiLints.delete(target);
		this.requestRender();

		// Store the text we're linting NOW to avoid re-linting same text
		const lintingText = text;

		try {
			// Split into paragraphs and REVERSE to lint most recent (bottom) first
			const paragraphs = this.splitIntoParagraphs(lintingText).reverse();
			const unpackedAILints: UnpackedLint[] = [];

			// Lint paragraphs sequentially (LLM engine is not thread-safe)
			// Render incrementally after each paragraph
			for (const { paragraph, offset } of paragraphs) {
				const result = await this.actions.aiLint!(paragraph, window.location.hostname);

				if (!result.success || result.lints.length === 0) continue;

				for (const aiLint of result.lints) {
					let start = aiLint.start;
					let end = aiLint.end;
					const problemText = aiLint.text || paragraph.slice(aiLint.start, aiLint.end);

					// If AI returned the text, find its actual position within the paragraph
					if (aiLint.text) {
						const foundIndex = paragraph.indexOf(aiLint.text);
						if (foundIndex !== -1) {
							start = foundIndex;
							end = foundIndex + aiLint.text.length;
						} else {
							continue;
						}
					}

					// Validate bounds within paragraph
					if (start < 0 || end > paragraph.length || start >= end) {
						continue;
					}

					// Skip if this text was already fixed by the user
					if (this.fixedTexts.has(problemText.toLowerCase())) {
						continue;
					}

					// Skip if this is text that was accepted from AI - never re-lint AI-accepted text
					if (this.acceptedAIText.has(problemText.toLowerCase().trim())) {
						continue;
					}

					// Skip if the "fix" is the same as the original text (useless suggestion)
					const fixText = aiLint.fix?.trim();
					const originalNormalized = problemText.trim().toLowerCase();
					const fixNormalized = fixText?.toLowerCase();
					if (fixText && fixNormalized === originalNormalized) {
						continue;
					}

					// Adjust positions by paragraph offset to get position in full text
					const globalStart = offset + start;
					const globalEnd = offset + end;

					// Build suggestions array - include the fix if provided and different from original
					const suggestions = fixText && fixNormalized !== originalNormalized
						? [{ replacement_text: fixText, kind: 0 as any }] // kind 0 = Replace
						: [];

					unpackedAILints.push({
						span: { start: globalStart, end: globalEnd },
						message_html: aiLint.message,
						problem_text: problemText,
						lint_kind: 'AI' as any,
						lint_kind_pretty: `AI: ${aiLint.kind}`,
						suggestions,
						context_hash: `ai-${globalStart}-${globalEnd}`,
						source: lintingText,
					});
				}

				// Render incrementally after each paragraph
				if (unpackedAILints.length > 0) {
					this.aiLints.set(target, [...unpackedAILints]);
					this.requestRender();
				}
			}

			// Final update - mark this text as linted
			if (unpackedAILints.length > 0) {
				this.aiLints.set(target, unpackedAILints);
			} else {
				// Clear AI lints if none found
				this.aiLints.delete(target);
			}
			// Always mark the text as linted so we don't re-lint it
			this.lastAILintText.set(target, lintingText);
			this.requestRender();
		} catch (err) {
			console.error('AI lint failed:', err);
		} finally {
			this.pendingAILint.delete(target);
		}
	}

	public async addTarget(target: Node) {
		if (!this.targets.has(target)) {
			this.targets.add(target);
			this.update();
			this.attachTargetListeners(target);
		}
	}

	public async removeTarget(target: HTMLElement) {
		if (this.targets.has(target)) {
			this.targets.delete(target);
			this.update();
			this.detachTargetListeners(target);
		} else {
			throw new Error('HTMLElement not added.');
		}
	}

	/** Return the last known ignorable lint boxes rendered on-screen. */
	public getLastIgnorableLintBoxes(): IgnorableLintBox[] {
		return this.lastLintBoxes;
	}

	private attachTargetListeners(target: Node) {
		for (const event of INPUT_EVENTS) {
			target.addEventListener(event, this.updateEventCallback);
		}

		const observer = new MutationObserver(this.updateEventCallback);
		const config = { subtree: true, characterData: true };

		if ((target as any).tagName == undefined) {
			observer.observe((target as any).parentElement!, config);
		} else {
			observer.observe(target as Element, config);
		}

		const scrollableAncestors = getScrollableAncestors(target);

		for (const el of scrollableAncestors) {
			if (!this.scrollableAncestors.has(el as HTMLElement)) {
				this.scrollableAncestors.add(el as HTMLElement);
				(el as HTMLElement).addEventListener('scroll', this.updateEventCallback, {
					capture: true,
					passive: true,
				});
			}
		}
	}

	private detachTargetListeners(target: HTMLElement) {
		for (const event of INPUT_EVENTS) {
			target.removeEventListener(event, this.updateEventCallback);
		}
	}

	private attachWindowListeners() {
		for (const event of PAGE_EVENTS) {
			window.addEventListener(event, this.updateEventCallback);
		}
	}

	private requestRender() {
		if (this.renderRequested) {
			return;
		}

		this.renderRequested = true;

		requestAnimationFrame(() => {
			// Harper's rule-based lints
			const harperBoxes = this.lastLints.flatMap(({ target, lints }) =>
				target
					? Object.entries(lints).flatMap(([ruleName, ls]) =>
							ls.flatMap((l) =>
								computeLintBoxes(target, l as any, ruleName, {
									ignoreLint: this.actions.ignoreLint,
								}),
							),
						)
					: [],
			);

			// AI lints (with purple underline)
			const aiBoxes = Array.from(this.aiLints.entries()).flatMap(([target, aiLintList]) =>
				aiLintList.flatMap((aiLint) =>
					computeLintBoxes(target, aiLint, 'AI', {
						// For AI lints, "ignore" means add to fixedTexts so it won't be flagged again
						ignoreLint: async () => {
							this.fixedTexts.add(aiLint.problem_text.toLowerCase());
							// Remove this lint from the current AI lints
							const currentLints = this.aiLints.get(target);
							if (currentLints) {
								const filtered = currentLints.filter((l) => l !== aiLint);
								if (filtered.length > 0) {
									this.aiLints.set(target, filtered);
								} else {
									this.aiLints.delete(target);
								}
							}
							this.requestRender();
						},
					}),
				),
			);

			// Merge both, AI first (so AI lints take click priority over Harper lints)
			const boxes = [...aiBoxes, ...harperBoxes];
			this.lastLintBoxes = boxes;
			this.highlights.renderLintBoxes(boxes);
			this.popupHandler.updateLintBoxes(boxes);

			this.renderRequested = false;
		});
	}
}

/**
 * Returns all scrollable ancestor elements of a given element,
 * ordered from nearest to furthest (ending with the page scroller).
 */
function getScrollableAncestors(element: Node): Element[] {
	const scrollables: Element[] = [];
	const root = document.scrollingElement || document.documentElement;
	let parent = (element as any).parentElement;

	while (parent) {
		const style = window.getComputedStyle(parent);
		const { overflowY, overflowX } = style;
		const canScrollY = overflowY.includes('auto') || overflowY.includes('scroll');
		const canScrollX = overflowX.includes('auto') || overflowX.includes('scroll');

		if (canScrollY || canScrollX) {
			scrollables.push(parent);
		}
		parent = parent.parentElement;
	}

	// Always include the document scroller at the end
	if (root && scrollables[scrollables.length - 1] !== root) {
		scrollables.push(root);
	}

	return scrollables;
}
