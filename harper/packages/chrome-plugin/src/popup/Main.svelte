<script lang="ts">
import ProtocolClient from '../ProtocolClient';

let enabled = $state(true);
let domain = $state('');

getCurrentTabDomain().then((d) => {
	domain = d ?? '';
});

$effect(() => {
	ProtocolClient.getDomainEnabled(domain).then((e) => {
		enabled = e;
	});
});

/**
 * Returns the registrable domain (e.g.  "example.com") of the
 * tab that the user had open when they clicked the extension icon.
 * If the URL is unavailable (about:blank, chrome://…) it resolves to undefined.
 */
export async function getCurrentTabDomain(): Promise<string | undefined> {
	const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });

	if (!tab?.url) return undefined;

	try {
		const { hostname } = new URL(tab.url);
		return hostname.replace(/^www\\./, '');
	} catch {
		return undefined;
	}
}

function toggleDomainEnabled() {
	enabled = !enabled;
	ProtocolClient.setDomainEnabled(domain, enabled);
}
</script>

<main class="px-4 py-5">
  <!-- Toggle switch row -->
  <button
    class="w-full flex items-center justify-between p-3 rounded-lg hover:bg-neutral-50 dark:hover:bg-neutral-800 transition-colors cursor-pointer"
    onclick={toggleDomainEnabled}
  >
    <div class="flex flex-col items-start gap-0.5">
      <span class="text-sm font-medium text-neutral-800 dark:text-neutral-100">
        {enabled ? 'Active' : 'Paused'}
      </span>
      <span class="text-xs text-neutral-500 dark:text-neutral-400 truncate max-w-[180px]">
        {domain || 'this page'}
      </span>
    </div>

    <!-- Toggle switch -->
    <div
      class="relative w-11 h-6 rounded-full transition-colors {enabled ? 'bg-primary' : 'bg-neutral-300 dark:bg-neutral-600'}"
    >
      <div
        class="absolute top-0.5 left-0.5 w-5 h-5 bg-white rounded-full shadow transition-transform {enabled ? 'translate-x-5' : 'translate-x-0'}"
      ></div>
    </div>
  </button>

  <!-- Status indicator -->
  <div class="mt-3 flex items-center gap-2 px-3">
    <div class="w-2 h-2 rounded-full {enabled ? 'bg-green-500' : 'bg-neutral-400'}"></div>
    <span class="text-xs text-neutral-500 dark:text-neutral-400">
      {enabled ? 'Checking grammar as you type' : 'Grammar checking paused'}
    </span>
  </div>
</main>
