<script lang="ts">
import { faArrowLeft, faGear } from '@fortawesome/free-solid-svg-icons';
import { Button } from 'components';
import Fa from 'svelte-fa';
import logo from '/logo.png';
import { main, type PopupState } from '../PopupState';
import Main from './Main.svelte';
import Onboarding from './Onboarding.svelte';
import ReportProblematicLint from './ReportProblematicLint.svelte';

let popupState: PopupState = $state({ page: 'main' });

$effect(() => {
	chrome.storage.local.get({ popupState: { page: 'onboarding' } }).then((result) => {
		popupState = result.popupState;
	});
});

$effect(() => {
	chrome.storage.local.set({ popupState: $state.snapshot(popupState) });
});

function openSettings() {
	chrome.runtime?.openOptionsPage?.();
}
</script>

<div class="w-[300px] bg-white font-sans flex flex-col select-none dark:bg-neutral-900 dark:text-neutral-100">
  <!-- Header with logo and settings -->
  <header class="flex flex-row justify-between items-center px-4 py-3 border-b border-neutral-100 dark:border-neutral-800">
    <div class="flex flex-row items-center gap-2">
      <img src={logo} alt="Rulfo" class="h-8 w-8 rounded-md" />
      <span class="font-serif text-lg tracking-tight text-neutral-800 dark:text-neutral-100">Rulfo</span>
    </div>

    <div class="flex items-center gap-1">
      {#if popupState.page != "main"}
        <button
          class="p-2 rounded-md text-neutral-500 hover:text-neutral-800 hover:bg-neutral-100 dark:hover:text-neutral-100 dark:hover:bg-neutral-800 transition-colors"
          onclick={() => { popupState = main(); }}
          title="Back"
        >
          <Fa icon={faArrowLeft} size="sm" />
        </button>
      {/if}
      <button
        class="p-2 rounded-md text-neutral-500 hover:text-neutral-800 hover:bg-neutral-100 dark:hover:text-neutral-100 dark:hover:bg-neutral-800 transition-colors"
        onclick={openSettings}
        title="Settings"
      >
        <Fa icon={faGear} size="sm" />
      </button>
    </div>
  </header>

  <!-- Content -->
  {#if popupState.page == "onboarding"}
    <Onboarding onConfirm={() => { popupState = main();}} />
  {:else if popupState.page == "main"}
    <Main />
  {:else if popupState.page == 'report-error'}
    <ReportProblematicLint example={popupState.example} rule_id={popupState.rule_id} feedback={popupState.feedback} onSubmit={() => { popupState = main();}} />
  {/if}
</div>
